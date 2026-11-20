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
    final image = await rec.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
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
    final w = math.max(8, tp.width.ceil() + 16);
    final h = math.max(8, tp.height.ceil() + 8);
    return _toPng(w, h, (c) => tp.paint(c, const Offset(8, 4)));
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
