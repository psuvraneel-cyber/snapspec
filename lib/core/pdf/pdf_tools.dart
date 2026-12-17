import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show Arena, StringUtf8Pointer, using;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart';

import '../utils/image_quality.dart';
import 'pdf_objects.dart' show PdfFile;
import 'pdf_overlay.dart';
import 'pdf_tidy.dart';

/// A problem the user can act on (shown as-is in a SnackBar).
class PdfToolException implements Exception {
  final String message;
  const PdfToolException(this.message);
  @override
  String toString() => message;
}

/// Page size for building PDFs from images.
enum PdfPageSize {
  a4('A4', 595.28, 841.89),
  letter('US Letter', 612, 792),
  fitImage('Same as image', 0, 0);

  final String label;
  final double widthPt;
  final double heightPt;
  const PdfPageSize(this.label, this.widthPt, this.heightPt);
}

/// One page in an organised PDF: which source page, turned how far
/// clockwise (in quarter turns).
class PageEdit {
  final int sourceIndex;
  final int quarterTurns;
  const PageEdit(this.sourceIndex, [this.quarterTurns = 0]);

  PageEdit rotated() => PageEdit(sourceIndex, (quarterTurns + 1) % 4);
}

/// An image placed on a page for Fill & sign. [left], [top], [width] and
/// [height] are fractions (0..1) of the page as displayed.
class PageStamp {
  final int pageIndex;
  final Uint8List png;
  final double left, top, width, height;
  const PageStamp({
    required this.pageIndex,
    required this.png,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

/// PDF tools on PDFium (pdfrx). Merging, splitting, reordering, rotating
/// and deleting pages keep the original page content, so text stays
/// selectable and nothing is re-compressed.
class PdfTools {
  PdfTools._();

  /// Initialises PDFium once. The app sets this to `pdfrxFlutterInitialize`;
  /// tests use `pdfrxInitialize` (pure Dart).
  static Future<void> Function() initializer = pdfrxInitialize;
  static Future<void>? _init;

  static Future<void> ensureInitialized() {
    final existing = _init;
    if (existing != null) return existing;
    final done = Completer<void>();
    Zone.root.run(() async {
      try {
        await _runInitializer();
        if (!done.isCompleted) done.complete();
      } catch (e, st) {
        _init = null;
        if (!done.isCompleted) done.completeError(e, st);
      }
    });
    return _init = done.future;
  }

  static Future<void> _runInitializer() async {
    _configureTestPdfiumPath();
    await initializer();
  }

  static Future<void> _serial = Future.value();

  /// Serializes PDFium worker calls on the root zone so thumbnail renders
  /// never contend with active compression or save jobs, while completing the
  /// caller's [Future] in its own zone so error-zone handling stays intact.
  static Future<T> runSerialized<T>(Future<T> Function() job) {
    final callerZone = Zone.current;
    final out = Completer<T>();
    Zone.root.run(() {
      final prev = _serial;
      final gate = Completer<void>();
      _serial = gate.future;
      () async {
        try {
          await prev;
          final res = await job();
          if (!out.isCompleted) callerZone.run(() => out.complete(res));
        } catch (e, st) {
          if (!out.isCompleted) {
            callerZone.run(() => out.completeError(e, st));
          }
        } finally {
          if (!gate.isCompleted) gate.complete();
        }
      }();
    });
    return out.future;
  }

  /// Under `flutter test`, `flutter_tester` emits
  /// `build/native_assets/flutter-tester/native_assets.json` rather than
  /// `.dart_tool/native_assets.yaml`, which `pdfium_dart` 0.2.5 needs on Linux.
  static void _configureTestPdfiumPath() {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (Pdfrx.pdfiumModulePath != null) return;
    final envPath = Platform.environment['PDFIUM_PATH'];
    if (envPath != null && File(envPath).existsSync()) return;
    final resolved = resolveFlutterTesterPdfiumPath();
    if (resolved != null) Pdfrx.pdfiumModulePath = resolved;
  }

  /// Resolves the `pdfium_dart` shared library from Flutter's
  /// `flutter-tester` native-assets manifest when present.
  static String? resolveFlutterTesterPdfiumPath([Directory? startDir]) {
    try {
      final manifest = _findFlutterTesterNativeAssets(startDir);
      if (manifest == null) return null;
      final decoded = jsonDecode(manifest.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      final nativeAssets = decoded['native-assets'];
      if (nativeAssets is! Map<String, dynamic>) return null;
      final match = RegExp(r'"([^_]+)_([^_]+)"').firstMatch(Platform.version);
      final targetKey = match == null ? null : '${match[1]}_${match[2]}';
      final target =
          (targetKey != null && nativeAssets[targetKey] is Map<String, dynamic>)
              ? nativeAssets[targetKey] as Map<String, dynamic>
              : (nativeAssets.length == 1 &&
                      nativeAssets.values.first is Map<String, dynamic>)
                  ? nativeAssets.values.first as Map<String, dynamic>
                  : null;
      final entry = target?['package:pdfium_dart/libpdfium'];
      if (entry is List && entry.length >= 2 && entry[0] == 'absolute') {
        final path = entry[1];
        if (path is String && File(path).existsSync()) return path;
      }
    } catch (_) {}
    return null;
  }

  static File? _findFlutterTesterNativeAssets([Directory? startDir]) {
    var dir = startDir ?? Directory.current;
    while (true) {
      final sep = Platform.pathSeparator;
      final candidate = File(
        '${dir.path}${sep}build${sep}native_assets${sep}flutter-tester'
        '${sep}native_assets.json',
      );
      if (candidate.existsSync()) return candidate;
      final parent = dir.parent;
      if (parent.path == dir.path) return null;
      dir = parent;
    }
  }

  /// Largest rendered side, so a poster-sized page can't exhaust memory.
  static const int maxRenderSide = 4000;

  static bool _isPdf(Uint8List b) =>
      b.length >= 5 && String.fromCharCodes(b.sublist(0, 5)) == '%PDF-';

  static PdfToolException _notPdf(String? name) => PdfToolException(
      '${name ?? 'This file'} is not a PDF. Pick a .pdf file.');

  static PdfToolException _damaged(String? name) => PdfToolException(
      '${name ?? 'This PDF'} could not be read. It may be damaged or incomplete.');

  /// True when [needle] occurs in [b] at or after [from].
  static bool _hasBytes(Uint8List b, String needle, [int from = 0]) {
    final n = needle.codeUnits;
    final first = n.first;
    for (var i = math.max(0, from); i + n.length <= b.length; i++) {
      if (b[i] != first) continue;
      var j = 1;
      while (j < n.length && b[i + j] == n[j]) {
        j++;
      }
      if (j == n.length) return true;
    }
    return false;
  }

  /// PDFium reports some damaged files (e.g. cut off mid-download) as
  /// password-protected. A file is only treated as encrypted when it really
  /// declares /Encrypt (always plain text: trailer or xref-stream dictionary)
  /// and still ends with %%EOF.
  static bool _reallyEncrypted(Uint8List b) =>
      _hasBytes(b, '/Encrypt') && _hasBytes(b, '%%EOF', b.length - 2048);

  static Future<PdfDocument> _openCustom(
    Uint8List bytes, {
    String sourceName = 'input.pdf',
    FutureOr<String?> Function()? passwordProvider,
  }) =>
      PdfDocument.openData(
        bytes,
        sourceName: sourceName,
        passwordProvider: passwordProvider,
      );

  static Future<PdfDocument> _open(Uint8List bytes, {String? name}) async {
    await ensureInitialized();
    if (!_isPdf(bytes)) throw _notPdf(name);
    try {
      return await _openCustom(bytes, sourceName: name ?? 'input.pdf');
    } on PdfPasswordException {
      if (!_reallyEncrypted(bytes)) throw _damaged(name);
      throw PdfToolException(
          '${name ?? 'This PDF'} is password-protected. Remove the password first.');
    } on PdfException {
      throw _damaged(name);
    }
  }

  /// True when the PDF can't be opened without a password. Throws
  /// [PdfToolException] for files that aren't PDFs or are damaged.
  static Future<bool> needsPassword(Uint8List pdf) async {
    await ensureInitialized();
    if (!_isPdf(pdf)) throw _notPdf(null);
    try {
      final d = await _openCustom(pdf, passwordProvider: () => null);
      await d.dispose();
      return false;
    } on PdfPasswordException {
      if (!_reallyEncrypted(pdf)) throw _damaged(null);
      return true;
    } on PdfException {
      throw _damaged(null);
    }
  }

  /// Opens a protected PDF with [password] and saves a copy without the
  /// password. Throws [PdfToolException] for a wrong password.
  static Future<Uint8List> unlock(Uint8List pdf, String password) async {
    await ensureInitialized();
    if (!_isPdf(pdf)) throw _notPdf(null);
    var asked = false;
    PdfDocument doc;
    try {
      doc = await _openCustom(
        pdf,
        // Answer once: pdfrx keeps asking until the provider returns null.
        passwordProvider: () {
          if (asked) return null;
          asked = true;
          return password;
        },
      );
    } on PdfPasswordException {
      if (!_reallyEncrypted(pdf)) throw _damaged(null);
      throw const PdfToolException(
          "That password isn't right. Check it and try again.");
    } on PdfException {
      throw _damaged(null);
    }
    try {
      return await doc.encodePdf(removeSecurity: true);
    } finally {
      await doc.dispose();
    }
  }

  static Future<T> _with<T>(
          Uint8List bytes, Future<T> Function(PdfDocument d) run,
          {String? name}) =>
      runSerialized(() async {
        final doc = await _open(bytes, name: name);
        try {
          return await run(doc);
        } finally {
          await doc.dispose();
        }
      });

  /// Number of pages.
  static Future<int> pageCount(Uint8List pdf, {String? name}) =>
      _with(pdf, (d) async => d.pages.length, name: name);

  /// Page sizes in points (rotation applied), for layout and previews.
  static Future<List<({double width, double height})>> pageSizes(
          Uint8List pdf) =>
      _with(
          pdf,
          (d) async =>
              [for (final p in d.pages) (width: p.width, height: p.height)]);

  static PdfPage _turn(PdfPage p, int quarterTurns) =>
      switch (quarterTurns % 4) {
        1 => p.rotatedCW90(),
        2 => p.rotated180(),
        3 => p.rotatedCCW90(),
        _ => p,
      };

  /// Rearranges [doc] in place to hold exactly [pages] (from [doc] or other
  /// open documents) and saves it. Unlike [_assemble], the document's own
  /// catalog survives: bookmarks, form fields, title/author and XMP metadata
  /// (PDF/A identification). Pages imported from other documents keep their
  /// links and annotations.
  static Future<Uint8List> _rearrange(
      PdfDocument doc, List<PdfPage> pages) async {
    if (pages.isEmpty) {
      throw const PdfToolException('Choose at least one page.');
    }
    // pdfrx's own in-place shuffle (doc.pages = …) renumbers pages before it
    // reads their source position, so reordering within one document is
    // lost. Arrange the pages with PDFium directly instead, on pdfrx's
    // worker isolate.
    final handles = <PdfDocument, int>{};
    for (final p in pages) {
      if (!handles.containsKey(p.document)) {
        handles[p.document] =
            await p.document.useNativeDocumentHandle((h) => h);
      }
    }
    final int dest =
        handles[doc] ?? await doc.useNativeDocumentHandle<int>((h) => h);
    final ok = await PdfrxEntryFunctions.instance.compute(_arrangePages, (
      dest: dest,
      module: Pdfrx.pdfiumModulePath,
      srcDocs: [for (final p in pages) handles[p.document]!],
      srcIndex: [for (final p in pages) p.pageNumber - 1],
      rotation: [for (final p in pages) p.rotation.index],
    ));
    if (!ok) throw const PdfToolException('The pages could not be arranged.');
    return doc.encodePdf();
  }

  /// Runs the document clean-up ([tidyPdf]) on [out] in the background and
  /// keeps the result only if it holds the same pages, page sizes, text and
  /// look as [out]. Otherwise [out] is returned unchanged.
  static Future<Uint8List> tidy(Uint8List out,
      {List<Uint8List> mergedFrom = const [],
      List<int> mergedPageCounts = const []}) async {
    final job = TidyJob(out,
        mergedFrom: mergedFrom, mergedPageCounts: mergedPageCounts);
    Uint8List? t;
    try {
      t = await Isolate.run(() => tidyPdf(job));
    } catch (_) {
      t = null;
    }
    if (t == null) return out;
    try {
      return await _sameDocument(out, t) ? t : out;
    } catch (_) {
      return out;
    }
  }

  /// Opens [b] fully in memory (no streaming read callback, which can stall
  /// on desktop hosts for large files).
  static Future<PdfDocument> _openInMemory(Uint8List b) =>
      _openCustom(b, sourceName: 'check.pdf');

  static String _norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Same page count, sizes, rotation and text on every page, and the first
  /// and last pages render the same.
  static Future<bool> _sameDocument(Uint8List a, Uint8List b) async {
    await ensureInitialized();
    final da = await _openInMemory(a);
    try {
      final db = await _openInMemory(b);
      try {
        if (da.pages.length != db.pages.length) return false;
        for (var i = 0; i < da.pages.length; i++) {
          final pa = da.pages[i], pb = db.pages[i];
          if ((pa.width - pb.width).abs() > 0.01 ||
              (pa.height - pb.height).abs() > 0.01 ||
              pa.rotation != pb.rotation) {
            return false;
          }
          final ta = _norm((await pa.loadText())?.fullText ?? '');
          final tb = _norm((await pb.loadText())?.fullText ?? '');
          if (ta != tb) return false;
        }
        for (final i in {0, da.pages.length - 1}) {
          if (!await _looksSame(da.pages[i], db.pages[i])) return false;
        }
        return true;
      } finally {
        await db.dispose();
      }
    } finally {
      await da.dispose();
    }
  }

  static Future<bool> _looksSame(PdfPage a, PdfPage b) async {
    const w = 160;
    final h = math.max(1, (w * a.height / a.width).round());
    final ia = await a.render(
        fullWidth: w.toDouble(), fullHeight: h.toDouble(), width: w, height: h);
    final ib = await b.render(
        fullWidth: w.toDouble(), fullHeight: h.toDouble(), width: w, height: h);
    if (ia == null || ib == null) return ia == ib;
    try {
      final pa = ia.pixels, pb = ib.pixels;
      if (pa.length != pb.length) return false;
      var diff = 0;
      for (var i = 0; i < pa.length; i++) {
        diff += (pa[i] - pb[i]).abs();
      }
      return diff / pa.length < 1.0;
    } finally {
      ia.dispose();
      ib.dispose();
    }
  }

  /// Builds a new document from [pages] with nothing of any source's
  /// catalog. Used where nothing should carry over, e.g. redaction.
  static Future<Uint8List> _assemble(List<PdfPage> pages) async {
    if (pages.isEmpty) {
      throw const PdfToolException('Choose at least one page.');
    }
    final out = await PdfDocument.createNew(sourceName: 'snapspec.pdf');
    try {
      out.pages = pages;
      return await out.encodePdf();
    } finally {
      await out.dispose();
    }
  }

  /// True when [pdf] is a PDF whose trailer declares an `/Encrypt` dictionary
  /// (includes owner-only permission locks that still open without a password).
  static bool hasEncryption(Uint8List pdf) =>
      _isPdf(pdf) && _reallyEncrypted(pdf);

  /// Joins whole PDFs in the given order.
  static Future<Uint8List> merge(List<Uint8List> pdfs,
      {List<String>? names}) async {
    if (pdfs.length < 2) {
      throw const PdfToolException('Pick at least two PDFs to merge.');
    }
    final docs = <PdfDocument>[];
    late final Uint8List out;
    late final List<int> counts;
    try {
      for (var i = 0; i < pdfs.length; i++) {
        final d = await _open(pdfs[i], name: names?[i]);
        if (d.pages.isEmpty) {
          await d.dispose();
          throw PdfToolException(
              '${names?[i] ?? 'PDF ${i + 1}'} has no pages.');
        }
        docs.add(d);
      }
      counts = [for (final d in docs) d.pages.length];
      // Import the other files' pages into the first one, so its bookmarks,
      // form, title/author and PDF/A metadata are kept. The clean-up then
      // adds the other files' bookmarks and form fields.
      out = await _rearrange(docs.first, [for (final d in docs) ...d.pages]);
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
    return tidy(out, mergedFrom: pdfs, mergedPageCounts: counts);
  }

  /// New PDF with pages picked, reordered and rotated as described by
  /// [edits]. Leaving a page out deletes it.
  static Future<Uint8List> organize(Uint8List pdf, List<PageEdit> edits) async {
    final out = await _with(pdf, (d) async {
      if (d.pages.isEmpty) {
        throw const PdfToolException('This PDF has no pages.');
      }
      for (final e in edits) {
        if (e.sourceIndex < 0 || e.sourceIndex >= d.pages.length) {
          throw PdfToolException(
              'Page ${e.sourceIndex + 1} doesn\'t exist in this PDF.');
        }
      }
      return _rearrange(d, [
        for (final e in edits) _turn(d.pages[e.sourceIndex], e.quarterTurns)
      ]);
    });
    return tidy(out);
  }

  /// One PDF per group of 0-based page indexes.
  static Future<List<Uint8List>> split(
      Uint8List pdf, List<List<int>> groups) async {
    if (groups.isEmpty) {
      throw const PdfToolException('Nothing to split.');
    }
    final count = await pageCount(pdf);
    if (count == 0) {
      throw const PdfToolException('This PDF has no pages.');
    }
    for (final g in groups) {
      if (g.isEmpty) {
        throw const PdfToolException('Choose at least one page.');
      }
      for (final i in g) {
        if (i < 0 || i >= count) {
          throw PdfToolException('Page ${i + 1} doesn\'t exist in this PDF.');
        }
      }
    }
    // Each part is cut from its own copy of the document, so every part
    // keeps the bookmarks, form and document details.
    final out = <Uint8List>[];
    for (final g in groups) {
      final part = await _with(
          pdf, (d) => _rearrange(d, [for (final i in g) d.pages[i]]));
      // Removes bookmarks to pages that went to another part.
      out.add(await tidy(part));
    }
    return out;
  }

  static int _pixels(double points, int dpi) =>
      math.max(1, (points * dpi / 72).round());

  /// Renders pages to JPEG (white background). [pages] are 0-based; all
  /// pages when null. Very large pages are capped at [maxRenderSide].
  static Future<List<Uint8List>> renderPages(
    Uint8List pdf, {
    int dpi = 150,
    List<int>? pages,
    int jpegQuality = 90,
  }) =>
      _with(pdf, (d) async {
        if (d.pages.isEmpty) {
          throw const PdfToolException('This PDF has no pages.');
        }
        final idx = pages ?? List.generate(d.pages.length, (i) => i);
        final out = <Uint8List>[];
        for (final i in idx) {
          if (i < 0 || i >= d.pages.length) {
            throw PdfToolException('Page ${i + 1} doesn\'t exist in this PDF.');
          }
          // 4:2:0 colour, like pdftoppm and cameras: much smaller files,
          // no visible difference on documents.
          out.add(await _renderRgbWith(
            d.pages[i],
            dpi,
            (rgb) => Uint8List.fromList(img.encodeJpg(rgb,
                quality: jpegQuality, chroma: img.JpegChroma.yuv420)),
          ));
        }
        return out;
      });

  static Future<T> _renderRgbWith<T>(
      PdfPage page, int dpi, T Function(img.Image rgb) transform) async {
    var w = _pixels(page.width, dpi), h = _pixels(page.height, dpi);
    final k = maxRenderSide / math.max(w, h);
    if (k < 1) {
      w = math.max(1, (w * k).round());
      h = math.max(1, (h * k).round());
    }
    final r = await page.render(
      width: w,
      height: h,
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (r == null) {
      throw const PdfToolException('A page could not be drawn.');
    }
    try {
      final bgra = Uint8List.fromList(r.pixels);
      final width = r.width, height = r.height;
      return Isolate.run(() {
        final rgba = img.Image.fromBytes(
          width: width,
          height: height,
          bytes: bgra.buffer,
          numChannels: 4,
          order: img.ChannelOrder.bgra,
        );
        return transform(rgba.convert(numChannels: 3));
      });
    } finally {
      r.dispose();
    }
  }

  static Future<img.Image> _renderRgb(PdfPage page, int dpi) =>
      _renderRgbWith(page, dpi, (rgb) => rgb);

  /// Small preview of one page (PNG), for page lists.
  static Future<Uint8List> thumbnail(Uint8List pdf, int page,
      {int maxSide = 360}) {
    if (!_hasBytes(pdf, 'startxref')) {
      return Future.error(_damaged(null));
    }
    return _with(pdf, (d) async {
      if (page < 0 || page >= d.pages.length) {
        throw PdfToolException('Page ${page + 1} doesn\'t exist in this PDF.');
      }
      final p = d.pages[page];
      final dpi =
          math.max(12, (maxSide * 72 / math.max(p.width, p.height)).floor());
      return _renderRgbWith(
          p, dpi, (rgb) => Uint8List.fromList(img.encodePng(rgb)));
    });
  }

  /// Builds a PDF with one image per page. Landscape images get landscape
  /// pages. Images are kept at up to 300 DPI for the page size.
  static Future<Uint8List> imagesToPdf(
    List<Uint8List> images, {
    PdfPageSize size = PdfPageSize.a4,
    int jpegQuality = 85,
  }) async {
    if (images.isEmpty) {
      throw const PdfToolException('Add at least one image.');
    }
    return Isolate.run(() async {
      final doc = pw.Document(producer: 'SnapSpec');
      for (var i = 0; i < images.length; i++) {
        img.Image? decoded;
        try {
          decoded = img.decodeImage(images[i]);
        } catch (_) {
          decoded = null;
        }
        if (decoded == null) {
          throw PdfToolException(
              'Image ${i + 1} could not be read. Use JPG, PNG or WebP.');
        }
        var page = decoded.hasAlpha
            ? ImageQuality.flattenOnWhite(decoded)
            : ImageQuality.rgb8(decoded);
        final landscape = page.width > page.height;
        late final pdfw.PdfPageFormat format;
        if (size == PdfPageSize.fitImage) {
          // Keep the picture's own proportions at 200 DPI.
          format =
              pdfw.PdfPageFormat(page.width * 72 / 200, page.height * 72 / 200);
        } else {
          final w = landscape ? size.heightPt : size.widthPt;
          final h = landscape ? size.widthPt : size.heightPt;
          format = pdfw.PdfPageFormat(w, h);
          final maxW = (w * 300 / 72).round(), maxH = (h * 300 / 72).round();
          if (page.width > maxW || page.height > maxH) {
            final k = math.min(maxW / page.width, maxH / page.height);
            page = ImageQuality.resize(
                page,
                math.max(1, (page.width * k).round()),
                math.max(1, (page.height * k).round()));
          }
        }
        final jpg = Uint8List.fromList(img.encodeJpg(page,
            quality: jpegQuality, chroma: img.JpegChroma.yuv420));
        final mem = pw.MemoryImage(jpg);
        doc.addPage(pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Center(child: pw.Image(mem, fit: pw.BoxFit.contain)),
        ));
      }
      return doc.save();
    });
  }

  /// True when [text] can be drawn with the PDF standard fonts (WinAnsi:
  /// printable ASCII and Latin-1). Other scripts need [stampPages].
  static bool vectorTextSupported(String text) => text.runes.every((r) =>
      (r >= 32 && r <= 126) ||
      (r >= 160 && r <= 255) ||
      _winAnsiExtras.contains(r));

  /// Characters WinAnsi adds in 0x80–0x9F: typographic quotes, dashes, €,
  /// ellipsis… (phone keyboards insert these automatically).
  static const _winAnsiExtras = {
    0x20AC, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, //
    0x0160, 0x2039, 0x0152, 0x017D, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022,
    0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x017E, 0x0178,
  };

  /// Searches [query] across all pages and returns bounding rectangles in
  /// normalized shown-page coordinates (`0..1`, top-left origin), ready for
  /// redaction boxes.
  static Future<
      List<
          ({
            int page,
            double left,
            double top,
            double right,
            double bottom
          })>> findTextRects(Uint8List pdf, String query,
      {bool caseSensitive = false}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final doc = await _open(pdf);
    try {
      if (doc.pages.isEmpty) {
        throw const PdfToolException('This PDF has no pages.');
      }
      final handle = await doc.useNativeDocumentHandle((h) => h);
      return await PdfrxEntryFunctions.instance.compute(_searchTextRects, (
        doc: handle,
        module: Pdfrx.pdfiumModulePath,
        query: q,
        matchCase: caseSensitive,
      ));
    } finally {
      await doc.dispose();
    }
  }

  /// Adds a diagonal [watermark] and/or page numbers to every page as real
  /// (vector) text on top of the existing content. Unlike [stampPages],
  /// pages are not redrawn as images: text stays selectable, the file stays
  /// small, and bookmarks, links and forms are kept.
  ///
  /// [watermark] must pass [vectorTextSupported]. [opacity] is clamped to
  /// 0.05–0.6. Page numbers read "Page 3 of 10" ([ofTotal]) or "3", bottom
  /// centre.
  static Future<Uint8List> watermarkPages(
    Uint8List pdf, {
    String? watermark,
    double opacity = 0.18,
    bool pageNumbers = false,
    bool ofTotal = true,
  }) async {
    final text = watermark?.trim() ?? '';
    if (text.isEmpty && !pageNumbers) {
      throw const PdfToolException('Add a watermark or page numbers first.');
    }
    if (!vectorTextSupported(text)) {
      throw ArgumentError.value(watermark, 'watermark',
          'contains characters the standard PDF fonts cannot draw');
    }
    // Preferred: add the text as a layer on top of each page (the pages'
    // own drawing is never rewritten, so nothing on them can be lost).
    final layered =
        await _watermarkLayer(pdf, text, opacity, pageNumbers, ofTotal);
    if (layered != null) return layered;
    // Files the layer can't handle (e.g. with an owner password): PDFium.
    final doc = await _open(pdf);
    try {
      final handle = await doc.useNativeDocumentHandle((h) => h);
      // PDFium calls back into font callbacks that pdfrx registered in its
      // worker isolate, so the editing must run there.
      final ok = await PdfrxEntryFunctions.instance.compute(_drawWatermark, (
        doc: handle,
        module: Pdfrx.pdfiumModulePath,
        text: text,
        alpha: (opacity.clamp(0.05, 0.6) * 255).round(),
        numbers: pageNumbers,
        ofTotal: ofTotal,
      ));
      if (!ok) throw const PdfToolException('A page could not be changed.');
      return await doc.encodePdf();
    } finally {
      await doc.dispose();
    }
  }

  /// Watermark and page numbers as a layer on top of the pages, or null.
  static Future<Uint8List?> _watermarkLayer(Uint8List pdf, String text,
      double opacity, bool pageNumbers, bool ofTotal) async {
    await ensureInitialized();
    if (!_isPdf(pdf)) throw _notPdf(null);
    final List<PageGeometry> geo;
    try {
      geo = await Isolate.run(() => pageGeometry(PdfFile.parse(pdf)));
    } catch (_) {
      return null;
    }
    if (geo.isEmpty) return null;
    final total = geo.length;
    String label(int i) => ofTotal ? 'Page ${i + 1} of $total' : '${i + 1}';
    // Text bounds from PDFium at size 1000 (bounds scale with the size).
    final items = <(String, String)>[
      if (text.isNotEmpty) ('Helvetica-Bold', text),
      if (pageNumbers)
        for (var i = 0; i < total; i++) ('Helvetica', label(i)),
    ];
    final List<List<double>?> bounds;
    try {
      bounds = await PdfrxEntryFunctions.instance.compute(_measureTexts, (
        module: Pdfrx.pdfiumModulePath,
        items: items,
      ));
    } catch (_) {
      return null;
    }
    if (bounds.any((b) => b == null)) return null;
    final alpha = opacity.clamp(0.05, 0.6).toDouble();
    final texts = <OverlayText>[];
    var k = 0;
    final wm = text.isNotEmpty ? bounds[k++]! : null;
    for (var i = 0; i < total; i++) {
      final g = geo[i];
      final dw = g.shownWidth, dh = g.shownHeight;
      if (wm != null) {
        // Same look as before: bold, about 11.7 % of the page width,
        // shrunk to fit 80 % of the diagonal, rising left to right through
        // the centre.
        final size = dw * 140 / 1200;
        final s = size / 1000;
        final tw = (wm[2] - wm[0]) * s;
        final cx = (wm[0] + wm[2]) / 2 * s, cy = (wm[1] + wm[3]) / 2 * s;
        final diag = math.sqrt(dw * dw + dh * dh) * 0.8;
        final f = math.min(1.0, diag / tw);
        final ang = math.atan2(dh, dw);
        final cs = math.cos(ang) * f, sn = math.sin(ang) * f;
        texts.add(OverlayText(
          page: i,
          text: text,
          font: 'Helvetica-Bold',
          size: size,
          opacity: alpha,
          matrix: mulMatrix(
              [1, 0, 0, 1, -cx, -cy], [cs, sn, -sn, cs, dw / 2, dh / 2]),
        ));
      }
      if (pageNumbers) {
        final b = bounds[k++]!;
        final size = math.max(7.0, dw * 0.02);
        final s = size / 1000;
        final cx = (b[0] + b[2]) / 2 * s, cy = (b[1] + b[3]) / 2 * s;
        final h = (b[3] - b[1]) * s;
        // Bottom centre, 2.5 % of the height above the bottom edge.
        texts.add(OverlayText(
          page: i,
          text: label(i),
          font: 'Helvetica',
          size: size,
          grey: 0x33 / 255,
          matrix: [1, 0, 0, 1, dw / 2 - cx, dh * 0.025 + h / 2 - cy],
        ));
      }
    }
    try {
      return await Isolate.run(() => addOverlays(pdf, texts: texts));
    } catch (_) {
      return null;
    }
  }

  /// Fill & sign: places [stamps] on top of their pages as pictures. The
  /// pages' own content is kept exactly (text stays selectable, nothing is
  /// redrawn). Falls back to [stampPages] for files that can't be layered;
  /// [flattened] then tells the caller those pages became images.
  static Future<({Uint8List bytes, bool flattened})> overlayStamps(
      Uint8List pdf, List<PageStamp> stamps) async {
    if (stamps.isEmpty) {
      throw const PdfToolException('Add a signature, text or date first.');
    }
    await ensureInitialized();
    if (!_isPdf(pdf)) throw _notPdf(null);
    final count = await pageCount(pdf);
    for (final s in stamps) {
      if (s.pageIndex < 0 || s.pageIndex >= count) {
        throw PdfToolException('Page ${s.pageIndex + 1} doesn\'t exist.');
      }
    }
    final images = [
      for (final s in stamps)
        OverlayImage(
          page: s.pageIndex,
          png: s.png,
          left: s.left,
          top: s.top,
          width: s.width,
          height: s.height,
        )
    ];
    Uint8List? out;
    try {
      out = await Isolate.run(() => addOverlays(pdf, images: images));
    } catch (_) {
      out = null;
    }
    if (out != null) return (bytes: out, flattened: false);
    return (bytes: await stampPages(pdf, stamps), flattened: true);
  }

  /// Fill & sign: draws [stamps] onto their pages. Pages with stamps are
  /// redrawn as images at [dpi] (so the signature can't be lifted off);
  /// all other pages are kept exactly as they were.
  static Future<Uint8List> stampPages(Uint8List pdf, List<PageStamp> stamps,
      {int dpi = 200}) async {
    if (stamps.isEmpty) {
      throw const PdfToolException('Add a signature, text or date first.');
    }
    final doc = await _open(pdf);
    final made = <PdfDocument>[];
    try {
      final byPage = <int, List<PageStamp>>{};
      for (final s in stamps) {
        if (s.pageIndex < 0 || s.pageIndex >= doc.pages.length) {
          throw PdfToolException('Page ${s.pageIndex + 1} doesn\'t exist.');
        }
        byPage.putIfAbsent(s.pageIndex, () => []).add(s);
      }
      final pages = <PdfPage>[];
      for (var i = 0; i < doc.pages.length; i++) {
        final page = doc.pages[i];
        final list = byPage[i];
        if (list == null) {
          pages.add(page);
          continue;
        }
        final base = await _renderRgb(page, dpi);
        final jpg = await Isolate.run(() => _composite(base, list));
        final one = await PdfDocument.createFromJpegData(
          jpg,
          width: page.width,
          height: page.height,
          sourceName: 'signed_page_${i + 1}.pdf',
        );
        made.add(one);
        pages.add(one.pages.first);
      }
      return await _assemble(pages);
    } finally {
      for (final d in made) {
        await d.dispose();
      }
      await doc.dispose();
    }
  }

  static Uint8List _composite(img.Image base, List<PageStamp> stamps) {
    final canvas = img.Image.from(base);
    for (final s in stamps) {
      final stamp = img.decodePng(s.png);
      if (stamp == null) continue;
      final x = (s.left * canvas.width).round();
      final y = (s.top * canvas.height).round();
      final w = math.max(1, (s.width * canvas.width).round());
      final h = math.max(1, (s.height * canvas.height).round());
      final rgba =
          stamp.numChannels == 4 ? stamp : stamp.convert(numChannels: 4);
      final sized = img.copyResize(rgba,
          width: w, height: h, interpolation: img.Interpolation.average);
      img.compositeImage(canvas, sized, dstX: x, dstY: y);
    }
    return Uint8List.fromList(img.encodeJpg(canvas, quality: 92));
  }
}

typedef _MeasureJob = ({String? module, List<(String, String)> items});

/// Runs in pdfrx's PDFium worker isolate: ink bounds (left, bottom, right,
/// top) of each (font, text) at size 1000, from PDFium's standard fonts.
List<List<double>?> _measureTexts(_MeasureJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final d = p.FPDF_CreateNewDocument();
  if (d == ffi.nullptr) return [for (final _ in job.items) null];
  try {
    return using((Arena arena) {
      final bl = arena<ffi.Float>(), bb = arena<ffi.Float>();
      final br = arena<ffi.Float>(), bt = arena<ffi.Float>();
      return [
        for (final (font, text) in job.items)
          () {
            final f = font.toNativeUtf8(allocator: arena).cast<ffi.Char>();
            final obj = p.FPDFPageObj_NewTextObj(d, f, 1000);
            if (obj == ffi.nullptr) return null;
            try {
              final units = text.codeUnits;
              final w = arena<ffi.UnsignedShort>(units.length + 1);
              for (var i = 0; i < units.length; i++) {
                w[i] = units[i];
              }
              w[units.length] = 0;
              if (p.FPDFText_SetText(obj, w) == 0 ||
                  p.FPDFPageObj_GetBounds(obj, bl, bb, br, bt) == 0) {
                return null;
              }
              return [bl.value, bb.value, br.value, bt.value];
            } finally {
              p.FPDFPageObj_Destroy(obj);
            }
          }()
      ];
    });
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

typedef _WatermarkJob = ({
  int doc,
  String? module,
  String text,
  int alpha,
  bool numbers,
  bool ofTotal,
});

/// Runs in pdfrx's PDFium worker isolate (see [PdfTools.watermarkPages]).
/// Returns false when a page could not be changed.
bool _drawWatermark(_WatermarkJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final d = pdfium.FPDF_DOCUMENT.fromAddress(job.doc);
  final total = p.FPDF_GetPageCount(d);
  return using((Arena arena) {
    final bold =
        'Helvetica-Bold'.toNativeUtf8(allocator: arena).cast<ffi.Char>();
    final regular = 'Helvetica'.toNativeUtf8(allocator: arena).cast<ffi.Char>();
    final rect = arena<pdfium.FS_RECTF>();
    final bl = arena<ffi.Float>(), bb = arena<ffi.Float>();
    final br = arena<ffi.Float>(), bt = arena<ffi.Float>();

    // New text object and its bounds at the identity matrix.
    ({pdfium.FPDF_PAGEOBJECT obj, double cx, double cy, double w, double h})?
        newText(ffi.Pointer<ffi.Char> font, double size, String s) {
      final obj = p.FPDFPageObj_NewTextObj(d, font, size);
      if (obj == ffi.nullptr) return null;
      final units = s.codeUnits;
      final w = arena<ffi.UnsignedShort>(units.length + 1);
      for (var i = 0; i < units.length; i++) {
        w[i] = units[i];
      }
      w[units.length] = 0;
      if (p.FPDFText_SetText(obj, w) == 0 ||
          p.FPDFPageObj_GetBounds(obj, bl, bb, br, bt) == 0) {
        p.FPDFPageObj_Destroy(obj);
        return null;
      }
      return (
        obj: obj,
        cx: (bl.value + br.value) / 2,
        cy: (bb.value + bt.value) / 2,
        w: br.value - bl.value,
        h: bt.value - bb.value,
      );
    }

    for (var i = 0; i < total; i++) {
      final page = p.FPDF_LoadPage(d, i);
      if (page == ffi.nullptr) return false;
      try {
        if (p.FPDF_GetPageBoundingBox(page, rect) == 0) return false;
        final left = rect.ref.left, bottom = rect.ref.bottom;
        final w = rect.ref.right - left, h = rect.ref.top - bottom;
        final rot = math.max(0, p.FPDFPage_GetRotation(page)) % 4;
        // Page size as shown (after /Rotate).
        final dw = rot.isOdd ? h : w, dh = rot.isOdd ? w : h;
        // Maps "as shown" coordinates back to page space.
        final m = switch (rot) {
          1 => (0.0, 1.0, -1.0, 0.0, left + w, bottom),
          2 => (-1.0, 0.0, 0.0, -1.0, left + w, bottom + h),
          3 => (0.0, -1.0, 1.0, 0.0, left, bottom + h),
          _ => (1.0, 0.0, 0.0, 1.0, left, bottom),
        };
        void insert(pdfium.FPDF_PAGEOBJECT o) {
          p.FPDFPageObj_Transform(o, m.$1, m.$2, m.$3, m.$4, m.$5, m.$6);
          p.FPDFPage_InsertObject(page, o); // the page owns it now
        }

        if (job.text.isNotEmpty) {
          // Same look as before: bold, about 11.7 % of the page width,
          // shrunk to fit 80 % of the diagonal, rising left to right
          // through the centre.
          final t = newText(bold, dw * 140 / 1200, job.text);
          if (t == null) return false;
          p.FPDFPageObj_SetFillColor(t.obj, 0, 0, 0, job.alpha);
          final diag = math.sqrt(dw * dw + dh * dh) * 0.8;
          final k = math.min(1.0, diag / t.w);
          final ang = math.atan2(dh, dw);
          final cs = math.cos(ang) * k, sn = math.sin(ang) * k;
          p.FPDFPageObj_Transform(t.obj, 1, 0, 0, 1, -t.cx, -t.cy);
          p.FPDFPageObj_Transform(t.obj, cs, sn, -sn, cs, dw / 2, dh / 2);
          insert(t.obj);
        }
        if (job.numbers) {
          final label = job.ofTotal ? 'Page ${i + 1} of $total' : '${i + 1}';
          final n = newText(regular, math.max(7.0, dw * 0.02), label);
          if (n == null) return false;
          p.FPDFPageObj_SetFillColor(n.obj, 0x33, 0x33, 0x33, 255);
          // Bottom centre, 2.5 % of the height above the bottom edge.
          p.FPDFPageObj_Transform(
              n.obj, 1, 0, 0, 1, dw / 2 - n.cx, dh * 0.025 + n.h / 2 - n.cy);
          insert(n.obj);
        }
        if (p.FPDFPage_GenerateContent(page) == 0) return false;
      } finally {
        p.FPDF_ClosePage(page);
      }
    }
    return true;
  });
}

typedef _ArrangeJob = ({
  int dest,
  String? module,
  List<int> srcDocs,
  List<int> srcIndex,
  List<int> rotation,
});

/// Runs in pdfrx's PDFium worker isolate (see [PdfTools._rearrange]).
/// Makes document [_ArrangeJob.dest] hold exactly the requested pages, in
/// order. Pages of `dest` used once keep their original page objects (so
/// bookmarks and links that point at them still work); unused ones are
/// deleted; repeats and pages from other documents are imported.
bool _arrangePages(_ArrangeJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final d = pdfium.FPDF_DOCUMENT.fromAddress(job.dest);
  final n = p.FPDF_GetPageCount(d);
  final m = job.srcIndex.length;
  final keep = <int>{};
  final isOriginal = [
    for (var k = 0; k < m; k++)
      job.srcDocs[k] == job.dest && keep.add(job.srcIndex[k])
  ];
  return using((Arena arena) {
    // 1. Delete pages of dest that aren't used (from the end).
    for (var i = n - 1; i >= 0; i--) {
      if (!keep.contains(i)) p.FPDFPage_Delete(d, i);
    }
    // cur[i] = original index of the page now at position i (-1: imported).
    final cur = [
      for (var i = 0; i < n; i++)
        if (keep.contains(i)) i
    ];
    // 2. Kept originals into the order they're asked for.
    final order = [
      for (var k = 0; k < m; k++)
        if (isOriginal[k]) job.srcIndex[k]
    ];
    if (order.isNotEmpty) {
      final idx = arena<ffi.Int>(order.length);
      for (var j = 0; j < order.length; j++) {
        idx[j] = cur.indexOf(order[j]);
      }
      if (p.FPDF_MovePages(d, idx, order.length, 0) == 0) return false;
      cur
        ..clear()
        ..addAll(order);
    }
    // 3. Imports at their final positions, front to back.
    final one = arena<ffi.Int>();
    for (var k = 0; k < m; k++) {
      if (isOriginal[k]) continue;
      final self = job.srcDocs[k] == job.dest;
      one.value = self ? cur.indexOf(job.srcIndex[k]) : job.srcIndex[k];
      final src = self ? d : pdfium.FPDF_DOCUMENT.fromAddress(job.srcDocs[k]);
      if (p.FPDF_ImportPagesByIndex(d, src, one, 1, k) == 0) return false;
      cur.insert(k, -1);
    }
    // 4. Rotation.
    for (var k = 0; k < m; k++) {
      final page = p.FPDF_LoadPage(d, k);
      if (page == ffi.nullptr) return false;
      if (p.FPDFPage_GetRotation(page) != job.rotation[k]) {
        p.FPDFPage_SetRotation(page, job.rotation[k]);
      }
      p.FPDF_ClosePage(page);
    }
    return p.FPDF_GetPageCount(d) == m;
  });
}

typedef _SearchTextJob = ({
  int doc,
  String? module,
  String query,
  bool matchCase,
});

List<({int page, double left, double top, double right, double bottom})>
    _searchTextRects(_SearchTextJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final d = pdfium.FPDF_DOCUMENT.fromAddress(job.doc);
  final pageCount = p.FPDF_GetPageCount(d);
  final hits =
      <({int page, double left, double top, double right, double bottom})>[];
  using((Arena arena) {
    final units = job.query.codeUnits;
    final findWhat = arena<ffi.UnsignedShort>(units.length + 1);
    for (var i = 0; i < units.length; i++) {
      findWhat[i] = units[i];
    }
    findWhat[units.length] = 0;

    final rl = arena<ffi.Double>(),
        rt = arena<ffi.Double>(),
        rr = arena<ffi.Double>(),
        rb = arena<ffi.Double>();
    final dx = arena<ffi.Int>(), dy = arena<ffi.Int>();
    final flags = job.matchCase ? pdfium.FPDF_MATCHCASE : 0;

    for (var pageIdx = 0; pageIdx < pageCount; pageIdx++) {
      final page = p.FPDF_LoadPage(d, pageIdx);
      if (page == ffi.nullptr) continue;
      try {
        final pw = p.FPDF_GetPageWidthF(page), ph = p.FPDF_GetPageHeightF(page);
        if (pw <= 0 || ph <= 0) continue;
        final w = math.max(100, (pw * 4).round());
        final h = math.max(100, (ph * 4).round());
        final tp = p.FPDFText_LoadPage(page);
        if (tp == ffi.nullptr) continue;
        try {
          final search = p.FPDFText_FindStart(tp, findWhat, flags, 0);
          if (search == ffi.nullptr) continue;
          try {
            while (p.FPDFText_FindNext(search) != 0) {
              final startIdx = p.FPDFText_GetSchResultIndex(search);
              final count = p.FPDFText_GetSchCount(search);
              if (count <= 0) continue;
              final rectCount = p.FPDFText_CountRects(tp, startIdx, count);
              for (var r = 0; r < rectCount; r++) {
                if (p.FPDFText_GetRect(tp, r, rl, rt, rr, rb) == 0) continue;
                var x0 = w, y0 = h, x1 = 0, y1 = 0;
                for (final (px, py) in [
                  (rl.value, rb.value),
                  (rl.value, rt.value),
                  (rr.value, rb.value),
                  (rr.value, rt.value),
                ]) {
                  p.FPDF_PageToDevice(page, 0, 0, w, h, 0, px, py, dx, dy);
                  x0 = math.min(x0, dx.value);
                  x1 = math.max(x1, dx.value);
                  y0 = math.min(y0, dy.value);
                  y1 = math.max(y1, dy.value);
                }
                final left = (x0 / w).clamp(0.0, 1.0);
                final right = (x1 / w).clamp(0.0, 1.0);
                final top = (y0 / h).clamp(0.0, 1.0);
                final bottom = (y1 / h).clamp(0.0, 1.0);
                if (right > left && bottom > top) {
                  hits.add((
                    page: pageIdx,
                    left: left,
                    top: top,
                    right: right,
                    bottom: bottom,
                  ));
                }
              }
            }
          } finally {
            p.FPDFText_FindClose(search);
          }
        } finally {
          p.FPDFText_ClosePage(tp);
        }
      } finally {
        p.FPDF_ClosePage(page);
      }
    }
  });
  return hits;
}
