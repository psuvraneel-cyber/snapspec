import 'dart:ffi' as ffi;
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
      // Import the other files' pages into the first one, so its bookmarks,
      // form, title/author and PDF/A metadata are kept.
      return await _rearrange(docs.first, [for (final d in docs) ...d.pages]);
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
        return _rearrange(d, [
          for (final e in edits) _turn(d.pages[e.sourceIndex], e.quarterTurns)
        ]);
      });

  /// One PDF per group of 0-based page indexes.
  static Future<List<Uint8List>> split(
      Uint8List pdf, List<List<int>> groups) async {
    if (groups.isEmpty) {
      throw const PdfToolException('Nothing to split.');
    }
    final count = await pageCount(pdf);
    for (final g in groups) {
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
      out.add(await _with(
          pdf, (d) => _rearrange(d, [for (final i in g) d.pages[i]])));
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
    final cur = [for (var i = 0; i < n; i++) if (keep.contains(i)) i];
    // 2. Kept originals into the order they're asked for.
    final order = [
      for (var k = 0; k < m; k++) if (isOriginal[k]) job.srcIndex[k]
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
