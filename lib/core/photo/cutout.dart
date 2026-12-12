import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../utils/image_quality.dart';

/// What goes behind the cut-out subject.
enum CutoutBackground { transparent, white, lightGrey }

class CutoutException implements Exception {
  final String message;
  const CutoutException(this.message);
  @override
  String toString() => message;
}

class CutoutResult {
  final Uint8List bytes;
  final String mime;
  final int width, height;

  /// Share of the photo kept as subject (0..1).
  final double subjectShare;
  const CutoutResult(
      this.bytes, this.mime, this.width, this.height, this.subjectShare);
}

/// Removes the background using a per-pixel foreground confidence mask
/// (from ML Kit subject segmentation). Pure image work, so it is tested
/// without the model.
class Cutout {
  Cutout._();

  /// Confidence below this is background, above [hi] is subject; values in
  /// between fade smoothly so edges (hair) stay soft.
  static const double lo = 0.35, hi = 0.65;

  static Future<CutoutResult> apply({
    required Uint8List imageBytes,
    required List<double> mask,
    required int maskWidth,
    required int maskHeight,
    CutoutBackground background = CutoutBackground.transparent,
  }) =>
      Isolate.run(() {
        img.Image? d;
        try {
          d = img.decodeImage(imageBytes);
        } catch (_) {
          d = null;
        }
        if (d == null) {
          throw const CutoutException('This photo could not be read.');
        }
        if (mask.length != maskWidth * maskHeight || maskWidth <= 0) {
          throw const CutoutException('The subject could not be found.');
        }
        // White behind any transparency already in the photo.
        final src = ImageQuality.rgb8(d);
        final w = src.width, h = src.height;
        final transparent = background == CutoutBackground.transparent;
        final out =
            img.Image(width: w, height: h, numChannels: transparent ? 4 : 3);
        final bg = switch (background) {
          CutoutBackground.white => (255, 255, 255),
          CutoutBackground.lightGrey => (230, 230, 230),
          CutoutBackground.transparent => (0, 0, 0),
        };
        final srcBuf = src.toUint8List();
        final srcStride = src.rowStride;
        final outBuf = out.toUint8List();
        final outStride = out.rowStride;
        final mx = Int32List(w);
        for (var x = 0; x < w; x++) {
          mx[x] = math.min(maskWidth - 1, (x * maskWidth / w).floor());
        }
        const scaleA = 1.0 / (hi - lo);
        var kept = 0.0;
        if (transparent) {
          for (var y = 0; y < h; y++) {
            final myOff =
                math.min(maskHeight - 1, (y * maskHeight / h).floor()) *
                    maskWidth;
            var si = y * srcStride;
            var oi = y * outStride;
            for (var x = 0; x < w; x++, si += 3, oi += 4) {
              final conf = mask[myOff + mx[x]];
              final a = ((conf - lo) * scaleA).clamp(0.0, 1.0);
              kept += a;
              outBuf[oi] = srcBuf[si];
              outBuf[oi + 1] = srcBuf[si + 1];
              outBuf[oi + 2] = srcBuf[si + 2];
              outBuf[oi + 3] = (a * 255).round();
            }
          }
        } else {
          final bgR = bg.$1, bgG = bg.$2, bgB = bg.$3;
          for (var y = 0; y < h; y++) {
            final myOff =
                math.min(maskHeight - 1, (y * maskHeight / h).floor()) *
                    maskWidth;
            var si = y * srcStride;
            var oi = y * outStride;
            for (var x = 0; x < w; x++, si += 3, oi += 3) {
              final conf = mask[myOff + mx[x]];
              final a = ((conf - lo) * scaleA).clamp(0.0, 1.0);
              kept += a;
              final inv = 1.0 - a;
              outBuf[oi] = (srcBuf[si] * a + bgR * inv).round();
              outBuf[oi + 1] = (srcBuf[si + 1] * a + bgG * inv).round();
              outBuf[oi + 2] = (srcBuf[si + 2] * a + bgB * inv).round();
            }
          }
        }
        final share = kept / (w * h);
        if (share < 0.01) {
          throw const CutoutException(
              'No clear subject was found. Try a photo with one person or object in front.');
        }
        return CutoutResult(
          Uint8List.fromList(transparent
              ? img.encodePng(out)
              : img.encodeJpg(out, quality: 92)),
          transparent ? 'image/png' : 'image/jpeg',
          w,
          h,
          share,
        );
      });
}
