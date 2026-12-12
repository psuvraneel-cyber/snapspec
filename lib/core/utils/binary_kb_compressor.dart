import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../security/file_validator.dart';
import 'dpi_header_patcher.dart';
import 'image_quality.dart';

enum ShrinkErrorCode {
  decodeCorrupt,
  minKbUnreachable,
  maxKbExceededFallback,
  pdfEncrypted,
  storageWriteFailed,
}

class ShrinkException implements Exception {
  final ShrinkErrorCode code;
  final String message;
  const ShrinkException(this.code, this.message);
}

/// How the source image is fitted into the target pixel box.
enum FitMode {
  /// Fill the box and center-crop the overflow (photos: never distorts faces).
  cover,

  /// Fit the whole image inside the box and pad with white (signatures,
  /// thumb impressions, declarations: never cuts off ink).
  contain,

  /// "Resize to KB": keep the whole picture and its shape. The box is only a
  /// maximum; the photo is never cropped, padded or enlarged, and its pixel
  /// size is lowered only when the KB limit can't be met at good quality.
  keepShape,
}

class ShrinkRequest {
  final Uint8List sourceBytes;
  final int targetWidth;
  final int targetHeight;
  final int minKb;
  final int maxKb;
  final int targetDpi;
  final bool cleanWhitePaper;
  final String? slateName;
  final String? slateDate;

  /// Optional pre-rendered slate (PNG) sized [targetWidth] x
  /// [ShrinkEngine.slateHeightFor] px. Rendered on the UI side with full
  /// Unicode font support so Hindi / Bengali names print correctly.
  final Uint8List? slateImageBytes;
  final FitMode fitMode;

  const ShrinkRequest({
    required this.sourceBytes,
    required this.targetWidth,
    required this.targetHeight,
    required this.minKb,
    required this.maxKb,
    this.targetDpi = 200,
    this.cleanWhitePaper = false,
    this.slateName,
    this.slateDate,
    this.slateImageBytes,
    this.fitMode = FitMode.cover,
  });

  bool get hasSlate =>
      slateImageBytes != null ||
      (slateName != null && slateName!.trim().isNotEmpty);
}

class ShrinkResult {
  final Uint8List outputBytes;
  final int appliedQuality;
  final int paddedBytesCount;
  final int width;
  final int height;
  final int dpi;
  final int durationMs;
  final bool usedFallback;

  /// Pages in the output (PDF slots only).
  final int? pageCount;

  /// Plain-English warnings about visible quality (heavy compression, image
  /// filling only part of the box, pages left out). Shown on the Result
  /// screen as checks that need attention.
  final List<String> qualityWarnings;

  const ShrinkResult({
    required this.outputBytes,
    required this.appliedQuality,
    required this.paddedBytesCount,
    required this.width,
    required this.height,
    required this.dpi,
    required this.durationMs,
    this.usedFallback = false,
    this.pageCount,
    this.qualityWarnings = const [],
  });

  double get sizeKb => outputBytes.lengthInBytes / 1024.0;
}

class ShrinkEngine {
  /// Executes the complete validate -> resize -> slate/contrast -> binary-search KB -> JFIF DPI -> byte-pad pipeline inside a background Isolate.
  static Future<ShrinkResult> shrinkImage(ShrinkRequest req) async {
    FileInputValidator.validateMagicBytes(req.sourceBytes);
    final sw = Stopwatch()..start();

    final ShrinkResult result = await Isolate.run(() {
      if (req.targetWidth <= 0 || req.targetHeight <= 0) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'Target dimensions must be greater than zero.',
        );
      }

      img.Image? decoded;
      try {
        decoded = img.decodeImage(req.sourceBytes);
      } catch (_) {
        decoded = null; // truncated or corrupt data behind a valid header
      }
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'Unable to decode image file. Please select a valid JPG or PNG.',
        );
      }

      return shrinkDecodedSync(decoded, req);
    });

    sw.stop();
    return ShrinkResult(
      outputBytes: result.outputBytes,
      appliedQuality: result.appliedQuality,
      paddedBytesCount: result.paddedBytesCount,
      width: result.width,
      height: result.height,
      dpi: result.dpi,
      durationMs: sw.elapsedMilliseconds,
      usedFallback: result.usedFallback,
      qualityWarnings: result.qualityWarnings,
    );
  }

  /// Synchronous pipeline operating on an already-decoded [decoded] image so
  /// callers inside a worker isolate can avoid an intermediate PNG round-trip.
  static ShrinkResult shrinkDecodedSync(img.Image decoded, ShrinkRequest req) {
    if (req.targetWidth <= 0 || req.targetHeight <= 0) {
      throw const ShrinkException(
        ShrinkErrorCode.decodeCorrupt,
        'Target dimensions must be greater than zero.',
      );
    }

    // 0. Transparent PNG / RGBA Alpha Compositing
    // Transparent signatures must be composited onto a pure white (#FFFFFF) background
    // before resizing and JPEG encoding to prevent rendering as a solid black box.
    img.Image sourceImage = decoded;
    if (decoded.hasAlpha) {
      final whiteBg = img.Image(
        width: decoded.width,
        height: decoded.height,
        numChannels: 3,
      );
      img.fill(whiteBg, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(whiteBg, decoded);
      sourceImage = whiteBg;
    }

    final warnings = <String>[];

    // 1. Reserve the bottom 18% for the Name & DOP slate (if any) so the
    //    slate sits BELOW the photo instead of painting over the chin.
    final bool keepShape = req.fitMode == FitMode.keepShape;
    final int slateH = req.hasSlate && !keepShape
        ? ShrinkEngine.slateHeightFor(req.targetHeight)
        : 0;
    final int photoH = req.targetHeight - slateH;

    // 2. Paper clean-up (signatures, thumb impressions, declarations):
    //    flatten shadows and whiten the paper at a working resolution, then
    //    crop to the ink so a whole-page photo doesn't end up as a tiny
    //    signature in the middle of a white box.
    if (req.cleanWhitePaper) {
      final longTarget = req.targetWidth > photoH ? req.targetWidth : photoH;
      final workSide = (longTarget * 3).clamp(1200, 2000);
      var work = ImageQuality.limitLongSide(sourceImage, workSide);
      work = ImageQuality.cleanDocument(work);
      if (req.fitMode == FitMode.contain) {
        final b = ImageQuality.inkBounds(work);
        if (b != null) {
          work = img.copyCrop(work, x: b.x, y: b.y, width: b.w, height: b.h);
        }
      }
      sourceImage = work;
    }

    // 3. Aspect-preserving fit into the photo box (no stretching).
    img.Image canvas;
    if (keepShape) {
      canvas = _scaleDownInto(sourceImage, req.targetWidth, req.targetHeight);
    } else {
      final fitted = _fitInto(
        sourceImage,
        req.targetWidth,
        photoH,
        req.fitMode,
      );
      if (fitted.fill < 0.45) {
        warnings.add(
            'Your image fills only ${(fitted.fill * 100).round()}% of the box. '
            'Crop it closer to the subject before uploading it here.');
      }
      canvas = img.Image(
        width: req.targetWidth,
        height: req.targetHeight,
        numChannels: 3,
      );
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(canvas, fitted.image, dstX: 0, dstY: 0);

      // 4. Name & Date slate in the reserved bottom strip
      if (slateH > 0) {
        _drawSlate(canvas, req, photoH, slateH);
      }
    }

    // 5. 7-Step Binary Search on JPEG Quality (1..98)
    // Safety margin: subtract 32 bytes from ceiling to guarantee that JFIF APP0
    // injection (+18 B) and marker padding never push the file over maxKb * 1024.
    final int maxBytes = req.maxKb * 1024;
    final int minBytes = req.minKb * 1024;
    final int maxSearchBytes = maxBytes > 32 ? (maxBytes - 32) : maxBytes;
    ({int q, Uint8List? bytes}) search(img.Image image, img.JpegChroma chroma) {
      int low = 1;
      int high = 98;
      int q = 1;
      Uint8List? best;
      while (low <= high) {
        final int mid = (low + high) >> 1;
        final Uint8List candidate = Uint8List.fromList(
          img.encodeJpg(image, quality: mid, chroma: chroma),
        );
        if (candidate.lengthInBytes <= maxSearchBytes) {
          best = candidate;
          q = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }
      return (q: q, bytes: best);
    }

    // Full-colour detail first; when the size limit is tight, 4:2:0 colour
    // sampling frees bytes for a much higher quality setting.
    ({int q, Uint8List? bytes}) bestFor(img.Image image) {
      var found = search(image, img.JpegChroma.yuv444);
      if (found.bytes == null || found.q < 75) {
        final sub = search(image, img.JpegChroma.yuv420);
        if (sub.bytes != null &&
            (found.bytes == null || sub.q >= found.q + 5)) {
          found = sub;
        }
      }
      return found;
    }

    if (keepShape) {
      // One probe encode at good quality: JPEG size grows roughly with the
      // pixel count, so jump straight to about the right size instead of
      // searching every step (keeps big phone photos fast).
      final probe =
          img.encodeJpg(canvas, quality: 60, chroma: img.JpegChroma.yuv420);
      if (probe.length > maxSearchBytes) {
        final k = math.sqrt(maxSearchBytes / probe.length) * 0.95;
        if (k < 1) {
          canvas = ImageQuality.resize(
            canvas,
            math.max(1, (canvas.width * k).round()),
            math.max(1, (canvas.height * k).round()),
          );
        }
      }
    }
    var found = bestFor(canvas);
    if (keepShape) {
      // Prefer fewer pixels over ugly compression: step the size down until
      // the photo fits the KB limit at a quality that still looks clean.
      const goodQuality = 60;
      var current = canvas;
      while ((found.bytes == null || found.q < goodQuality) &&
          (current.width > 320 || current.height > 320)) {
        final next = ImageQuality.resize(
          current,
          (current.width * 0.85).round().clamp(1, current.width),
          (current.height * 0.85).round().clamp(1, current.height),
        );
        final trial = bestFor(next);
        current = next;
        if (trial.bytes != null &&
            (found.bytes == null || trial.q >= found.q)) {
          found = trial;
          canvas = next;
        }
      }
    }
    final int bestQuality = found.q;
    Uint8List? bestCandidate = found.bytes;

    bool usedFallback = false;
    if (bestCandidate == null) {
      bestCandidate = Uint8List.fromList(
          img.encodeJpg(canvas, quality: 1, chroma: img.JpegChroma.yuv420));
      usedFallback = bestCandidate.lengthInBytes > maxBytes;
    }
    if (bestQuality < 40) {
      warnings.add('The size limit forced heavy compression '
          '(JPEG quality $bestQuality), so fine detail may look blocky. '
          'A plainer background or a closer crop compresses better.');
    }

    // 6. Patch JFIF Header with exact 200 or 300 DPI
    Uint8List dpiPatched = DpiAndPaddingPatcher.patchJfifDpiHeader(
      bestCandidate,
      req.targetDpi,
    );

    // 7. Upward Lossless JPEG Comment (0xFFFE) Byte Padding if < minBytes
    int paddedBytes = 0;
    if (dpiPatched.lengthInBytes < minBytes) {
      final int targetFloorBytes = minBytes + ((maxBytes - minBytes) ~/ 4);
      int needed = targetFloorBytes - dpiPatched.lengthInBytes;
      if (needed < 4) needed = 4;
      if (dpiPatched.lengthInBytes + needed <= maxBytes) {
        dpiPatched = DpiAndPaddingPatcher.injectJpegCommentPadding(
          dpiPatched,
          needed,
        );
        paddedBytes = needed;
      } else {
        final int fallbackNeeded = maxBytes - dpiPatched.lengthInBytes;
        if (fallbackNeeded >= 4) {
          dpiPatched = DpiAndPaddingPatcher.injectJpegCommentPadding(
            dpiPatched,
            fallbackNeeded,
          );
          paddedBytes = fallbackNeeded;
        }
      }
    }

    return ShrinkResult(
      outputBytes: dpiPatched,
      appliedQuality: bestQuality,
      paddedBytesCount: paddedBytes,
      width: canvas.width,
      height: canvas.height,
      dpi: req.targetDpi,
      durationMs: 0,
      usedFallback: usedFallback,
      qualityWarnings: warnings,
    );
  }

  /// Height of the Name & DOP slate strip for a given target height.
  static int slateHeightFor(int targetHeight) =>
      targetHeight - (targetHeight * 0.82).round();

  /// Shrinks [src] to fit inside [maxW] x [maxH] keeping its shape; never
  /// enlarges, crops or pads.
  static img.Image _scaleDownInto(img.Image src, int maxW, int maxH) {
    final k = [1.0, maxW / src.width, maxH / src.height]
        .reduce((a, b) => a < b ? a : b);
    if (k >= 1.0) return ImageQuality.rgb8(src);
    return ImageQuality.resize(
      src,
      (src.width * k).round().clamp(1, maxW),
      (src.height * k).round().clamp(1, maxH),
    );
  }

  /// Fits [src] into a [w] x [h] box. Returns the image and the fraction of
  /// the box covered by real content (1.0 for cover mode).
  static ({img.Image image, double fill}) _fitInto(
      img.Image src, int w, int h, FitMode mode) {
    final double srcAspect = src.width / src.height;
    final double dstAspect = w / h;

    if (mode == FitMode.cover) {
      int cropW = src.width;
      int cropH = src.height;
      if (srcAspect > dstAspect) {
        cropW = (src.height * dstAspect).round().clamp(1, src.width);
      } else {
        cropH = (src.width / dstAspect).round().clamp(1, src.height);
      }
      final int x = (src.width - cropW) ~/ 2;
      // Bias portraits slightly upward so heads are not cut off.
      final int y = ((src.height - cropH) * 0.35).round();
      final cropped =
          img.copyCrop(src, x: x, y: y, width: cropW, height: cropH);
      return (image: ImageQuality.resize(cropped, w, h), fill: 1.0);
    }

    // contain: scale to fit, center on white
    final double scale =
        (w / src.width) < (h / src.height) ? w / src.width : h / src.height;
    final int fitW = (src.width * scale).round().clamp(1, w);
    final int fitH = (src.height * scale).round().clamp(1, h);
    final resized = ImageQuality.resize(src, fitW, fitH);
    final out = img.Image(width: w, height: h, numChannels: 3);
    img.fill(out, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(out, resized,
        dstX: (w - fitW) ~/ 2, dstY: (h - fitH) ~/ 2);
    return (image: out, fill: (fitW * fitH) / (w * h));
  }

  static void _drawSlate(
      img.Image canvas, ShrinkRequest req, int slateTop, int slateH) {
    img.fillRect(
      canvas,
      x1: 0,
      y1: slateTop,
      x2: canvas.width,
      y2: canvas.height,
      color: img.ColorRgb8(255, 255, 255),
    );

    // Preferred path: Unicode slate rendered by Flutter's text engine.
    if (req.slateImageBytes != null) {
      final slate = img.decodeImage(req.slateImageBytes!);
      if (slate != null) {
        final fitted = (slate.width == canvas.width && slate.height == slateH)
            ? slate
            : _fitInto(slate, canvas.width, slateH, FitMode.contain).image;
        img.compositeImage(canvas, fitted, dstX: 0, dstY: slateTop);
        return;
      }
    }

    img.drawLine(
      canvas,
      x1: 0,
      y1: slateTop,
      x2: canvas.width,
      y2: slateTop,
      color: img.ColorRgb8(0, 0, 0),
    );

    int measureWidth(img.BitmapFont font, String text) {
      int width = 0;
      for (final codeUnit in text.codeUnits) {
        final ch = font.characters[codeUnit];
        width += ch != null ? ch.xAdvance : (font.base ~/ 2);
      }
      return width;
    }

    // Fallback bitmap font is ASCII-only; non-Latin names need slateImageBytes.
    final String rawName = (req.slateName ?? '').trim();
    String displayName = rawName.toUpperCase();
    int nameWidth = measureWidth(img.arial14, displayName);
    while (nameWidth > (canvas.width - 16) && displayName.length > 4) {
      displayName = displayName.substring(0, displayName.length - 1).trim();
      nameWidth = measureWidth(img.arial14, '$displayName...');
    }
    if (displayName.length < rawName.length) {
      displayName = '$displayName...';
      nameWidth = measureWidth(img.arial14, displayName);
    }
    if (displayName.isNotEmpty) {
      img.drawString(
        canvas,
        displayName,
        font: img.arial14,
        x: ((canvas.width - nameWidth) ~/ 2).clamp(4, canvas.width),
        y: slateTop + 4,
        color: img.ColorRgb8(0, 0, 0),
      );
    }

    if (req.slateDate != null && req.slateDate!.trim().isNotEmpty) {
      final String dateText = 'DOP: ${req.slateDate!.trim()}';
      final int dateWidth = measureWidth(img.arial14, dateText);
      img.drawString(
        canvas,
        dateText,
        font: img.arial14,
        x: ((canvas.width - dateWidth) ~/ 2).clamp(4, canvas.width),
        y: slateTop + 20,
        color: img.ColorRgb8(0, 0, 0),
      );
    }
  }
}
