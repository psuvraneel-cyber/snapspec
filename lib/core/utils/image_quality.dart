import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Image-quality building blocks shared by the photo and PDF engines.
///
/// Everything here works on 8-bit RGB images and touches the raw byte buffer
/// directly, so it stays fast inside the processing isolate even for
/// 12-megapixel phone photos.
class ImageQuality {
  ImageQuality._();

  /// Returns [src] as an 8-bit, 3-channel image (no alpha, no palette) with
  /// no EXIF metadata.
  ///
  /// * Transparent pixels are composited onto white. Dropping the alpha
  ///   channel instead would reveal whatever colour hides behind it.
  /// * EXIF (GPS position, camera make, serial numbers) is removed, so it can
  ///   never be re-encoded into an output JPEG or a PDF.
  static img.Image rgb8(img.Image src) {
    img.Image out;
    if (src.format == img.Format.uint8 &&
        src.numChannels == 3 &&
        !src.hasPalette) {
      out = src;
    } else if (src.hasAlpha) {
      out = flattenOnWhite(src);
    } else {
      out = src.convert(format: img.Format.uint8, numChannels: 3);
    }
    stripMetadata(out);
    return out;
  }

  /// [src] composited onto a white 8-bit RGB background.
  static img.Image flattenOnWhite(img.Image src) {
    final rgba = src.convert(format: img.Format.uint8, numChannels: 4);
    final bg = img.Image(width: src.width, height: src.height, numChannels: 3);
    img.fill(bg, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(bg, rgba);
    return bg;
  }

  /// Removes EXIF metadata from [im] in place.
  static void stripMetadata(img.Image im) {
    if (im.hasExif) im.exif = img.ExifData();
  }

  /// High-quality resize to exactly [w] x [h].
  ///
  /// * Shrinking averages every source pixel that lands in a target pixel
  ///   (area/box filter). Cubic or linear filters only sample a few source
  ///   pixels, which turns fine text and paper texture into jagged noise when
  ///   a phone photo is reduced 5-10x.
  /// * A gentle unsharp mask afterwards restores edge crispness lost to
  ///   averaging, scaled to how much the image was reduced.
  /// * Enlarging uses cubic interpolation.
  static img.Image resize(img.Image src, int w, int h, {bool sharpen = true}) {
    final s = rgb8(src);
    if (s.width == w && s.height == h) return s;
    final factor = math.max(s.width / w, s.height / h);
    if (factor <= 1.0) {
      return img.copyResize(s,
          width: w, height: h, interpolation: img.Interpolation.cubic);
    }
    final out = _boxDownscale(s, w, h);
    if (sharpen && factor >= 1.5) {
      unsharp(out, amount: factor >= 3 ? 0.45 : 0.3);
    }
    return out;
  }

  /// Area-average downscale on raw bytes (exact fractional coverage).
  static img.Image _boxDownscale(img.Image s, int w, int h) {
    final sw = s.width, sh = s.height;
    final src = s.toUint8List();
    final srcStride = s.rowStride;
    final out = img.Image(width: w, height: h, numChannels: 3);
    final dst = out.toUint8List();
    final dstStride = out.rowStride;

    final sx = sw / w, sy = sh / h;
    // Horizontal pass into a float buffer (h rows of source height sh).
    final tmp = Float32List(w * 3 * sh);
    for (var y = 0; y < sh; y++) {
      final row = y * srcStride;
      final trow = y * w * 3;
      for (var x = 0; x < w; x++) {
        final x0 = x * sx, x1 = x0 + sx;
        var r = 0.0, g = 0.0, b = 0.0;
        var ix = x0.floor();
        while (ix < x1 && ix < sw) {
          final left = math.max(x0, ix.toDouble());
          final right = math.min(x1, ix + 1.0);
          final wgt = right - left;
          final p = row + ix * 3;
          r += src[p] * wgt;
          g += src[p + 1] * wgt;
          b += src[p + 2] * wgt;
          ix++;
        }
        final t = trow + x * 3;
        tmp[t] = r / sx;
        tmp[t + 1] = g / sx;
        tmp[t + 2] = b / sx;
      }
    }
    // Vertical pass.
    for (var y = 0; y < h; y++) {
      final y0 = y * sy, y1 = y0 + sy;
      final drow = y * dstStride;
      for (var x = 0; x < w; x++) {
        var r = 0.0, g = 0.0, b = 0.0;
        var iy = y0.floor();
        while (iy < y1 && iy < sh) {
          final top = math.max(y0, iy.toDouble());
          final bottom = math.min(y1, iy + 1.0);
          final wgt = bottom - top;
          final t = iy * w * 3 + x * 3;
          r += tmp[t] * wgt;
          g += tmp[t + 1] * wgt;
          b += tmp[t + 2] * wgt;
          iy++;
        }
        final d = drow + x * 3;
        dst[d] = (r / sy).round().clamp(0, 255);
        dst[d + 1] = (g / sy).round().clamp(0, 255);
        dst[d + 2] = (b / sy).round().clamp(0, 255);
      }
    }
    return out;
  }

  /// In-place unsharp mask (3x3 Gaussian), clamped to 0..255.
  static void unsharp(img.Image im, {double amount = 0.3}) {
    final w = im.width, h = im.height;
    if (w < 3 || h < 3) return;
    final px = im.toUint8List();
    final stride = im.rowStride;
    final orig = Uint8List.fromList(px);
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        for (var c = 0; c < 3; c++) {
          final i = y * stride + x * 3 + c;
          final blur = (orig[i - stride - 3] +
                  2 * orig[i - stride] +
                  orig[i - stride + 3] +
                  2 * orig[i - 3] +
                  4 * orig[i] +
                  2 * orig[i + 3] +
                  orig[i + stride - 3] +
                  2 * orig[i + stride] +
                  orig[i + stride + 3]) /
              16.0;
          final v = orig[i] + amount * (orig[i] - blur);
          px[i] = v.round().clamp(0, 255);
        }
      }
    }
  }

  /// Shrinks [src] so its longer side is at most [maxSide] (area average,
  /// no sharpening). Returns [src] unchanged when it is already small enough.
  static img.Image limitLongSide(img.Image src, int maxSide) {
    final s = rgb8(src);
    final long = math.max(s.width, s.height);
    if (long <= maxSide) return s;
    final k = maxSide / long;
    return resize(
      s,
      math.max(1, (s.width * k).round()),
      math.max(1, (s.height * k).round()),
      sharpen: false,
    );
  }

  /// Turns a phone photo of paper (signature, thumb impression, declaration,
  /// scanned page) into clean "scanner" output:
  ///
  /// 1. Estimates the paper brightness across the page (so shadows and
  ///    uneven lighting are measured, not guessed).
  /// 2. Divides every pixel by that local paper level, flattening shadows.
  /// 3. Applies a smooth tone curve: paper goes to pure white, ink gets
  ///    darker, and anti-aliased ink edges keep their in-between tones.
  ///
  /// Unlike a hard threshold this never turns paper grain into speckle and
  /// never chops thin strokes. Ink colour (e.g. blue pen) is preserved.
  static img.Image cleanDocument(img.Image src) {
    final im = img.Image.from(rgb8(src));
    final w = im.width, h = im.height;
    final px = im.toUint8List();
    final stride = im.rowStride;

    // --- 1. Paper level per block: the 90th-percentile luminance. ----------
    final block = math.max(8, (math.max(w, h) / 40).round());
    final bw = (w / block).ceil(), bh = (h / block).ceil();
    final grid = Float64List(bw * bh);
    final hist = Int32List(256);
    for (var by = 0; by < bh; by++) {
      for (var bx = 0; bx < bw; bx++) {
        hist.fillRange(0, 256, 0);
        var n = 0;
        final yEnd = math.min(h, (by + 1) * block);
        final xEnd = math.min(w, (bx + 1) * block);
        for (var y = by * block; y < yEnd; y += 2) {
          for (var x = bx * block; x < xEnd; x += 2) {
            final i = y * stride + x * 3;
            final l = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
            hist[l]++;
            n++;
          }
        }
        final target = (n * 0.9).floor();
        var acc = 0, level = 255;
        for (var v = 0; v < 256; v++) {
          acc += hist[v];
          if (acc > target) {
            level = v;
            break;
          }
        }
        grid[by * bw + bx] = level.toDouble();
      }
    }

    // Blocks fully covered by ink would read dark: take the max of each
    // block's neighbourhood, then smooth, so the estimate follows the paper.
    Float64List pass(Float64List g, bool useMax) {
      final out = Float64List(g.length);
      for (var y = 0; y < bh; y++) {
        for (var x = 0; x < bw; x++) {
          var acc = 0.0;
          var n = 0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final yy = y + dy, xx = x + dx;
              if (yy < 0 || xx < 0 || yy >= bh || xx >= bw) continue;
              final v = g[yy * bw + xx];
              if (useMax) {
                if (v > acc) acc = v;
              } else {
                acc += v;
              }
              n++;
            }
          }
          out[y * bw + x] = useMax ? acc : acc / n;
        }
      }
      return out;
    }

    var bg = pass(grid, true);
    bg = pass(bg, false);
    bg = pass(bg, false);

    // --- 2 + 3. Normalise by local paper level and apply the tone curve. ---
    // Lookup table: normalised value (0..255) -> output.
    const black = 0.10, white = 0.80, gamma = 1.25;
    final lut = Uint8List(256);
    for (var v = 0; v < 256; v++) {
      final t = v / 255.0;
      var o = ((t - black) / (white - black)).clamp(0.0, 1.0);
      o = math.pow(o, gamma).toDouble();
      lut[v] = (o * 255).round();
    }

    for (var y = 0; y < h; y++) {
      // Bilinear position in the block grid (block centres).
      final gy = ((y + 0.5) / block - 0.5).clamp(0.0, bh - 1.0);
      final y0 = gy.floor(), y1 = math.min(bh - 1, y0 + 1);
      final fy = gy - y0;
      for (var x = 0; x < w; x++) {
        final gx = ((x + 0.5) / block - 0.5).clamp(0.0, bw - 1.0);
        final x0 = gx.floor(), x1 = math.min(bw - 1, x0 + 1);
        final fx = gx - x0;
        final top = bg[y0 * bw + x0] * (1 - fx) + bg[y0 * bw + x1] * fx;
        final bot = bg[y1 * bw + x0] * (1 - fx) + bg[y1 * bw + x1] * fx;
        final paper = math.max(40.0, top * (1 - fy) + bot * fy);
        final scale = 255.0 / paper;
        final i = y * stride + x * 3;
        for (var c = 0; c < 3; c++) {
          final v = (px[i + c] * scale).round().clamp(0, 255);
          px[i + c] = lut[v];
        }
      }
    }
    return im;
  }

  /// Bounding box of the ink on a cleaned (white-paper) image, with a margin.
  ///
  /// Returns null when there is no clear ink area, or when the ink already
  /// fills most of the image (nothing to gain from cropping). The outer 2 %
  /// of the image is ignored so a table edge in the photo isn't "ink".
  static ({int x, int y, int w, int h})? inkBounds(img.Image cleaned) {
    final im = rgb8(cleaned);
    final w = im.width, h = im.height;
    if (w < 16 || h < 16) return null;
    final px = im.toUint8List();
    final stride = im.rowStride;
    final rows = Int32List(h), cols = Int32List(w);
    final ex = (w * 0.02).ceil(), ey = (h * 0.02).ceil();
    for (var y = ey; y < h - ey; y++) {
      for (var x = ex; x < w - ex; x++) {
        final i = y * stride + x * 3;
        final l = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
        if (l < 150) {
          rows[y]++;
          cols[x]++;
        }
      }
    }
    // A row/column is "ink" when it has a few dark pixels but is not mostly
    // dark: pen strokes never fill half a column, while table edges, page
    // borders and shadows at the side of the photo do.
    final rowMin = math.max(2, (w * 0.004).round());
    final colMin = math.max(2, (h * 0.004).round());
    final rowMax = ((w - 2 * ex) * 0.5).round();
    final colMax = ((h - 2 * ey) * 0.5).round();
    bool isInk(int v, int min, int max) => v >= min && v <= max;
    int first(Int32List a, int min, int max) {
      for (var i = 0; i < a.length; i++) {
        if (isInk(a[i], min, max)) return i;
      }
      return -1;
    }

    int last(Int32List a, int min, int max) {
      for (var i = a.length - 1; i >= 0; i--) {
        if (isInk(a[i], min, max)) return i;
      }
      return -1;
    }

    // Columns that are mostly dark are edges: drop their pixels from the
    // row counts too, so a dark strip down the side doesn't make every row
    // look like ink.
    for (var x = ex; x < w - ex; x++) {
      if (cols[x] <= colMax) continue;
      for (var y = ey; y < h - ey; y++) {
        final i = y * stride + x * 3;
        final l = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
        if (l < 150) rows[y]--;
      }
    }
    for (var y = ey; y < h - ey; y++) {
      if (rows[y] <= rowMax) continue;
      for (var x = ex; x < w - ex; x++) {
        final i = y * stride + x * 3;
        final l = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
        if (l < 150 && cols[x] <= colMax) cols[x]--;
      }
    }

    final top = first(rows, rowMin, rowMax),
        bottom = last(rows, rowMin, rowMax);
    final left = first(cols, colMin, colMax),
        right = last(cols, colMin, colMax);
    if (top < 0 || left < 0 || bottom <= top || right <= left) return null;

    final bwid = right - left + 1, bhgt = bottom - top + 1;
    if (bwid < w * 0.03 || bhgt < h * 0.03) return null; // just a speck
    if (bwid * bhgt > w * h * 0.85) return null; // already fills the frame

    final mx = math.max(8, (bwid * 0.08).round());
    final my = math.max(8, (bhgt * 0.12).round());
    final x0 = math.max(0, left - mx), y0 = math.max(0, top - my);
    final x1 = math.min(w, right + 1 + mx), y1 = math.min(h, bottom + 1 + my);
    return (x: x0, y: y0, w: x1 - x0, h: y1 - y0);
  }

  /// Mean absolute chroma (0..255): how colourful an image is. Scanned text
  /// pages are typically below 6.
  static double colourfulness(img.Image im) {
    final s = rgb8(im);
    final px = s.toUint8List();
    final stride = s.rowStride;
    var sum = 0.0;
    var n = 0;
    final step = math.max(1, (math.sqrt(s.width * s.height / 40000)).floor());
    for (var y = 0; y < s.height; y += step) {
      for (var x = 0; x < s.width; x += step) {
        final i = y * stride + x * 3;
        final r = px[i], g = px[i + 1], b = px[i + 2];
        final mx = math.max(r, math.max(g, b));
        final mn = math.min(r, math.min(g, b));
        sum += mx - mn;
        n++;
      }
    }
    return n == 0 ? 0 : sum / n;
  }

  /// Converts to grey in place (keeps 3 channels so encoders stay simple).
  static img.Image toGrey(img.Image src) {
    final im = img.Image.from(rgb8(src));
    final px = im.toUint8List();
    final stride = im.rowStride;
    for (var y = 0; y < im.height; y++) {
      for (var x = 0; x < im.width; x++) {
        final i = y * stride + x * 3;
        final l = (px[i] * 299 + px[i + 1] * 587 + px[i + 2] * 114) ~/ 1000;
        px[i] = l;
        px[i + 1] = l;
        px[i + 2] = l;
      }
    }
    return im;
  }
}
