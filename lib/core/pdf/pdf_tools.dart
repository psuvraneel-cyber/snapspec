import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../utils/image_quality.dart';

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

  static Future<void> ensureInitialized() => _init ??= initializer();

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

  static Future<PdfDocument> _open(Uint8List bytes, {String? name}) async {
    await ensureInitialized();
    if (!_isPdf(bytes)) throw _notPdf(name);
    try {
      return await PdfDocument.openData(
        Uint8List.fromList(bytes),
        sourceName: name ?? 'input.pdf',
      );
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
      final d = await PdfDocument.openData(Uint8List.fromList(pdf),
          passwordProvider: () => null);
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
      doc = await PdfDocument.openData(
        Uint8List.fromList(pdf),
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
      {String? name}) async {
    final doc = await _open(bytes, name: name);
    try {
      return await run(doc);
    } finally {
      await doc.dispose();
    }
  }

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

  /// Joins whole PDFs in the given order.
  static Future<Uint8List> merge(List<Uint8List> pdfs,
      {List<String>? names}) async {
    if (pdfs.length < 2) {
      throw const PdfToolException('Pick at least two PDFs to merge.');
    }
    final docs = <PdfDocument>[];
    try {
      for (var i = 0; i < pdfs.length; i++) {
        docs.add(await _open(pdfs[i], name: names?[i]));
      }
      return await _assemble([for (final d in docs) ...d.pages]);
    } finally {
      for (final d in docs) {
        await d.dispose();
      }
    }
  }

  /// New PDF with pages picked, reordered and rotated as described by
  /// [edits]. Leaving a page out deletes it.
  static Future<Uint8List> organize(Uint8List pdf, List<PageEdit> edits) =>
      _with(pdf, (d) async {
        for (final e in edits) {
          if (e.sourceIndex < 0 || e.sourceIndex >= d.pages.length) {
            throw PdfToolException(
                'Page ${e.sourceIndex + 1} doesn\'t exist in this PDF.');
          }
        }
        return _assemble([
          for (final e in edits) _turn(d.pages[e.sourceIndex], e.quarterTurns)
        ]);
      });

  /// One PDF per group of 0-based page indexes.
  static Future<List<Uint8List>> split(
      Uint8List pdf, List<List<int>> groups) async {
    if (groups.isEmpty) {
      throw const PdfToolException('Nothing to split.');
    }
    return _with(pdf, (d) async {
      final out = <Uint8List>[];
      for (final g in groups) {
        for (final i in g) {
          if (i < 0 || i >= d.pages.length) {
            throw PdfToolException('Page ${i + 1} doesn\'t exist in this PDF.');
          }
        }
        out.add(await _assemble([for (final i in g) d.pages[i]]));
      }
      return out;
    });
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
        final idx = pages ?? List.generate(d.pages.length, (i) => i);
        final out = <Uint8List>[];
        for (final i in idx) {
          if (i < 0 || i >= d.pages.length) {
            throw PdfToolException('Page ${i + 1} doesn\'t exist in this PDF.');
          }
          final rgb = await _renderRgb(d.pages[i], dpi);
          out.add(await Isolate.run(() =>
              Uint8List.fromList(img.encodeJpg(rgb, quality: jpegQuality))));
        }
        return out;
      });

  static Future<img.Image> _renderRgb(PdfPage page, int dpi) async {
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
        return rgba.convert(numChannels: 3);
      });
    } finally {
      r.dispose();
    }
  }

  /// Small preview of one page (PNG), for page lists.
  static Future<Uint8List> thumbnail(Uint8List pdf, int page,
          {int maxSide = 360}) =>
      _with(pdf, (d) async {
        if (page < 0 || page >= d.pages.length) {
          throw PdfToolException(
              'Page ${page + 1} doesn\'t exist in this PDF.');
        }
        final p = d.pages[page];
        final dpi =
            math.max(12, (maxSide * 72 / math.max(p.width, p.height)).floor());
        final rgb = await _renderRgb(p, dpi);
        return Isolate.run(() => Uint8List.fromList(img.encodePng(rgb)));
      });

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
        var page = ImageQuality.rgb8(decoded);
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
