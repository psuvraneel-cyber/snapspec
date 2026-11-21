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
        final out = img.Image(
            width: w,
            height: h,
            numChannels: background == CutoutBackground.transparent ? 4 : 3);
        final bg = switch (background) {
          CutoutBackground.white => (255, 255, 255),
          CutoutBackground.lightGrey => (230, 230, 230),
          CutoutBackground.transparent => (0, 0, 0),
        };
        var kept = 0.0;
        for (var y = 0; y < h; y++) {
          final my = math.min(maskHeight - 1, (y * maskHeight / h).floor());
          for (var x = 0; x < w; x++) {
            final mx = math.min(maskWidth - 1, (x * maskWidth / w).floor());
            final conf = mask[my * maskWidth + mx];
            final a = ((conf - lo) / (hi - lo)).clamp(0.0, 1.0);
            kept += a;
            final p = src.getPixel(x, y);
            if (background == CutoutBackground.transparent) {
              out.setPixelRgba(x, y, p.r, p.g, p.b, (a * 255).round());
            } else {
              out.setPixelRgb(
                x,
                y,
                (p.r * a + bg.$1 * (1 - a)).round(),
                (p.g * a + bg.$2 * (1 - a)).round(),
                (p.b * a + bg.$3 * (1 - a)).round(),
              );
            }
          }
        }
        final share = kept / (w * h);
        if (share < 0.01) {
          throw const CutoutException(
              'No clear subject was found. Try a photo with one person or object in front.');
        }
        final transparent = background == CutoutBackground.transparent;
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
