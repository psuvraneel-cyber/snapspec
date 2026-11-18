import 'dart:isolate';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../security/file_validator.dart';
import 'dpi_header_patcher.dart';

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

      final decoded = img.decodeImage(req.sourceBytes);
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
        throw const ShrinkException(
          ShrinkErrorCode.decodeCorrupt,
          'Unable to decode image file. Please select a valid JPG or PNG.',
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

      // 1. Reserve the bottom 18% for the Name & DOP slate (if any) so the
      //    slate sits BELOW the photo instead of painting over the chin.
      final int slateH =
          req.hasSlate ? ShrinkEngine.slateHeightFor(req.targetHeight) : 0;
      final int photoH = req.targetHeight - slateH;

      // 2. Aspect-preserving fit into the photo box (no stretching).
      final img.Image photo = _fitInto(
        sourceImage,
        req.targetWidth,
        photoH,
        req.fitMode,
      );

      // 3. Optional Signature / Thumbprint Shadow Remover (Luminance threshold)
      if (req.cleanWhitePaper) {
        for (final pixel in photo) {
          final lum = img.getLuminance(pixel);
          if (lum > 165) {
            pixel
              ..r = 255
              ..g = 255
              ..b = 255;
          } else {
            pixel
              ..r = (pixel.r * 0.7).clamp(0, 255).toInt()
              ..g = (pixel.g * 0.7).clamp(0, 255).toInt()
              ..b = (pixel.b * 0.7).clamp(0, 255).toInt();
          }
        }
      }

      final img.Image canvas = img.Image(
        width: req.targetWidth,
        height: req.targetHeight,
        numChannels: 3,
      );
      img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(canvas, photo, dstX: 0, dstY: 0);

      // 4. Name & Date slate in the reserved bottom strip
      if (slateH > 0) {
        _drawSlate(canvas, req, photoH, slateH);
      }

      // 5. 7-Step Binary Search on JPEG Quality (1..98)
      // Safety margin: subtract 32 bytes from ceiling to guarantee that JFIF APP0
      // injection (+18 B) and marker padding never push the file over maxKb * 1024.
      final int maxBytes = req.maxKb * 1024;
      final int minBytes = req.minKb * 1024;
      final int maxSearchBytes = maxBytes > 32 ? (maxBytes - 32) : maxBytes;
      int low = 1;
      int high = 98;
      int bestQuality = 1;
      Uint8List? bestCandidate;

      while (low <= high) {
        final int mid = (low + high) >> 1;
        final Uint8List candidate = Uint8List.fromList(
          img.encodeJpg(canvas, quality: mid),
        );

        if (candidate.lengthInBytes <= maxSearchBytes) {
          bestCandidate = candidate;
          bestQuality = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }

      bool usedFallback = false;
      if (bestCandidate == null) {
        bestCandidate = Uint8List.fromList(img.encodeJpg(canvas, quality: 1));
        usedFallback = bestCandidate.lengthInBytes > maxBytes;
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
        width: req.targetWidth,
        height: req.targetHeight,
        dpi: req.targetDpi,
        durationMs: 0,
        usedFallback: usedFallback,
      );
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
    );
  }

  /// Height of the Name & DOP slate strip for a given target height.
  static int slateHeightFor(int targetHeight) =>
      targetHeight - (targetHeight * 0.82).round();

  static img.Image _fitInto(img.Image src, int w, int h, FitMode mode) {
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
      return img.copyResize(
        cropped,
        width: w,
        height: h,
        interpolation: img.Interpolation.cubic,
      );
    }

    // contain: scale down to fit, center on white
    final double scale =
        (w / src.width) < (h / src.height) ? w / src.width : h / src.height;
    final int fitW = (src.width * scale).round().clamp(1, w);
    final int fitH = (src.height * scale).round().clamp(1, h);
    final resized = img.copyResize(
      src,
      width: fitW,
      height: fitH,
      interpolation: img.Interpolation.cubic,
    );
    final out = img.Image(width: w, height: h, numChannels: 3);
    img.fill(out, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(out, resized,
        dstX: (w - fitW) ~/ 2, dstY: (h - fitH) ~/ 2);
    return out;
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
            : _fitInto(slate, canvas.width, slateH, FitMode.contain);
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
