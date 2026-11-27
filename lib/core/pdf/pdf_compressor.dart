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
      out = await PdfrxEntryFunctions.instance.compute(_compressInWorker, (
        pdf: pdf,
        module: Pdfrx.pdfiumModulePath,
        minBytes: minKb * 1024,
        maxBytes: maxKb * 1024,
        targetDpi: targetDpi,
        pixelBudget: pixelBudget,
      ));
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
  /// Works on files with a classic cross-reference table (what PDFium
  /// writes); returns null otherwise.
  static Uint8List? padPdf(Uint8List pdf, int targetBytes) {
    if (pdf.length >= targetBytes) return pdf;
    final s = latin1.decode(pdf, allowInvalid: true);
    final sx = s.lastIndexOf('startxref');
    if (sx < 0) return null;
    final prev = int.tryParse(
        RegExp(r'startxref\s+(\d+)').firstMatch(s.substring(sx))?.group(1) ?? '');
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
    final size = int.tryParse(
        RegExp(r'/Size\s+(\d+)').firstMatch(dict)?.group(1) ?? '');
    if (size == null) return null;
    dict = dict
        .replaceAll(RegExp(r'/Prev\s+\d+'), '')
        .replaceAll(RegExp(r'/XRefStm\s+\d+'), '')
        .replaceAll(RegExp(r'/Size\s+\d+'), '/Size ${size + 1}');
    dict = '$dict /Prev $prev';

    String build(int payloadLen) {
      final rng = math.Random(42);
      const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
      final payload = String.fromCharCodes(
          List.generate(payloadLen, (_) => abc.codeUnitAt(rng.nextInt(abc.length))));
      final objOffset = pdf.length + 1; // after the leading newline
      final obj = '$size 0 obj\n<< /Length $payloadLen >>\nstream\n$payload\nendstream\nendobj\n';
      final xrefPos = objOffset + obj.length;
      return '\n$obj'
          'xref\n$size 1\n${objOffset.toString().padLeft(10, '0')} 00000 n\r\n'
          'trailer\n<<$dict >>\nstartxref\n$xrefPos\n%%EOF\n';
    }

    final overhead = build(0).length;
    final payload = math.max(0, targetBytes - pdf.length - overhead);
    final tail = latin1.encode(build(payload));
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

/// One picture that may be replaced.
class _Pic {
  final int page, index;
  final int width, height; // pixels
  final double dpi; // effective resolution on the page
  final int rawBytes; // stored size in the PDF
  final double left, bottom, right, top; // bounds on the page, points

  /// Same stored picture (identical data) used more than once, e.g. a logo
  /// or a photo repeated on every page, shares a group.
  final String group;
  _Pic(this.page, this.index, this.width, this.height, this.dpi, this.rawBytes,
      this.left, this.bottom, this.right, this.top, this.group);

  /// Pixel size this picture gets at a resolution cap.
  (int, int) sizeAt(int cap) {
    final k = math.min(1.0, cap / dpi);
    return (math.max(1, (width * k).round()), math.max(1, (height * k).round()));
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

const _imageObject = 3; // FPDF_PAGEOBJ_IMAGE

/// Runs in pdfrx's PDFium worker isolate (font callbacks live there).
_CompressOutcome _compressInWorker(_CompressJob job) {
  final p = pdfium.getPdfium(modulePath: job.module);
  final len = job.pdf.length;
  final src = malloc<ffi.Uint8>(len);
  src.asTypedList(len).setAll(0, job.pdf);
  _CompressOutcome done(Uint8List? bytes,
          {int pages = 0, int q = 0, int dpi = 0, int replaced = 0, int padded = 0, int error = _errNone}) =>
      (bytes: bytes, quality: q, dpi: dpi, replaced: replaced, pages: pages, padded: padded, error: error);
  try {
    final d = _load(p, src, len);
    if (d == ffi.nullptr) return done(null, error: _errDamaged);
    final pages = p.FPDF_GetPageCount(d);
    p.FPDF_CloseDocument(d);
    if (pages <= 0) return done(null, error: _errNoPages);

    // Already inside the window: keep the file exactly as it is.
    if (len >= job.minBytes && len <= job.maxBytes) return done(job.pdf, pages: pages);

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
      // cross-reference table: PDFium writes one, so re-save the original
      // first if it uses a cross-reference stream.
      final target = job.minBytes + (job.maxBytes - job.minBytes) ~/ 4;
      var base = result;
      var withPad = PdfCompressor.padPdf(base, target);
      if (withPad == null && identical(base, job.pdf)) {
        final re = _rewrite(p, src, len, const {});
        if (re != null) {
          base = re;
          withPad = PdfCompressor.padPdf(base, target);
        }
      }
      if (withPad == null || withPad.length > job.maxBytes) return done(null, pages: pages);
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

/// Smallest-change result under the maximum, or null.
_Shrunk? _shrink(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, _CompressJob job) {
  final pics = _findPictures(p, src, job.pdf.length);
  if (pics == null) return null;
  if (pics.isEmpty) {
    // Nothing to shrink: a plain re-save is the best this path can do.
    final re = _rewrite(p, src, job.pdf.length, const {});
    if (re == null || re.length > job.maxBytes) return null;
    return (bytes: re, quality: 0, dpi: 0, replaced: 0);
  }
  // Decode every picture once, at the first resolution cap; lower caps are
  // derived from these copies. Those copies must fit in memory on a phone:
  // start at the highest cap whose pictures stay within the pixel budget.
  int pixelsAt(int cap) {
    final seen = <String>{};
    var total = 0;
    for (final pic in pics) {
      final (w, h) = pic.sizeAt(cap);
      if (seen.add('${pic.group}:$w:$h')) total += w * h;
    }
    return total;
  }
  // Normal steps go no lower than 72 DPI (below that, text in scans can't be
  // read). Lower steps are only used when memory rules the normal ones out.
  var caps = <int>{
    for (final s in PdfCompressor._dpiSteps) math.max(72, (job.targetDpi * s).round()),
  }.where((c) => c <= job.targetDpi && pixelsAt(c) <= job.pixelBudget).toList();
  if (caps.isEmpty) {
    caps = const [60, 48, 36]
        .where((c) => c <= job.targetDpi && pixelsAt(c) <= job.pixelBudget)
        .toList();
  }
  if (caps.isEmpty) return null; // too many pictures to handle safely
  final first = _scaledPictures(p, src, job.pdf.length, pics, caps.first);
  if (first == null) return null;

  // Quick feasibility check at the lowest cap and quality: when even that is
  // clearly too big, stop now and let the caller rebuild pages instead.
  final lowest = _rescale(first, pics, caps.last);
  if (_estimate(job, pics, lowest, PdfCompressor.minQuality) > job.maxBytes * 1.15) {
    return null;
  }

  final excluded = <int>{};
  _Shrunk? best;
  for (final cap in caps) {
    final scaled = cap == caps.first ? first : _rescale(first, pics, cap);
    final r = _fitAtCap(p, src, job, pics, scaled, cap, excluded);
    if (r != null && r.quality >= PdfCompressor._goodQuality) return r;
    if (r != null && (best == null || r.quality > best.quality)) best = r;
  }
  return best;
}

/// Same page count and the same text (whitespace-insensitive) on every page.
bool _sameText(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len, Uint8List other) {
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
        return String.fromCharCodes(units).replaceAll(RegExp(r'\s+'), ' ').trim();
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

pdfium.FPDF_DOCUMENT _load(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len) =>
    p.FPDF_LoadMemDocument64(src.cast(), len, ffi.nullptr);

/// Pictures worth considering, or null when the document can't be read.
List<_Pic>? _findPictures(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    return using((Arena a) {
      final w = a<ffi.UnsignedInt>(), h = a<ffi.UnsignedInt>();
      final l = a<ffi.Float>(), b = a<ffi.Float>(), r = a<ffi.Float>(), t = a<ffi.Float>();
      final meta = a<pdfium.FPDF_IMAGEOBJ_METADATA>();
      final m = a<pdfium.FS_MATRIX>();
      final found = <_Pic>[];
      for (var i = 0; i < p.FPDF_GetPageCount(d); i++) {
        final page = p.FPDF_LoadPage(d, i);
        if (page == ffi.nullptr) return null;
        try {
          final n = p.FPDFPage_CountObjects(page);
          for (var k = 0; k < n; k++) {
            final o = p.FPDFPage_GetObject(page, k);
            if (p.FPDFPageObj_GetType(o) != _imageObject) continue;
            if (p.FPDFPageObj_HasTransparency(o) != 0) continue; // masks, alpha
            if (p.FPDFImageObj_GetImagePixelSize(o, w, h) == 0) continue;
            if (w.value < 64 || h.value < 64) continue;
            if (p.FPDFImageObj_GetImageMetadata(o, page, meta) != 0 &&
                meta.ref.bits_per_pixel <= 1) {
              continue; // fax-style 1-bit scans: JPEG would blur and grow them
            }
            if (p.FPDFPageObj_GetBounds(o, l, b, r, t) == 0) continue;
            // Size drawn on the page from the image matrix (unit square ->
            // page), so rotated or skewed pictures get their true resolution.
            if (p.FPDFPageObj_GetMatrix(o, m) == 0) continue;
            final ptArea = (m.ref.a * m.ref.d - m.ref.b * m.ref.c).abs();
            if (ptArea < 1) continue;
            final dpi = math.sqrt(w.value * h.value / ptArea) * 72;
            final raw = p.FPDFImageObj_GetImageDataRaw(o, ffi.nullptr, 0);
            if (raw <= 0) continue;
            final buf = malloc<ffi.Uint8>(raw); // freed right away: can be large
            final String key;
            try {
              p.FPDFImageObj_GetImageDataRaw(o, buf.cast(), raw);
              key = md5.convert(buf.asTypedList(raw)).toString();
            } finally {
              malloc.free(buf);
            }
            found.add(_Pic(i, k, w.value, h.value, dpi, raw, l.value, b.value, r.value, t.value, key));
          }
        } finally {
          p.FPDF_ClosePage(page);
        }
      }
      // A picture used more than once is stored once. It is replaced on all
      // its pages or none, and only when the copies together are smaller
      // than the one stored original (see _fitAtCap).
      return found;
    });
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

/// Each picture decoded and reduced to at most [cap] DPI (same order as
/// [pics]; null entries could not be decoded).
List<img.Image?>? _scaledPictures(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len,
    List<_Pic> pics, int cap) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    final out = List<img.Image?>.filled(pics.length, null);
    final cache = <String, img.Image>{}; // group + size -> decoded copy
    final byPage = <int, List<int>>{};
    for (var j = 0; j < pics.length; j++) {
      byPage.putIfAbsent(pics[j].page, () => []).add(j);
    }
    for (final e in byPage.entries) {
      final page = p.FPDF_LoadPage(d, e.key);
      if (page == ffi.nullptr) return null;
      try {
        for (final j in e.value) {
          final (tw, th) = pics[j].sizeAt(cap);
          final key = '${pics[j].group}:$tw:$th';
          final hit = cache[key];
          if (hit != null) {
            out[j] = hit;
            continue;
          }
          final o = p.FPDFPage_GetObject(page, pics[j].index);
          final bm = p.FPDFImageObj_GetBitmap(o);
          if (bm == ffi.nullptr) continue;
          try {
            final fmt = p.FPDFBitmap_GetFormat(bm);
            final ch = switch (fmt) { 1 => 1, 2 => 3, 3 || 4 => 4, _ => 0 };
            if (ch == 0) continue;
            final bw = p.FPDFBitmap_GetWidth(bm), bh = p.FPDFBitmap_GetHeight(bm);
            final stride = p.FPDFBitmap_GetStride(bm);
            final bytes = Uint8List.fromList(
                p.FPDFBitmap_GetBuffer(bm).cast<ffi.Uint8>().asTypedList(stride * bh));
            var im = img.Image.fromBytes(
              width: bw,
              height: bh,
              bytes: bytes.buffer,
              rowStride: stride,
              numChannels: ch,
              order: ch == 1
                  ? img.ChannelOrder.red
                  : (ch == 3 ? img.ChannelOrder.bgr : img.ChannelOrder.bgra),
            );
            // Image data is opaque here (transparent pictures are skipped),
            // so drop the unused 4th byte without compositing.
            im = im.convert(format: img.Format.uint8, numChannels: 3, alpha: 255);
            final k = cap / pics[j].dpi;
            if (k < 1) {
              im = ImageQuality.resize(im, math.max(1, (im.width * k).round()),
                  math.max(1, (im.height * k).round()));
            }
            if (ImageQuality.colourfulness(im) < 8) im = ImageQuality.toGrey(im);
            out[j] = im;
            cache[key] = im;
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

Uint8List _jpeg(img.Image im, int q) =>
    Uint8List.fromList(img.encodeJpg(im, quality: q, chroma: img.JpegChroma.yuv420));

/// Best JPEG quality at this resolution cap that fits, or null.
_Shrunk? _fitAtCap(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, _CompressJob job,
    List<_Pic> pics, List<img.Image?> allScaled, int cap, Set<int> excluded) {
  // Pictures that failed the render check stay as they are.
  final scaled = [
    for (var j = 0; j < pics.length; j++) excluded.contains(j) ? null : allScaled[j]
  ];
  final idx = [for (var j = 0; j < pics.length; j++) if (scaled[j] != null) j];
  if (idx.isEmpty) return null;
  var lo = PdfCompressor.minQuality, hi = 85, q = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (_estimate(job, pics, scaled, mid) <= job.maxBytes) {
      q = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (q < 0) q = PdfCompressor.minQuality; // still try: estimates can be pessimistic

  // Exact builds, stepping quality down if the estimate was optimistic.
  for (var attempt = 0; attempt < 8; attempt++) {
    final replace = <int, Uint8List>{};
    final all = _groups(pics);
    final usable = <String, List<int>>{};
    for (final j in idx) {
      if (!excluded.contains(j)) usable.putIfAbsent(pics[j].group, () => []).add(j);
    }
    final encoded = Map<img.Image, Uint8List>.identity(); // same copy -> same JPEG
    for (final e in usable.entries) {
      // All uses of a stored picture, or none (else the original stays).
      if (e.value.length != all[e.key]!.length) continue;
      final jpgs = {
        for (final j in e.value) j: encoded.putIfAbsent(scaled[j]!, () => _jpeg(scaled[j]!, q))
      };
      final total = jpgs.values.fold<int>(0, (s, b) => s + b.length);
      if (total < pics[e.value.first].rawBytes * 0.9) replace.addAll(jpgs);
    }
    final keyed = {for (final e in replace.entries) (pics[e.key].page, pics[e.key].index): e.value};
    final out = _rewrite(p, src, job.pdf.length, keyed);
    if (out == null) return null;
    if (out.length <= job.maxBytes) {
      // Every replaced picture must still show up where it was. PDFium
      // silently drops some (e.g. inline images); never ship that.
      final bad = _badReplacements(p, src, job.pdf.length, out, pics, replace.keys);
      if (bad == null) return null;
      if (bad.isEmpty) {
        return (bytes: out, quality: q, dpi: cap, replaced: replace.length);
      }
      final groups = _groups(pics);
      for (final j in bad) {
        excluded.addAll(groups[pics[j].group]!); // the whole group stays
      }
      continue; // rebuild without them, same quality
    }
    if (q <= PdfCompressor.minQuality) return null;
    q = math.max(PdfCompressor.minQuality, (q * 0.8).floor());
  }
  return null;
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
      final ra = _renderGrey(p, da, e.key, onPage), rb = _renderGrey(p, db, e.key, onPage);
      if (ra == null || rb == null || ra.w != rb.w || ra.h != rb.h) return null;
      // Regenerating a page must not change anything outside the replaced
      // pictures (PDFium drops e.g. inline images it can't write back). If
      // it does, leave that whole page alone.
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
typedef _Grey = ({Uint8List px, int w, int h, List<(int, int, int, int)> rects});

/// Page [index] rendered in grey with the long side at ~700 px, as shown
/// (page rotation applied). Picture rectangles come from PDFium's own
/// page-to-device mapping, so rotation and page-box offsets are handled.
_Grey? _renderGrey(pdfium.PDFium p, pdfium.FPDF_DOCUMENT d, int index, List<_Pic> pics) {
  final page = p.FPDF_LoadPage(d, index);
  if (page == ffi.nullptr) return null;
  try {
    final pw = p.FPDF_GetPageWidthF(page), ph = p.FPDF_GetPageHeightF(page);
    if (pw <= 0 || ph <= 0) return null;
    final scale = 700 / math.max(pw, ph);
    final w = math.max(1, (pw * scale).round()), h = math.max(1, (ph * scale).round());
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
      final buf = p.FPDFBitmap_GetBuffer(bm).cast<ffi.Uint8>().asTypedList(stride * h);
      final grey = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final o = y * stride + x * 4; // BGRx
          grey[y * w + x] = (buf[o + 2] * 299 + buf[o + 1] * 587 + buf[o] * 114) ~/ 1000;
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
      final va = a.px[y * a.w + x].toDouble(), vb = b.px[y * b.w + x].toDouble();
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
  final varA = saa / n - math.pow(sa / n, 2), varB = sbb / n - math.pow(sb / n, 2);
  if (mad > 25) return false;
  if (varA < 25) return true; // flat area: the small difference is enough
  if (varB < 1) return false; // detail vanished
  final corr = (sab / n - (sa / n) * (sb / n)) / math.sqrt(varA * varB);
  return corr > 0.75;
}

/// Loads the original, swaps the given pictures (keyed by page and object
/// index) for the JPEGs, regenerates those pages and saves a copy.
Uint8List? _rewrite(pdfium.PDFium p, ffi.Pointer<ffi.Uint8> src, int len,
    Map<(int, int), Uint8List> jpegs) {
  final d = _load(p, src, len);
  if (d == ffi.nullptr) return null;
  try {
    final byPage = <int, List<(int, Uint8List)>>{};
    for (final e in jpegs.entries) {
      byPage.putIfAbsent(e.key.$1, () => []).add((e.key.$2, e.value));
    }
    final ok = using((Arena a) {
      final pages = a<pdfium.FPDF_PAGE>();
      for (final e in byPage.entries) {
        final page = p.FPDF_LoadPage(d, e.key);
        if (page == ffi.nullptr) return false;
        try {
          pages.value = page;
          for (final (index, jpg) in e.value) {
            final o = p.FPDFPage_GetObject(page, index);
            if (o == ffi.nullptr || !_loadJpeg(p, pages, o, jpg, a)) return false;
          }
          if (p.FPDFPage_GenerateContent(page) == 0) return false;
        } finally {
          p.FPDF_ClosePage(page);
        }
      }
      return true;
    });
    if (!ok) return null;
    return _save(p, d);
  } finally {
    p.FPDF_CloseDocument(d);
  }
}

typedef _GetBlockNative = ffi.Int Function(
    ffi.Pointer<ffi.Void>, ffi.UnsignedLong, ffi.Pointer<ffi.UnsignedChar>, ffi.UnsignedLong);

bool _loadJpeg(pdfium.PDFium p, ffi.Pointer<pdfium.FPDF_PAGE> pages,
    pdfium.FPDF_PAGEOBJECT o, Uint8List jpg, Arena a) {
  int getBlock(ffi.Pointer<ffi.Void> _, int pos, ffi.Pointer<ffi.UnsignedChar> buf, int size) {
    if (pos < 0 || size < 0 || pos + size > jpg.length) return 0;
    buf.cast<ffi.Uint8>().asTypedList(size).setRange(0, size, jpg, pos);
    return 1;
  }

  final cb = ffi.NativeCallable<_GetBlockNative>.isolateLocal(getBlock, exceptionalReturn: 0);
  try {
    final fa = a<pdfium.FPDF_FILEACCESS>();
    fa.ref.m_FileLen = jpg.length;
    fa.ref.m_GetBlock = cb.nativeFunction;
    fa.ref.m_Param = ffi.nullptr;
    // Inline: the JPEG is read now, while the callback is alive.
    return p.FPDFImageObj_LoadJpegFileInline(pages, 1, o, fa) != 0;
  } finally {
    cb.close();
  }
}

typedef _WriteBlockNative = ffi.Int Function(
    ffi.Pointer<pdfium.FPDF_FILEWRITE_>, ffi.Pointer<ffi.Void>, ffi.UnsignedLong);

Uint8List? _save(pdfium.PDFium p, pdfium.FPDF_DOCUMENT d) {
  final out = BytesBuilder(copy: false);
  int write(ffi.Pointer<pdfium.FPDF_FILEWRITE_> _, ffi.Pointer<ffi.Void> data, int size) {
    out.add(Uint8List.fromList(data.cast<ffi.Uint8>().asTypedList(size)));
    return 1;
  }

  final cb = ffi.NativeCallable<_WriteBlockNative>.isolateLocal(write, exceptionalReturn: 0);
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
/// pixel measured on up to 3 of the largest pictures, applied to all. A
/// picture only counts as replaced when its JPEG is 10 % smaller than what
/// the PDF stores now (the same rule the exact build uses).
int _estimate(_CompressJob job, List<_Pic> pics, List<img.Image?> scaled, int q) {
  final idx = [for (var j = 0; j < pics.length; j++) if (scaled[j] != null) j];
  if (idx.isEmpty) return job.pdf.length;
  final samples = (idx.toList()
        ..sort((a, b) => (scaled[b]!.width * scaled[b]!.height)
            .compareTo(scaled[a]!.width * scaled[a]!.height)))
      .take(3)
      .toList();
  final samplePx =
      samples.fold<int>(0, (s, j) => s + scaled[j]!.width * scaled[j]!.height);
  var sampleBytes = 0;
  for (final j in samples) {
    sampleBytes += _jpeg(scaled[j]!, q).length;
  }
  final perPx = sampleBytes / samplePx;
  var size = job.pdf.length;
  final all = _groups(pics);
  final usable = <String, List<int>>{};
  for (final j in idx) {
    usable.putIfAbsent(pics[j].group, () => []).add(j);
  }
  for (final e in usable.entries) {
    // Every use must be replaced, or the original stays in the file.
    if (e.value.length != all[e.key]!.length) continue;
    final est = e.value.fold<int>(
        0, (s, j) => s + (perPx * scaled[j]!.width * scaled[j]!.height).round());
    final raw = pics[e.value.first].rawBytes; // stored once
    if (est < raw * 0.9) size += est - raw;
  }
  return size;
}

/// [first] (pictures at the first cap) reduced further to at most [cap] DPI.
List<img.Image?> _rescale(List<img.Image?> first, List<_Pic> pics, int cap) {
  final cache = <String, img.Image>{};
  return [
    for (var j = 0; j < pics.length; j++)
      if (first[j] == null)
        null
      else
        () {
          final im = first[j]!;
          final (w, h) = pics[j].sizeAt(cap);
          if (w >= im.width) return im;
          return cache.putIfAbsent(
              '${pics[j].group}:$w:$h', () => ImageQuality.resize(im, w, h));
        }(),
  ];
}
