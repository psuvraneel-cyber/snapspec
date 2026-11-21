import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../utils/image_quality.dart';

/// A point in source-image pixels.
class Pt {
  final double x, y;
  const Pt(this.x, this.y);
  double dist(Pt o) => math.sqrt(math.pow(x - o.x, 2) + math.pow(y - o.y, 2));
}

class PerspectiveException implements Exception {
  final String message;
  const PerspectiveException(this.message);
  @override
  String toString() => message;
}

/// Straightens a photographed page: the four corners the user marks become
/// a flat rectangle (projective warp with bilinear sampling).
class Perspective {
  Perspective._();

  /// Largest output side, to keep memory in check.
  static const int maxSide = 3000;

  /// Default corners: a little inside the photo edges.
  static List<Pt> defaultCorners(int w, int h) => [
        Pt(w * 0.08, h * 0.08),
        Pt(w * 0.92, h * 0.08),
        Pt(w * 0.92, h * 0.92),
        Pt(w * 0.08, h * 0.92),
      ];

  /// Checks [c] (top-left, top-right, bottom-right, bottom-left) form a
  /// usable, non-crossing shape. Returns a message, or null when fine.
  static String? validate(List<Pt> c, int w, int h) {
    if (c.length != 4) return 'Mark four corners.';
    for (final p in c) {
      if (p.x < -1 || p.y < -1 || p.x > w + 1 || p.y > h + 1) {
        return 'Keep the corners inside the photo.';
      }
    }
    // Convex and consistently oriented: all cross products share a sign.
    double cross(Pt a, Pt b, Pt cc) =>
        (b.x - a.x) * (cc.y - b.y) - (b.y - a.y) * (cc.x - b.x);
    final s = [
      for (var i = 0; i < 4; i++) cross(c[i], c[(i + 1) % 4], c[(i + 2) % 4])
    ];
    if (!(s.every((v) => v > 0) || s.every((v) => v < 0))) {
      return 'The corners cross over. Drag each one to its own corner of the page.';
    }
    final area = 0.5 *
        ((c[0].x * c[1].y - c[1].x * c[0].y) +
                (c[1].x * c[2].y - c[2].x * c[1].y) +
                (c[2].x * c[3].y - c[3].x * c[2].y) +
                (c[3].x * c[0].y - c[0].x * c[3].y))
            .abs();
    if (area < w * h * 0.02) return 'The marked area is too small.';
    return null;
  }

  /// Output size: average of opposite edge lengths, capped at [maxSide].
  static (int, int) outputSize(List<Pt> c) {
    // Corners are pixel positions, so a span from pixel a to pixel b
    // covers (b - a + 1) pixels.
    var ow = (c[0].dist(c[1]) + c[3].dist(c[2])) / 2 + 1;
    var oh = (c[0].dist(c[3]) + c[1].dist(c[2])) / 2 + 1;
    final k = math.min(1.0, maxSide / math.max(ow, oh));
    ow *= k;
    oh *= k;
    return (math.max(1, ow.round()), math.max(1, oh.round()));
  }

  /// 3x3 homography (row-major, h33 = 1) mapping output (u, v) to source.
  static List<double> homography(List<Pt> src, int outW, int outH) {
    final dst = [
      const Pt(0, 0),
      Pt(outW - 1.0, 0),
      Pt(outW - 1.0, outH - 1.0),
      Pt(0, outH - 1.0),
    ];
    // Solve A h = b for h11..h32 mapping dst -> src.
    final a = List.generate(8, (_) => List<double>.filled(9, 0));
    for (var i = 0; i < 4; i++) {
      final u = dst[i].x, v = dst[i].y, x = src[i].x, y = src[i].y;
      a[2 * i] = [u, v, 1, 0, 0, 0, -u * x, -v * x, x];
      a[2 * i + 1] = [0, 0, 0, u, v, 1, -u * y, -v * y, y];
    }
    for (var col = 0; col < 8; col++) {
      var pivot = col;
      for (var r = col + 1; r < 8; r++) {
        if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
      }
      if (a[pivot][col].abs() < 1e-12) {
        throw const PerspectiveException(
            'These corners can\'t be straightened.');
      }
      final tmp = a[col];
      a[col] = a[pivot];
      a[pivot] = tmp;
      for (var r = 0; r < 8; r++) {
        if (r == col) continue;
        final f = a[r][col] / a[col][col];
        for (var k = col; k < 9; k++) {
          a[r][k] -= f * a[col][k];
        }
      }
    }
    return [for (var i = 0; i < 8; i++) a[i][8] / a[i][i], 1.0];
  }

  /// Straightens [bytes] using [corners]; returns a JPEG.
  static Future<Uint8List> warp(Uint8List bytes, List<Pt> corners,
          {int quality = 92}) =>
      Isolate.run(() {
        img.Image? d;
        try {
          d = img.decodeImage(bytes);
        } catch (_) {
          d = null;
        }
        if (d == null) {
          throw const PerspectiveException('This photo could not be read.');
        }
        final src = ImageQuality.rgb8(d);
        final problem = validate(corners, src.width, src.height);
        if (problem != null) throw PerspectiveException(problem);
        final out = warpImage(src, corners);
        return Uint8List.fromList(img.encodeJpg(out, quality: quality));
      });

  static img.Image warpImage(img.Image srcIn, List<Pt> corners) {
    final src = ImageQuality.rgb8(srcIn);
    final (ow, oh) = outputSize(corners);
    final h = homography(corners, ow, oh);
    final out = img.Image(width: ow, height: oh, numChannels: 3);
    final sp = src.toUint8List(), ss = src.rowStride;
    final dp = out.toUint8List(), ds = out.rowStride;
    final sw = src.width, sh = src.height;
    for (var v = 0; v < oh; v++) {
      for (var u = 0; u < ow; u++) {
        final den = h[6] * u + h[7] * v + 1;
        final x = (h[0] * u + h[1] * v + h[2]) / den;
        final y = (h[3] * u + h[4] * v + h[5]) / den;
        final x0 = x.floor().clamp(0, sw - 1), y0 = y.floor().clamp(0, sh - 1);
        final x1 = math.min(x0 + 1, sw - 1), y1 = math.min(y0 + 1, sh - 1);
        final fx = (x - x0).clamp(0.0, 1.0), fy = (y - y0).clamp(0.0, 1.0);
        final o = v * ds + u * 3;
        for (var c = 0; c < 3; c++) {
          final p00 = sp[y0 * ss + x0 * 3 + c], p10 = sp[y0 * ss + x1 * 3 + c];
          final p01 = sp[y1 * ss + x0 * 3 + c], p11 = sp[y1 * ss + x1 * 3 + c];
          final top = p00 + (p10 - p00) * fx, bot = p01 + (p11 - p01) * fx;
          dp[o + c] = (top + (bot - top) * fy).round().clamp(0, 255);
        }
      }
    }
    return out;
  }
}
