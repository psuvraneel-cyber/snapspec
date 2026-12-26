import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart';

import '../utils/image_quality.dart';
import '../utils/pdf_shrinker.dart';
import 'pdf_objects.dart';
import 'pdf_tidy.dart';
import 'pdf_tools.dart';

/// Result of [PdfCompressor.compress].
class PdfCompressResult {
  final Uint8List bytes;
  final int pageCount;

  /// Pictures replaced by smaller JPEGs (0 when nothing needed shrinking).
  final int imagesRecompressed;

  /// JPEG quality and resolution cap used for replaced pictures (null when
  /// no picture was replaced).
  final int? jpegQuality;
  final int? imageDpi;

  /// Bytes of valid padding added to reach the minimum size.
  final int paddedBytes;

  /// Plain-English notes about visible quality.
  final List<String> warnings;

  const PdfCompressResult({
    required this.bytes,
    required this.pageCount,
    required this.imagesRecompressed,
    required this.jpegQuality,
    required this.imageDpi,
    required this.paddedBytes,
    required this.warnings,
  });
}

/// Shrinks a PDF while keeping it a real PDF: text, vector graphics, fonts,
/// links, bookmarks and form fields stay exactly as they are. Only the
/// pictures inside are downsampled and re-saved as JPEG, step by step, until
/// the file fits the size limit.
///
/// Returns null when the limit can't be met this way (for example a PDF
/// made almost entirely of fonts or vector drawings); callers then fall back
/// to rebuilding pages as images.
class PdfCompressor {
  PdfCompressor._();

  /// Resolution caps tried, as fractions of the target DPI.
  static const _dpiSteps = [1.0, 0.85, 0.72, 0.6, 0.5];

  /// Lowest JPEG quality accepted before trying fewer pixels / giving up.
  static const minQuality = 20;
  static const _goodQuality = 50;

  /// Most picture pixels held in memory at once (~120 MB as RGB), so big
  /// PDFs can't exhaust a phone's memory. Adjustable for tests.
  static int pixelBudget = 40 * 1000 * 1000;

  static Future<PdfCompressResult?> compress(
    Uint8List pdf, {
    required int minKb,
    required int maxKb,
    int targetDpi = 150,
  }) async {
    if (maxKb <= 0 || minKb < 0 || minKb > maxKb) {
      throw ArgumentError('Invalid size window $minKb–$maxKb KB');
    }
    if (pdf.length < 5 || String.fromCharCodes(pdf.sublist(0, 5)) != '%PDF-') {
      throw const PdfToolException('This file is not a PDF. Pick a .pdf file.');
    }
    if (PdfShrinker.isEncryptedPdf(pdf)) {
      throw const PdfToolException(
          'This PDF is password-protected or encrypted. Remove the protection with Unlock PDF first.');
    }
    await PdfTools.ensureInitialized();
    // Everything runs in pdfrx's PDFium worker on in-memory copies (no
    // pdfrx document objects: those stream large files through a callback).
    final _CompressOutcome out;
    try {
      out = await PdfTools.runSerialized(
        () => PdfrxEntryFunctions.instance.compute(_compressInWorker, (
          pdf: pdf,
          module: Pdfrx.pdfiumModulePath,
          minBytes: minKb * 1024,
          maxBytes: maxKb * 1024,
          targetDpi: targetDpi,
          pixelBudget: pixelBudget,
        )),
      );
    } catch (_) {
      // Anything unexpected (out of memory, a PDFium quirk): don't fail the
      // job, let the caller rebuild the pages as images instead.
      return null;
    }
    switch (out.error) {
      case _errDamaged:
        throw const PdfToolException(
            'This PDF could not be read. It may be damaged or incomplete.');
      case _errNoPages:
        throw const PdfToolException('This PDF has no pages.');
    }
    final bytes = out.bytes;
    if (bytes == null) return null;
    final q = out.quality;
    return PdfCompressResult(
      bytes: bytes,
      pageCount: out.pages,
      imagesRecompressed: out.replaced,
      jpegQuality: out.replaced > 0 ? q : null,
      imageDpi: out.replaced > 0 ? out.dpi : null,
      paddedBytes: out.padded,
      warnings: [
        if (out.replaced > 0 && (q < 40 || out.dpi < 72))
          'The size limit forced heavy compression of the pictures in this PDF, '
              'so they may look rough. Text is unchanged.',
      ],
    );
  }

  /// Appends an incremental update holding one unreferenced padding stream,
  /// so [pdf] grows to about [targetBytes]. The file stays valid: a new
  /// cross-reference section and trailer point back to the old one (/Prev).
  /// Converts compressed cross-reference stream PDFs to classic xref first
  /// when needed so padding works across all valid PDF versions.
  static Uint8List? padPdf(Uint8List pdf, int targetBytes) {
    if (pdf.length >= targetBytes) return pdf;
    final res = _appendPadUpdate(pdf, targetBytes);
    if (res != null) return res;
    final classic = _classic(pdf);
    if (classic == null || classic.length >= targetBytes) return classic;
    return _appendPadUpdate(classic, targetBytes);
  }

  static Uint8List? _appendPadUpdate(Uint8List pdf, int targetBytes) {
    final s = latin1.decode(pdf, allowInvalid: true);
    final sx = s.lastIndexOf('startxref');
    if (sx < 0) return null;
    final prev = int.tryParse(
        RegExp(r'startxref\s+(\d+)').firstMatch(s.substring(sx))?.group(1) ??
            '');
    final tr = s.lastIndexOf('trailer', sx);
    if (prev == null || tr < 0) return null;
    final open = s.indexOf('<<', tr);
    if (open < 0 || open > sx) return null;
    var depth = 0, close = -1;
    for (var i = open; i < sx - 1; i++) {
      if (s.startsWith('<<', i)) {
        depth++;
        i++;
      } else if (s.startsWith('>>', i)) {
        depth--;
        i++;
        if (depth == 0) {
          close = i - 1;
          break;
        }
      }
    }
    if (close < 0) return null;
    var dict = s.substring(open + 2, close);
    if (dict.contains('/Encrypt')) return null;
    final size =
        int.tryParse(RegExp(r'/Size\s+(\d+)').firstMatch(dict)?.group(1) ?? '');
    if (size == null) return null;
    dict = dict
        .replaceAll(RegExp(r'/Prev\s+\d+'), '')
        .replaceAll(RegExp(r'/XRefStm\s+\d+'), '')
        .replaceAll(RegExp(r'/Size\s+\d+'), '/Size ${size + 1}');
    dict = '$dict /Prev $prev';

    int tailLen(int payloadLen, int trailerSpaces) {
      final objOffset = pdf.length + 1; // after the leading newline
      final objLen =
          '$size 0 obj\n<< /Length $payloadLen >>\nstream\n\nendstream\nendobj\n'
                  .length +
              payloadLen;
      final xrefPos = objOffset + objLen;
      final trail =
          'xref\n$size 1\n${objOffset.toString().padLeft(10, '0')} 00000 n\r\n'
          'trailer\n<<$dict${' ' * trailerSpaces} >>\nstartxref\n$xrefPos\n%%EOF\n';
      return 1 + objLen + trail.length;
    }

    String build(int payloadLen, int trailerSpaces) {
      final rng = math.Random(42);
      const abc =
          'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
      final payload = String.fromCharCodes(List.generate(
          payloadLen, (_) => abc.codeUnitAt(rng.nextInt(abc.length))));
      final objOffset = pdf.length + 1; // after the leading newline
      final obj =
          '$size 0 obj\n<< /Length $payloadLen >>\nstream\n$payload\nendstream\nendobj\n';
      final xrefPos = objOffset + obj.length;
      return '\n$obj'
          'xref\n$size 1\n${objOffset.toString().padLeft(10, '0')} 00000 n\r\n'
          'trailer\n<<$dict${' ' * trailerSpaces} >>\nstartxref\n$xrefPos\n%%EOF\n';
    }

    final minLen = pdf.length + tailLen(0, 0);
    if (minLen > targetBytes) return null;
    var payload = math.max(0, targetBytes - minLen);
    for (var i = 0; i < 6; i++) {
      final diff = (pdf.length + tailLen(payload, 0)) - targetBytes;
      if (diff == 0) break;
      final next = math.max(0, payload - diff);
      if (next == payload) break;
      payload = next;
    }
    while (payload > 0 && pdf.length + tailLen(payload, 0) > targetBytes) {
      payload--;
    }
    final extra = targetBytes - (pdf.length + tailLen(payload, 0));
    final trailerSpaces = (extra > 0 && extra <= 4) ? extra : 0;
    final tail = latin1.encode(build(payload, trailerSpaces));
    if (pdf.length + tail.length > targetBytes) return null;
    return Uint8List.fromList([...pdf, ...tail]);
  }
}

// --------------------------------------------------------------- worker side

typedef _CompressJob = ({
  Uint8List pdf,
  String? module,
  int minBytes,
  int maxBytes,
  int targetDpi,
  int pixelBudget,
});

typedef _CompressOutcome = ({
  Uint8List? bytes,
  int quality,
  int dpi,
  int replaced,
  int pages,
  int padded,
  int error,
});

typedef _Shrunk = ({Uint8List bytes, int quality, int dpi, int replaced});

const _errNone = 0, _errDamaged = 1, _errNoPages = 2;

/// One use of a stored picture on a page (directly or inside a form).
class _Pic {
  final int page;

  /// Object indexes from the page down: the page object, then the object
  /// inside each form.
  final List<int> path;
  final int width, height; // pixels
  final double dpi, dpiX, dpiY; // effective resolution on the page
  final int rawBytes; // stored size in the PDF
  final double left, bottom, right, top; // bounds on the page, points

  /// md5 of the stored data: the same stored picture (a logo, or a photo on
  /// every page) shares a group and is replaced once, for all its uses.
  final String group;
  _Pic(
      this.page,
      this.path,
      this.width,
      this.height,
      this.dpi,
      this.dpiX,
      this.dpiY,
      this.rawBytes,
      this.left,
      this.bottom,
      this.right,
      this.top,
      this.group);

  /// Pixel size this use needs at a resolution cap (preserving anisotropic detail).
  (int, int) sizeAt(int cap) {
    final kx = math.min(1.0, cap / dpiX);
    final ky = math.min(1.0, cap / dpiY);
    return (
      math.max(1, (width * kx).round()),
      math.max(1, (height * ky).round()),
    );
  }
}

/// Indices of [pics] per group.
Map<String, List<int>> _groups(List<_Pic> pics) {
  final g = <String, List<int>>{};
  for (var j = 0; j < pics.length; j++) {
    g.putIfAbsent(pics[j].group, () => []).add(j);
  }
  return g;
}

/// Pixel size a group gets at [cap]: max width and max height across uses.
(int, int) _groupSize(List<_Pic> pics, List<int> uses, int cap) {
  var maxW = 1, maxH = 1;
  for (final u in uses) {
    final (w, h) = pics[u].sizeAt(cap);
    if (w > maxW) maxW = w;
    if (h > maxH) maxH = h;
  }
  return (maxW, maxH);
}

/// What replaces one stored picture.
typedef _Repl = ({Uint8List jpeg, int width, int height, bool grey});

const _imageObject = 3; // FPDF_PAGEOBJ_IMAGE
const _formObject = 5; // FPDF_PAGEOBJ_FORM

/// Runs in pdfrx's PDFium worker isolate (font callbacks live there).
_CompressOutcome _compressInWorker(_CompressJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final len = job.pdf.length;
  final src = malloc<ffi.Uint8>(len);
  src.asTypedList(len).setAll(0, job.pdf);
  _CompressOutcome done(Uint8List? bytes,
          {int pages = 0,
          int q = 0,
          int dpi = 0,
          int replaced = 0,
          int padded = 0,
          int error = _errNone}) =>
      (
        bytes: bytes,
        quality: q,
        dpi: dpi,
        replaced: replaced,
        pages: pages,
        padded: padded,
        error: error
      );
  try {
    final d = _load(p, src, len);
    if (d == ffi.nullptr) return done(null, error: _errDamaged);
    final pages = p.FPDF_GetPageCount(d);
    p.FPDF_CloseDocument(d);
    if (pages <= 0) return done(null, error: _errNoPages);

    // Already inside the window: keep the file exactly as it is.
    if (len >= job.minBytes && len <= job.maxBytes) {
      return done(job.pdf, pages: pages);
    }

    var result = job.pdf;
    _Shrunk? shrunk;
    if (len > job.maxBytes) {
      shrunk = _shrink(p, src, job);
      if (shrunk == null) return done(null, pages: pages);
      result = shrunk.bytes;
    }

    var padded = 0;
    if (result.length < job.minBytes) {
      // Pad with a valid incremental update. That needs a classic
      // cross-reference table: re-write with one if the file has a
      // cross-reference stream.
      final target = job.minBytes + (job.maxBytes - job.minBytes) ~/ 4;
      var base = result;
      var withPad = PdfCompressor.padPdf(base, target);
      if (withPad == null) {
        final classic = _classic(base) ?? _resave(p, src, len);
        if (classic != null) {
          base = classic;
          withPad = PdfCompressor.padPdf(base, target);
        }
      }
      if (withPad == null || withPad.length > job.maxBytes) {
        return done(null, pages: pages);
      }
      padded = withPad.length - base.length;
      result = withPad;
    }

    // Safety net: same pages, same text on every page. Anything else means
    // the content changed, so don't use it.
    if (!_sameText(p, src, len, result)) return done(null, pages: pages);
    return done(result,
        pages: pages,
        q: shrunk?.quality ?? 0,
        dpi: shrunk?.dpi ?? 0,
        replaced: shrunk?.replaced ?? 0,
        padded: padded);
  } finally {
    malloc.free(src);
  }
}

PdfFile? _parse(Uint8List b) {
  try {
    return PdfFile.parse(b);
  } catch (_) {
    return null;
  }
}

/// The same file with a classic cross-reference table (for padding).
Uint8List? _classic(Uint8List b) {
  final f = _parse(b);
  if (f == null) return null;
  try {
    return saveCompact(PdfRewriter(f), classic: true);
  } catch (_) {
    return null;
  }
}

/// Object numbers of the image streams in [f], by md5 of their stored data
/// (what PDFium reports as the picture's raw data).
Map<String, List<int>> _imageStreams(PdfFile f) {
  final out = <String, List<int>>{};
  for (final n in f.objectNumbers) {
    final o = f.get(n);
    if (o is! PdfStream) continue;
    if (o.dict['Subtype'] != const PdfName('Image')) continue;
    out.putIfAbsent(md5.convert(o.raw).toString(), () => []).add(n);
  }
  return out;
}

/// Smallest-change result under the maximum, or null.
_Shrunk? _shrink(
    pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, _CompressJob job) {
  // 1. Lossless: drop unused objects and pack the rest. Often enough for
  //    text PDFs, and nothing changes visually.
  final compact = tidyPdf(TidyJob(job.pdf));
  if (compact != null && compact.length <= job.maxBytes) {
    return (bytes: compact, quality: 0, dpi: 0, replaced: 0);
  }

  final basePdf = compact ?? job.pdf;
  // 2. Pictures. Start from the compacted PDF when available so baseSize and
  //    replaced streams reflect dead objects already removed.
  final moved = moveInlineImagesOut(basePdf);
  _Shrunk? runOn(Uint8List work, bool needsAlloc) {
    final workSrc = needsAlloc ? malloc<ffi.Uint8>(work.length) : src;
    if (needsAlloc) workSrc.asTypedList(work.length).setAll(0, work);
    try {
      return _shrinkPictures(p, src, workSrc, work, job);
    } finally {
      if (needsAlloc) malloc.free(workSrc);
    }
  }

  if (moved != null) {
    final res = runOn(moved, true);
    if (res != null) return res;
  }
  if (compact != null) {
    return runOn(compact, true);
  }
  return runOn(job.pdf, false);
}

/// Step 2 of [_shrink] on [work] (the file with inline images moved out, or
/// the original). [src] is the original, for the render check.
_Shrunk? _shrinkPictures(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src,
    ffi.Pointer<ffi.Uint8> workSrc, Uint8List work, _CompressJob job) {
  final len = work.length;
  var baseSize = len;
  var file = _parse(work);
  if (file == null) {
    // Our reader can't follow this file's structure; PDFium can. A plain
    // PDFium re-save gives a clean file with the same stored pictures.
    final re = _resave(p, workSrc, len);
    if (re != null) {
      file = _parse(re);
      baseSize = re.length;
    }
  }
  if (file == null) return null;
  final streams = _imageStreams(file);
  final found = _findPictures(p, workSrc, len);
  if (found == null) return null;
  // Only pictures stored as image objects can be replaced (not inline ones).
  final pics = [
    for (final x in found)
      if (streams.containsKey(x.group)) x
  ];
  if (pics.isEmpty) return null;
  final groups = _groups(pics);

  // Decode every picture once, at the first resolution cap; lower caps are
  // derived from these copies. Those copies must fit in memory on a phone:
  // start at the highest cap whose pictures stay within the pixel budget.
  int pixelsAt(int cap) {
    var total = 0;
    for (final uses in groups.values) {
      final (w, h) = _groupSize(pics, uses, cap);
      total += w * h;
    }
    return total;
  }

  // Normal steps go no lower than 72 DPI (below that, text in scans can't be
  // read). Lower steps are only used when memory rules the normal ones out.
  var caps = <int>{
    for (final s in PdfCompressor._dpiSteps)
      math.max(72, (job.targetDpi * s).round()),
  }.where((c) => c <= job.targetDpi && pixelsAt(c) <= job.pixelBudget).toList();
  if (caps.isEmpty) {
    caps = const [60, 48, 36]
        .where((c) => c <= job.targetDpi && pixelsAt(c) <= job.pixelBudget)
        .toList();
  }
  if (caps.isEmpty) return null; // too many pictures to handle safely
  final first = _scaledGroups(p, workSrc, len, pics, groups, caps.first);
  if (first == null) return null;

  int copiesOf(String g) => streams[g]?.length ?? 1;
  int rawOf(String g) => pics[groups[g]!.first].rawBytes;

  // Quick feasibility check at the lowest cap and quality: when even that is
  // clearly too big, stop now and let the caller rebuild pages instead.
  // Bytes per pixel are measured on the pictures already decoded and
  // applied to the pixel counts at the lowest cap (no extra resize).
  final lowPixels = {
    for (final g in first.keys)
      g: () {
        final (w, h) = _groupSize(pics, groups[g]!, caps.last);
        return math.min(w * h, first[g]!.width * first[g]!.height);
      }()
  };
  final est = _estimate(
      baseSize, first, rawOf, copiesOf, PdfCompressor.minQuality,
      pixelsOf: (g) => lowPixels[g]!);
  if (est > job.maxBytes * 1.15) return null;

  final excluded = <String>{};
  _Shrunk? best;
  for (final cap in caps) {
    final scaled =
        cap == caps.first ? first : _rescaleGroups(first, pics, groups, cap);
    final r = _fitAtCap(p, src, job, file, streams, pics, groups, scaled, cap,
        excluded, baseSize, rawOf, copiesOf);
    if (r != null && r.quality >= PdfCompressor._goodQuality) return r;
    if (r != null && (best == null || r.quality > best.quality)) best = r;
  }
  return best;
}

/// Same page count and the same text (whitespace-insensitive) on every page.
bool _sameText(
    pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len, Uint8List other) {
  final mem = malloc<ffi.Uint8>(other.length);
  mem.asTypedList(other.length).setAll(0, other);
  final a = _load(p, src, len), b = _load(p, mem, other.length);
  try {
    if (a == ffi.nullptr || b == ffi.nullptr) return false;
    final n = p.FPDF_GetPageCount(a);
    if (n != p.FPDF_GetPageCount(b)) return false;
    for (var i = 0; i < n; i++) {
      final ta = _pageText(p, a, i), tb = _pageText(p, b, i);
      if (ta == null || ta != tb) return false;
    }
    return true;
  } finally {
    if (a != ffi.nullptr) p.FPDF_CloseDocument(a);
    if (b != ffi.nullptr) p.FPDF_CloseDocument(b);
    malloc.free(mem);
  }
}

String? _pageText(pdfium.PDFium p, pdfium.FPDF_DOCUMENT d, int index) {
  final page = p.FPDF_LoadPage(d, index);
  if (page == ffi.nullptr) return null;
  try {
    final tp = p.FPDFText_LoadPage(page);
    if (tp == ffi.nullptr) return null;
    try {
      final n = p.FPDFText_CountChars(tp);
      if (n <= 0) return '';
      final buf = malloc<ffi.UnsignedShort>(n + 1);
      try {
        final got = p.FPDFText_GetText(tp, 0, n, buf);
        final units = buf.cast<ffi.Uint16>().asTypedList(math.max(0, got - 1));
        return String.fromCharCodes(units)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      } finally {
        malloc.free(buf);
      }
    } finally {
      p.FPDFText_ClosePage(tp);
    }
  } finally {
    p.FPDF_ClosePage(page);
  }
}

pdfium.FPDF_DOCUMENT _load(
        pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len) =>
    p.FPDF_LoadMemDocument64(src.cast(), len, ffi.nullptr);

/// A 2D affine matrix (a b c d e f) as in PDF.
typedef _M = (double, double, double, double, double, double);

const _identity = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0);

/// [m1] applied first, then [m2].
_M _mul(_M m1, _M m2) => (
      m1.$1 * m2.$1 + m1.$2 * m2.$3,
      m1.$1 * m2.$2 + m1.$2 * m2.$4,
      m1.$3 * m2.$1 + m1.$4 * m2.$3,
      m1.$3 * m2.$2 + m1.$4 * m2.$4,
      m1.$5 * m2.$1 + m1.$6 * m2.$3 + m2.$5,
      m1.$5 * m2.$2 + m1.$6 * m2.$4 + m2.$6,
    );

/// Pictures worth considering (on the pages and inside forms), or null
/// when the document can't be read.
List<_Pic>? _findPictures(
    pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    return using((Arena a) {
      final w = a<ffi.UnsignedInt>(), h = a<ffi.UnsignedInt>();
      final meta = a<pdfium.FPDF_IMAGEOBJ_METADATA>();
      final m = a<pdfium.FS_MATRIX>();
      final found = <_Pic>[];

      _M? matrixOf(pdfium.FPDF_PAGEOBJECT o) {
        if (p.FPDFPageObj_GetMatrix(o, m) == 0) return null;
        final r = m.ref;
        return (r.a, r.b, r.c, r.d, r.e, r.f);
      }

      void walk(pdfium.FPDF_PAGE page, int pageIndex, pdfium.FPDF_PAGEOBJECT o,
          List<int> path, _M parent, int depth) {
        final type = p.FPDFPageObj_GetType(o);
        if (type == _formObject && depth < 8) {
          final fm = matrixOf(o);
          if (fm == null) return;
          final combined = _mul(fm, parent);
          final n = p.FPDFFormObj_CountObjects(o);
          for (var k = 0; k < n; k++) {
            final child = p.FPDFFormObj_GetObject(o, k);
            if (child == ffi.nullptr) continue;
            walk(page, pageIndex, child, [...path, k], combined, depth + 1);
          }
          return;
        }
        if (type != _imageObject) return;
        if (p.FPDFPageObj_HasTransparency(o) != 0) return; // masks, alpha
        if (p.FPDFImageObj_GetImagePixelSize(o, w, h) == 0) return;
        if (w.value < 64 || h.value < 64) return;
        if (p.FPDFImageObj_GetImageMetadata(o, page, meta) != 0 &&
            meta.ref.bits_per_pixel <= 1) {
          return; // fax-style 1-bit scans: JPEG would blur and grow them
        }
        final im = matrixOf(o);
        if (im == null) return;
        // Size drawn on the page from the full matrix (unit square -> page),
        // so rotated, skewed or form-scaled pictures get their true
        // resolution.
        final full = _mul(im, parent);
        final ptArea = (full.$1 * full.$4 - full.$2 * full.$3).abs();
        if (ptArea < 1) return;
        final ptW = math.sqrt(full.$1 * full.$1 + full.$2 * full.$2);
        final ptH = math.sqrt(full.$3 * full.$3 + full.$4 * full.$4);
        final dpi = math.sqrt(w.value * h.value / ptArea) * 72;
        final dpiX = w.value / math.max(0.5, ptW) * 72;
        final dpiY = h.value / math.max(0.5, ptH) * 72;
        var l = double.infinity, b = double.infinity;
        var r = double.negativeInfinity, t = double.negativeInfinity;
        for (final (x, y) in const [
          (0.0, 0.0),
          (1.0, 0.0),
          (0.0, 1.0),
          (1.0, 1.0)
        ]) {
          final px = x * full.$1 + y * full.$3 + full.$5;
          final py = x * full.$2 + y * full.$4 + full.$6;
          l = math.min(l, px);
          r = math.max(r, px);
          b = math.min(b, py);
          t = math.max(t, py);
        }
        final raw = p.FPDFImageObj_GetImageDataRaw(o, ffi.nullptr, 0);
        if (raw <= 0) return;
        final buf = malloc<ffi.Uint8>(raw); // freed right away: can be large
        final String key;
        try {
          p.FPDFImageObj_GetImageDataRaw(o, buf.cast(), raw);
          key = md5.convert(buf.asTypedList(raw)).toString();
        } finally {
          malloc.free(buf);
        }
        found.add(_Pic(pageIndex, path, w.value, h.value, dpi, dpiX, dpiY, raw,
            l, b, r, t, key));
      }

      for (var i = 0; i < p.FPDF_GetPageCount(d); i++) {
        final page = p.FPDF_LoadPage(d, i);
        if (page == ffi.nullptr) return null;
        try {
          final n = p.FPDFPage_CountObjects(page);
          for (var k = 0; k < n; k++) {
            walk(page, i, p.FPDFPage_GetObject(page, k), [k], _identity, 0);
          }
        } finally {
          p.FPDF_ClosePage(page);
        }
      }
      return found;
    });
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

pdfium.FPDF_PAGEOBJECT _objectAt(
    pdfium.PDFium p, pdfium.FPDF_PAGE page, List<int> path) {
  var o = p.FPDFPage_GetObject(page, path.first);
  for (final k in path.skip(1)) {
    if (o == ffi.nullptr) return o;
    o = p.FPDFFormObj_GetObject(o, k);
  }
  return o;
}

/// Each stored picture decoded once and reduced to the size its largest use
/// needs at [cap] DPI (missing entries could not be decoded).
Map<String, img.Image>? _scaledGroups(
    pdfium.PDFium p,
    ffi.Pointer<ffi.Uint8> src,
    int len,
    List<_Pic> pics,
    Map<String, List<int>> groups,
    int cap) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    final out = <String, img.Image>{};
    // One representative use per group, grouped by page to load each once.
    final byPage = <int, List<String>>{};
    for (final g in groups.keys) {
      byPage.putIfAbsent(pics[groups[g]!.first].page, () => []).add(g);
    }
    for (final e in byPage.entries) {
      final page = p.FPDF_LoadPage(d, e.key);
      if (page == ffi.nullptr) return null;
      try {
        for (final g in e.value) {
          final use = pics[groups[g]!.first];
          final o = _objectAt(p, page, use.path);
          if (o == ffi.nullptr) continue;
          final bm = p.FPDFImageObj_GetBitmap(o);
          if (bm == ffi.nullptr) continue;
          try {
            final fmt = p.FPDFBitmap_GetFormat(bm);
            final ch = switch (fmt) { 1 => 1, 2 => 3, 3 || 4 => 4, _ => 0 };
            if (ch == 0) continue;
            final bw = p.FPDFBitmap_GetWidth(bm),
                bh = p.FPDFBitmap_GetHeight(bm);
            final stride = p.FPDFBitmap_GetStride(bm);
            final buf = p.FPDFBitmap_GetBuffer(bm)
                .cast<ffi.Uint8>()
                .asTypedList(stride * bh);
            var (tw, th) = _groupSize(pics, groups[g]!, cap);
            if (tw >= bw || th >= bh) {
              tw = bw;
              th = bh;
            }
            // Straight from PDFium's buffer to RGB at the target size (image
            // data is opaque here: transparent pictures are skipped).
            final rgb = _downscaleToRgb(buf, bw, bh, stride, ch, tw, th);
            final im = img.Image.fromBytes(
                width: tw, height: th, bytes: rgb.buffer, numChannels: 3);
            // Text in scans stays crisp after a big reduction.
            final factor = bw / tw;
            if (factor >= 1.5) _unsharp(rgb, tw, th, factor >= 3 ? 0.45 : 0.3);
            // Grey pictures (most scans): equal channels, so JPEG spends
            // nothing on colour noise.
            if (_isGrey(rgb)) _makeGrey(rgb);
            out[g] = im;
          } finally {
            p.FPDFBitmap_Destroy(bm);
          }
        }
      } finally {
        p.FPDF_ClosePage(page);
      }
    }
    return out;
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

/// Area-average downscale of a PDFium bitmap buffer ([ch] = 1 grey,
/// 3 BGR, 4 BGRx) to packed RGB at [tw] x [th]. Works row by row with
/// integer weights, so memory stays small and it is fast.
Uint8List _downscaleToRgb(
    Uint8List src, int sw, int sh, int stride, int ch, int tw, int th) {
  final rOff = ch == 1 ? 0 : 2, gOff = ch == 1 ? 0 : 1;
  final out = Uint8List(tw * th * 3);
  if (tw == sw && th == sh) {
    for (var y = 0; y < sh; y++) {
      var sp = y * stride, dp = y * tw * 3;
      for (var x = 0; x < sw; x++, sp += ch, dp += 3) {
        out[dp] = src[sp + rOff];
        out[dp + 1] = src[sp + gOff];
        out[dp + 2] = src[sp];
      }
    }
    return out;
  }
  final fx = sw / tw, fy = sh / th;
  // Per output column: first source pixel, count, first/last weights (/256).
  final c0 = Int32List(tw),
      cn = Int32List(tw),
      cwf = Int32List(tw),
      cwl = Int32List(tw);
  for (var x = 0; x < tw; x++) {
    final a = x * fx, b = math.min(sw.toDouble(), (x + 1) * fx);
    final s0 = a.floor(), s1 = math.min(sw, b.ceil());
    c0[x] = s0;
    cn[x] = math.max(1, s1 - s0);
    cwf[x] = ((math.min(b, s0 + 1.0) - a) * 256).round();
    cwl[x] = cn[x] > 1 ? ((b - (s1 - 1)) * 256).round() : cwf[x];
  }
  final row = Int32List(tw * 3); // one source row reduced horizontally
  final acc = List<int>.filled(tw * 3, 0);
  var cached = -1;
  void reduceRow(int r) {
    if (r == cached) return;
    cached = r;
    final base = r * stride;
    for (var x = 0; x < tw; x++) {
      final n = cn[x];
      var p = base + c0[x] * ch;
      var sr = 0, sg = 0, sb = 0;
      for (var k = 0; k < n; k++, p += ch) {
        final w = k == 0 ? cwf[x] : (k == n - 1 ? cwl[x] : 256);
        sr += src[p + rOff] * w;
        sg += src[p + gOff] * w;
        sb += src[p] * w;
      }
      final o = x * 3;
      row[o] = sr;
      row[o + 1] = sg;
      row[o + 2] = sb;
    }
  }

  final norm = fx * 256 * fy * 256;
  for (var y = 0; y < th; y++) {
    final a = y * fy, b = math.min(sh.toDouble(), (y + 1) * fy);
    final r0 = a.floor(), r1 = math.min(sh, b.ceil());
    acc.fillRange(0, acc.length, 0);
    final n = math.max(1, r1 - r0);
    final wf = ((math.min(b, r0 + 1.0) - a) * 256).round();
    final wl = n > 1 ? ((b - (r1 - 1)) * 256).round() : wf;
    for (var k = 0; k < n; k++) {
      final r = math.min(sh - 1, r0 + k);
      reduceRow(r);
      final w = k == 0 ? wf : (k == n - 1 ? wl : 256);
      for (var i = 0; i < acc.length; i++) {
        acc[i] += row[i] * w;
      }
    }
    final o = y * tw * 3;
    for (var i = 0; i < acc.length; i++) {
      final v = (acc[i] / norm).round();
      out[o + i] = v < 0 ? 0 : (v > 255 ? 255 : v);
    }
  }
  return out;
}

/// Light 3x3 unsharp mask on packed RGB, in place.
void _unsharp(Uint8List rgb, int w, int h, double amount) {
  if (w < 3 || h < 3) return;
  final orig = Uint8List.fromList(rgb);
  final k = (amount * 256).round();
  final rowLen = w * 3;
  for (var y = 1; y < h - 1; y++) {
    final up = (y - 1) * rowLen, mid = y * rowLen, down = (y + 1) * rowLen;
    for (var i = 3; i < rowLen - 3; i++) {
      final c = orig[mid + i];
      final blur = (orig[up + i - 3] +
              orig[up + i] +
              orig[up + i + 3] +
              orig[mid + i - 3] +
              c +
              orig[mid + i + 3] +
              orig[down + i - 3] +
              orig[down + i] +
              orig[down + i + 3]) ~/
          9;
      final v = c + (((c - blur) * k) >> 8);
      rgb[mid + i] = v < 0 ? 0 : (v > 255 ? 255 : v);
    }
  }
}

/// True when the picture has (almost) no colour.
bool _isGrey(Uint8List rgb) {
  final n = rgb.length ~/ 3;
  final step = math.max(1, n ~/ 40000);
  var sum = 0, count = 0;
  for (var i = 0; i < n; i += step) {
    final o = i * 3;
    final r = rgb[o], g = rgb[o + 1], b = rgb[o + 2];
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    sum += mx - mn;
    count++;
  }
  return count > 0 && sum / count < 8;
}

void _makeGrey(Uint8List rgb) {
  for (var o = 0; o + 2 < rgb.length; o += 3) {
    final l = (rgb[o] * 299 + rgb[o + 1] * 587 + rgb[o + 2] * 114) ~/ 1000;
    rgb[o] = l;
    rgb[o + 1] = l;
    rgb[o + 2] = l;
  }
}

/// [first] (pictures at the first cap) reduced further to [cap] DPI.
Map<String, img.Image> _rescaleGroups(Map<String, img.Image> first,
        List<_Pic> pics, Map<String, List<int>> groups, int cap) =>
    {
      for (final e in first.entries)
        e.key: () {
          final (w, h) = _groupSize(pics, groups[e.key]!, cap);
          return w >= e.value.width && h >= e.value.height
              ? e.value
              : ImageQuality.resize(
                  e.value,
                  math.min(e.value.width, w),
                  math.min(e.value.height, h),
                );
        }(),
    };

Uint8List _jpeg(img.Image im, int q) => Uint8List.fromList(
    img.encodeJpg(im, quality: q, chroma: img.JpegChroma.yuv420));

/// Writes [file] with the given pictures replaced, compactly.
Uint8List _rewriteObjects(
    PdfFile file, Map<String, List<int>> streams, Map<String, _Repl> repl) {
  final w = PdfRewriter(file);
  for (final e in repl.entries) {
    for (final n in streams[e.key] ?? const <int>[]) {
      final old = file.get(n);
      if (old is! PdfStream) continue;
      final r = e.value;
      final d = <String, Object?>{
        for (final k in old.dict.entries)
          if (!const {
            'Filter',
            'DecodeParms',
            'Length',
            'ColorSpace',
            'BitsPerComponent',
            'Width',
            'Height',
            'Decode',
            'ImageMask',
            'Alternates',
            'Mask',
          }.contains(k.key))
            k.key: k.value,
        'Width': r.width,
        'Height': r.height,
        'ColorSpace': PdfName(r.grey ? 'DeviceGray' : 'DeviceRGB'),
        'BitsPerComponent': 8,
        'Filter': const PdfName('DCTDecode'),
      };
      // A stencil mask stream may stay (it may have its own size); a
      // colour-key mask refers to the old colours and can't.
      final mask = old.dict['Mask'];
      if (mask is PdfRef) d['Mask'] = mask;
      w.replace(PdfRef(n), PdfStream(d, r.jpeg));
    }
  }
  return saveCompact(w);
}

/// Best JPEG quality at this resolution cap that fits, or null.
_Shrunk? _fitAtCap(
  pdfium.PDFium p,
  ffi.Pointer<ffi.Uint8> src,
  _CompressJob job,
  PdfFile file,
  Map<String, List<int>> streams,
  List<_Pic> pics,
  Map<String, List<int>> groups,
  Map<String, img.Image> allScaled,
  int cap,
  Set<String> excluded,
  int baseSize,
  int Function(String) rawOf,
  int Function(String) copiesOf,
) {
  // Pictures that failed the render check stay as they are.
  Map<String, img.Image> usable() => {
        for (final e in allScaled.entries)
          if (!excluded.contains(e.key)) e.key: e.value
      };
  if (usable().isEmpty) return null;
  // Estimates per quality, for the current set of pictures.
  var estCache = <int, int>{};
  int estAt(int q) => estCache.putIfAbsent(
      q, () => _estimate(baseSize, usable(), rawOf, copiesOf, q));
  // Highest quality whose (calibrated) estimate fits [limit].
  int bestQ(double calib, double limit) {
    var lo = PdfCompressor.minQuality, hi = 85, q = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (estAt(mid) * calib <= limit) {
        q = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return q;
  }

  var q = bestQ(1.0, job.maxBytes.toDouble());
  if (q < 0) {
    q = PdfCompressor.minQuality; // still try: estimates can be pessimistic
  }

  // Exact builds: the first one calibrates the estimate, the next aims close
  // to the limit (up for better quality, or down if it was too big).
  _Shrunk? fits; // smallest-change result known to fit and pass the check
  var triedUp = false;
  for (var attempt = 0; attempt < 8; attempt++) {
    final todo = usable();
    if (todo.isEmpty) return fits;
    final keys = todo.keys.toList();
    final jpgs = [for (final k in keys) _jpeg(todo[k]!, q)];
    final repl = <String, _Repl>{};
    for (var i = 0; i < keys.length; i++) {
      // Only worth it when clearly smaller than what is stored now.
      if (jpgs[i].length >= rawOf(keys[i]) * 0.9) continue;
      final im = todo[keys[i]]!;
      repl[keys[i]] = (
        jpeg: jpgs[i],
        width: im.width,
        height: im.height,
        // img.encodeJpg always outputs 3-component YCbCr; _makeGrey zeros chroma
        // so DeviceRGB matches the encoded SOF0 stream reliably.
        grey: false,
      );
    }
    if (repl.isEmpty) return fits;
    final out = _rewriteObjects(file, streams, repl);
    final calib = out.length / math.max(1, estAt(q));
    if (out.length <= job.maxBytes) {
      // Every replaced picture must still show up where it was; never ship
      // a page that looks different.
      final uses = [for (final g in repl.keys) ...groups[g]!];
      final bad = _badReplacements(p, src, job.pdf.length, out, pics, uses);
      if (bad == null) return fits;
      if (bad.isNotEmpty) {
        for (final j in bad) {
          excluded.add(pics[j].group); // the whole stored picture stays
        }
        estCache = {};
        continue; // rebuild without them, same quality
      }
      final result = (bytes: out, quality: q, dpi: cap, replaced: repl.length);
      // Well under the limit: one try at a better quality.
      if (!triedUp && q < 85 && out.length < job.maxBytes * 0.85) {
        final up = bestQ(calib, job.maxBytes * 0.97);
        if (up > q) {
          triedUp = true;
          fits = result;
          q = up;
          continue;
        }
      }
      return result;
    }
    if (fits != null) return fits; // the better-quality try didn't fit
    if (q <= PdfCompressor.minQuality) return null;
    final down = bestQ(calib, job.maxBytes * 0.97);
    q = math.max(
        PdfCompressor.minQuality, math.min(q - 3, down < 0 ? q - 10 : down));
  }
  return fits;
}

/// Replaced pictures that don't look like the original any more (compared
/// on low-resolution renders of both files), or null if the check itself
/// couldn't run.
Set<int>? _badReplacements(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len,
    Uint8List out, List<_Pic> pics, Iterable<int> replaced) {
  final byPage = <int, List<int>>{};
  for (final j in replaced) {
    byPage.putIfAbsent(pics[j].page, () => []).add(j);
  }
  if (byPage.isEmpty) return {};
  final outMem = malloc<ffi.Uint8>(out.length);
  outMem.asTypedList(out.length).setAll(0, out);
  final da = _load(p, src, len), db = _load(p, outMem, out.length);
  try {
    if (da == ffi.nullptr || db == ffi.nullptr) return null;
    final bad = <int>{};
    for (final e in byPage.entries) {
      final onPage = [for (final j in e.value) pics[j]];
      final ra = _renderGrey(p, da, e.key, onPage),
          rb = _renderGrey(p, db, e.key, onPage);
      if (ra == null || rb == null || ra.w != rb.w || ra.h != rb.h) return null;
      // Nothing outside the replaced pictures may change. If it does, leave
      // every picture on that page alone.
      if (!_restOfPageMatches(ra, rb)) {
        bad.addAll(e.value);
        continue;
      }
      for (var k = 0; k < e.value.length; k++) {
        if (!_regionMatches(ra, rb, ra.rects[k])) bad.add(e.value[k]);
      }
    }
    return bad;
  } finally {
    if (da != ffi.nullptr) p.FPDF_CloseDocument(da);
    if (db != ffi.nullptr) p.FPDF_CloseDocument(db);
    malloc.free(outMem);
  }
}

/// Grey render of a page plus each picture's pixel rectangle in it.
typedef _Grey = ({
  Uint8List px,
  int w,
  int h,
  List<(int, int, int, int)> rects
});

/// Page [index] rendered in grey with the long side at ~560 px, as shown
/// (page rotation applied). Picture rectangles come from PDFium's own
/// page-to-device mapping, so rotation and page-box offsets are handled.
_Grey? _renderGrey(
    pdfium.PDFium p, pdfium.FPDF_DOCUMENT d, int index, List<_Pic> pics) {
  final page = p.FPDF_LoadPage(d, index);
  if (page == ffi.nullptr) return null;
  try {
    final pw = p.FPDF_GetPageWidthF(page), ph = p.FPDF_GetPageHeightF(page);
    if (pw <= 0 || ph <= 0) return null;
    final scale = 560 / math.max(pw, ph);
    final w = math.max(1, (pw * scale).round()),
        h = math.max(1, (ph * scale).round());
    final rects = using((Arena a) {
      final dx = a<ffi.Int>(), dy = a<ffi.Int>();
      return [
        for (final pic in pics)
          () {
            var x0 = w, y0 = h, x1 = 0, y1 = 0;
            for (final (x, y) in [
              (pic.left, pic.bottom),
              (pic.left, pic.top),
              (pic.right, pic.bottom),
              (pic.right, pic.top),
            ]) {
              p.FPDF_PageToDevice(page, 0, 0, w, h, 0, x, y, dx, dy);
              x0 = math.min(x0, dx.value);
              x1 = math.max(x1, dx.value);
              y0 = math.min(y0, dy.value);
              y1 = math.max(y1, dy.value);
            }
            // One pixel of slack for anti-aliased edges.
            return (
              (x0 - 1).clamp(0, w),
              (y0 - 1).clamp(0, h),
              (x1 + 2).clamp(0, w),
              (y1 + 2).clamp(0, h),
            );
          }(),
      ];
    });
    final bm = p.FPDFBitmap_Create(w, h, 0);
    if (bm == ffi.nullptr) return null;
    try {
      p.FPDFBitmap_FillRect(bm, 0, 0, w, h, 0xFFFFFFFF);
      p.FPDF_RenderPageBitmap(bm, page, 0, 0, w, h, 0, 0);
      final stride = p.FPDFBitmap_GetStride(bm);
      final buf =
          p.FPDFBitmap_GetBuffer(bm).cast<ffi.Uint8>().asTypedList(stride * h);
      final grey = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final o = y * stride + x * 4; // BGRx
          grey[y * w + x] =
              (buf[o + 2] * 299 + buf[o + 1] * 587 + buf[o] * 114) ~/ 1000;
        }
      }
      return (px: grey, w: w, h: h, rects: rects);
    } finally {
      p.FPDFBitmap_Destroy(bm);
    }
  } finally {
    p.FPDF_ClosePage(page);
  }
}

/// Everything outside the replaced pictures renders the same in both: at
/// most 0.05 % of those pixels may differ by more than 32 grey levels.
bool _restOfPageMatches(_Grey a, _Grey b) {
  final mask = Uint8List(a.w * a.h);
  for (final (x0, y0, x1, y1) in a.rects) {
    for (var y = y0; y < y1; y++) {
      if (x1 > x0) mask.fillRange(y * a.w + x0, y * a.w + x1, 1);
    }
  }
  var outside = 0, changed = 0;
  for (var i = 0; i < mask.length; i++) {
    if (mask[i] == 1) continue;
    outside++;
    if ((a.px[i] - b.px[i]).abs() > 32) changed++;
  }
  return outside == 0 || changed <= outside * 0.0005;
}

/// The picture's area looks alike in both renders: small average
/// difference, and (where the original has detail) a strong correlation.
/// A dropped or garbled picture fails both.
bool _regionMatches(_Grey a, _Grey b, (int, int, int, int) rect) {
  final (x0, y0, x1, y1) = rect;
  var n = 0;
  double sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0, mad = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final va = a.px[y * a.w + x].toDouble(),
          vb = b.px[y * b.w + x].toDouble();
      n++;
      sa += va;
      sb += vb;
      saa += va * va;
      sbb += vb * vb;
      sab += va * vb;
      mad += (va - vb).abs();
    }
  }
  if (n == 0) return true;
  mad /= n;
  final varA = saa / n - math.pow(sa / n, 2),
      varB = sbb / n - math.pow(sb / n, 2);
  if (mad > 25) return false;
  if (varA < 25) return true; // flat area: the small difference is enough
  if (varB < 1) return false; // detail vanished
  final corr = (sab / n - (sa / n) * (sb / n)) / math.sqrt(varA * varB);
  return corr > 0.75;
}

/// A plain PDFium re-save with a classic cross-reference table.
Uint8List? _resave(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    return _save(p, d);
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

typedef _WriteBlockNative = ffi.Int Function(
    ffi.Pointer<pdfium.FPDF_FILEWRITE_>,
    ffi.Pointer<ffi.Void>,
    ffi.UnsignedLong);

Uint8List? _save(pdfium.PDFium p, pdfium.FPDF_DOCUMENT d) {
  final out = BytesBuilder(copy: false);
  int write(ffi.Pointer<pdfium.FPDF_FILEWRITE_> _, ffi.Pointer<ffi.Void> data,
      int size) {
    out.add(Uint8List.fromList(data.cast<ffi.Uint8>().asTypedList(size)));
    return 1;
  }

  final cb = ffi.NativeCallable<_WriteBlockNative>.isolateLocal(write,
      exceptionalReturn: 0);
  try {
    return using((Arena a) {
      final fw = a<pdfium.FPDF_FILEWRITE>();
      fw.ref.version = 1;
      fw.ref.WriteBlock = cb.nativeFunction;
      // 2 = FPDF_NO_INCREMENTAL: a clean, classic cross-reference table.
      if (p.FPDF_SaveAsCopy(d, fw, 2) == 0) return null;
      return out.takeBytes();
    });
  } finally {
    cb.close();
  }
}

/// Estimated output size with the pictures at JPEG quality [q]: bytes per
/// pixel measured on a middle band of up to 3 of the largest pictures,
/// applied to all. A picture only counts as replaced when its JPEG is 10 %
/// smaller than what the PDF stores now (the same rule the exact build
/// uses); duplicates stored more than once all shrink.
int _estimate(int baseSize, Map<String, img.Image> scaled,
    int Function(String) rawOf, int Function(String) copiesOf, int q,
    {int Function(String)? pixelsOf}) {
  if (scaled.isEmpty) return baseSize;
  final keys = scaled.keys.toList()
    ..sort((a, b) => (scaled[b]!.width * scaled[b]!.height)
        .compareTo(scaled[a]!.width * scaled[a]!.height));
  final samples = <img.Image>[];
  for (final k in keys.take(3)) {
    final im = scaled[k]!;
    if (im.height >= 256) {
      // Four thin bands spread over the picture, stacked: a quarter of the
      // pixels, representative of top, middle and bottom.
      final band = im.height ~/ 16;
      final stack =
          img.Image(width: im.width, height: band * 4, numChannels: 3);
      final srcPx = im.toUint8List(), dst = stack.toUint8List();
      final rowLen = im.width * 3;
      for (var k = 0; k < 4; k++) {
        final y0 = (im.height * (2 * k + 1)) ~/ 8 - band ~/ 2;
        dst.setRange(
            k * band * rowLen, (k + 1) * band * rowLen, srcPx, y0 * rowLen);
      }
      samples.add(stack);
    } else {
      samples.add(im);
    }
  }
  final enc = [for (final s in samples) _jpeg(s, q)];
  var samplePx = 0, sampleBytes = 0;
  for (var i = 0; i < samples.length; i++) {
    samplePx += samples[i].width * samples[i].height;
    sampleBytes += enc[i].length;
  }
  final perPx = sampleBytes / samplePx;
  var size = baseSize;
  for (final e in scaled.entries) {
    final px = pixelsOf?.call(e.key) ?? e.value.width * e.value.height;
    final est = (perPx * px).round();
    final raw = rawOf(e.key);
    if (est < raw * 0.9) size += (est - raw) * copiesOf(e.key);
  }
  return size;
}
