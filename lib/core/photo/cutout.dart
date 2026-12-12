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
    ({int r, int g, int b})? customBgColor,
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
        final transparent =
            background == CutoutBackground.transparent && customBgColor == null;
        final out =
            img.Image(width: w, height: h, numChannels: transparent ? 4 : 3);
        final bg = customBgColor != null
            ? (customBgColor.r, customBgColor.g, customBgColor.b)
            : switch (background) {
                CutoutBackground.white => (255, 255, 255),
                CutoutBackground.lightGrey => (230, 230, 230),
                CutoutBackground.transparent => (0, 0, 0),
              };
        final srcBuf = src.toUint8List();
        final srcStride = src.rowStride;
        final outBuf = out.toUint8List();
        final outStride = out.rowStride;

        // Precompute bilinear X weights into the subject mask so curved hair
        // and shoulder edges stay smooth instead of jagged mask blocks.
        final mx0 = Int32List(w);
        final mx1 = Int32List(w);
        final mfx = Float64List(w);
        for (var x = 0; x < w; x++) {
          final gx =
              ((x + 0.5) * maskWidth / w - 0.5).clamp(0.0, maskWidth - 1.0);
          final i0 = gx.floor();
          mx0[x] = i0;
          mx1[x] = math.min(maskWidth - 1, i0 + 1);
          mfx[x] = gx - i0;
        }

        // Estimate average backdrop colour from high-confidence background
        // pixels to cleanly strip colour fringes on semi-transparent edges.
        var bgSumR = 0, bgSumG = 0, bgSumB = 0, bgSamples = 0;
        final stepX = math.max(1, w ~/ 40);
        final stepY = math.max(1, h ~/ 40);
        for (var y = 0; y < h; y += stepY) {
          final my =
              (((y + 0.5) * maskHeight / h - 0.5).clamp(0.0, maskHeight - 1.0))
                  .round();
          for (var x = 0; x < w; x += stepX) {
            final mx =
                (((x + 0.5) * maskWidth / w - 0.5).clamp(0.0, maskWidth - 1.0))
                    .round();
            if (mask[my * maskWidth + mx] < lo) {
              final si = y * srcStride + x * 3;
              bgSumR += srcBuf[si];
              bgSumG += srcBuf[si + 1];
              bgSumB += srcBuf[si + 2];
              bgSamples++;
            }
          }
        }
        final hasBgEst = bgSamples > 0;
        final oldBgR = hasBgEst ? bgSumR / bgSamples : 0.0;
        final oldBgG = hasBgEst ? bgSumG / bgSamples : 0.0;
        final oldBgB = hasBgEst ? bgSumB / bgSamples : 0.0;

        (int, int, int) decontaminate(int sr, int sg, int sb, double a) {
          if (!hasBgEst || a <= 0.08 || a >= 0.90) return (sr, sg, sb);
          final inv = 1.0 - a;
          final effA = math.max(a, 0.25);
          final unmixR = ((sr - oldBgR * inv) / effA).clamp(0.0, 255.0);
          final unmixG = ((sg - oldBgG * inv) / effA).clamp(0.0, 255.0);
          final unmixB = ((sb - oldBgB * inv) / effA).clamp(0.0, 255.0);
          final blend = (1.0 - a).clamp(0.0, 1.0);
          return (
            (sr * a + unmixR * blend).round().clamp(0, 255),
            (sg * a + unmixG * blend).round().clamp(0, 255),
            (sb * a + unmixB * blend).round().clamp(0, 255),
          );
        }

        const scaleA = 1.0 / (hi - lo);
        var kept = 0.0;
        if (transparent) {
          for (var y = 0; y < h; y++) {
            final gy =
                ((y + 0.5) * maskHeight / h - 0.5).clamp(0.0, maskHeight - 1.0);
            final y0 = gy.floor();
            final y1 = math.min(maskHeight - 1, y0 + 1);
            final fy = gy - y0;
            final off0 = y0 * maskWidth, off1 = y1 * maskWidth;
            var si = y * srcStride;
            var oi = y * outStride;
            for (var x = 0; x < w; x++, si += 3, oi += 4) {
              final x0 = mx0[x], x1 = mx1[x], fx = mfx[x];
              final top = mask[off0 + x0] * (1 - fx) + mask[off0 + x1] * fx;
              final bot = mask[off1 + x0] * (1 - fx) + mask[off1 + x1] * fx;
              final conf = top * (1 - fy) + bot * fy;
              final a = ((conf - lo) * scaleA).clamp(0.0, 1.0);
              kept += a;
              final (r, g, b) =
                  decontaminate(srcBuf[si], srcBuf[si + 1], srcBuf[si + 2], a);
              outBuf[oi] = r;
              outBuf[oi + 1] = g;
              outBuf[oi + 2] = b;
              outBuf[oi + 3] = (a * 255).round();
            }
          }
        } else {
          final bgR = bg.$1, bgG = bg.$2, bgB = bg.$3;
          for (var y = 0; y < h; y++) {
            final gy =
                ((y + 0.5) * maskHeight / h - 0.5).clamp(0.0, maskHeight - 1.0);
            final y0 = gy.floor();
            final y1 = math.min(maskHeight - 1, y0 + 1);
            final fy = gy - y0;
            final off0 = y0 * maskWidth, off1 = y1 * maskWidth;
            var si = y * srcStride;
            var oi = y * outStride;
            for (var x = 0; x < w; x++, si += 3, oi += 3) {
              final x0 = mx0[x], x1 = mx1[x], fx = mfx[x];
              final top = mask[off0 + x0] * (1 - fx) + mask[off0 + x1] * fx;
              final bot = mask[off1 + x0] * (1 - fx) + mask[off1 + x1] * fx;
              final conf = top * (1 - fy) + bot * fy;
              final a = ((conf - lo) * scaleA).clamp(0.0, 1.0);
              kept += a;
              final inv = 1.0 - a;
              final (r, g, b) =
                  decontaminate(srcBuf[si], srcBuf[si + 1], srcBuf[si + 2], a);
              outBuf[oi] = (r * a + bgR * inv).round();
              outBuf[oi + 1] = (g * a + bgG * inv).round();
              outBuf[oi + 2] = (b * a + bgB * inv).round();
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
