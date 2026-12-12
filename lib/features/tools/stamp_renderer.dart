import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// A rendered stamp (transparent PNG) plus its shape.
class StampImage {
  final Uint8List png;
  final int width, height;
  const StampImage(this.png, this.width, this.height);
  double get aspect => width / height;
}

/// Draws signature, text, date and tick stamps as transparent PNGs.
class StampRenderer {
  StampRenderer._();

  static const ink = Color(0xFF0B1F6B); // dark blue, like a pen

  static Future<StampImage> _toPng(
      int w, int h, void Function(Canvas c) paint) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    paint(canvas);
    final picture = rec.endRecording();
    final image = await picture.toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return StampImage(data!.buffer.asUint8List(), w, h);
  }

  /// Text stamp (name, initials, date…). Height is fixed; width fits text.
  static Future<StampImage> text(String value, {Color color = ink}) async {
    final tp = TextPainter(
      text: TextSpan(
        text: value,
        style:
            TextStyle(fontSize: 72, color: color, fontWeight: FontWeight.w500),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    try {
      final w = math.max(8, tp.width.ceil() + 16);
      final h = math.max(8, tp.height.ceil() + 8);
      return await _toPng(w, h, (c) => tp.paint(c, const Offset(8, 4)));
    } finally {
      tp.dispose();
    }
  }

  /// Tick mark drawn as a path (no font needed).
  static Future<StampImage> check({Color color = ink}) => _toPng(96, 96, (c) {
        final p = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        c.drawPath(
            Path()
              ..moveTo(14, 52)
              ..lineTo(38, 78)
              ..lineTo(84, 18),
            p);
      });

  /// Signature from pad strokes (in pad coordinates). Cropped to the ink.
  static Future<StampImage?> signature(List<List<Offset>> strokes,
      {Color color = ink, double strokeWidth = 4}) async {
    final pts = [for (final s in strokes) ...s];
    if (pts.length < 2) return null;
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    const pad = 8.0, scale = 2.0; // render at 2x for sharp edges
    final w = ((maxX - minX + pad * 2) * scale).ceil();
    final h = ((maxY - minY + pad * 2) * scale).ceil();
    if (w < 8 || h < 8) return null;
    return _toPng(w, h, (c) {
      c.scale(scale);
      c.translate(pad - minX, pad - minY);
      final p = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final s in strokes) {
        if (s.length == 1) {
          c.drawCircle(s.first, strokeWidth / 2, p..style = PaintingStyle.fill);
          p.style = PaintingStyle.stroke;
          continue;
        }
        final path = Path()..moveTo(s.first.dx, s.first.dy);
        for (final q in s.skip(1)) {
          path.lineTo(q.dx, q.dy);
        }
        c.drawPath(path, p);
      }
    });
  }

  /// Solid black box for redaction.
  static Future<StampImage> blackBox() => _toPng(
      8,
      8,
      (c) => c.drawRect(
          const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = Colors.black));

  /// Whole-page watermark: [text] diagonally across a page of [pageAspect]
  /// (width / height), grey or tinted at [opacity], or repeated across the page when [tiled].
  static Future<StampImage> watermark(
    String text, {
    required double pageAspect,
    double opacity = 0.18,
    Color color = Colors.black,
    bool tiled = false,
  }) async {
    const w = 1200;
    final h = (w / pageAspect).round().clamp(200, 4000);
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: tiled ? 76 : 140,
          fontWeight: FontWeight.w800,
          color: color.withValues(alpha: opacity.clamp(0.05, 0.6)),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    try {
      return await _toPng(w, h, (c) {
        final angle = -math.atan2(h, w);
        if (tiled) {
          final stepX = math.max(240.0, tp.width + 120);
          final stepY = math.max(180.0, tp.height + 110);
          for (double y = -h * 0.3; y < h * 1.3; y += stepY) {
            for (double x = -w * 0.3; x < w * 1.3; x += stepX) {
              c.save();
              c.translate(x, y);
              c.rotate(angle);
              tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
              c.restore();
            }
          }
          return;
        }
        // Shrink long text to fit the page diagonal.
        final diag = math.sqrt(w * w + h * h) * 0.8;
        final k = math.min(1.0, diag / tp.width);
        c.translate(w / 2, h / 2);
        c.rotate(angle);
        c.scale(k);
        tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
      });
    } finally {
      tp.dispose();
    }
  }

  /// "3 of 10" style page number.
  static Future<StampImage> pageNumber(int page, int total,
          {bool ofTotal = true}) =>
      text(ofTotal ? 'Page $page of $total' : '$page',
          color: const Color(0xFF333333));

  /// Today's date the way people in [locale] write it (MM/DD/YYYY in the
  /// US, DD/MM/YYYY elsewhere).
  static String today(Locale locale, [DateTime? now]) {
    final d = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return locale.countryCode == 'US'
        ? '${two(d.month)}/${two(d.day)}/${d.year}'
        : '${two(d.day)}/${two(d.month)}/${d.year}';
  }
}
