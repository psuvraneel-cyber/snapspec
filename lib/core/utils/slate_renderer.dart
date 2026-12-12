import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Renders the Name & Date-of-Photograph slate with Flutter's text engine so
/// any script the device has fonts for (Devanagari, Bengali, Latin, ...)
/// prints correctly. The bitmap font inside the shrink isolate is ASCII-only.
///
/// Must run on the UI isolate (uses dart:ui); pass the PNG to
/// `ShrinkRequest.slateImageBytes`.
class SlateRenderer {
  static Future<Uint8List> renderPng({
    required String name,
    required String date,
    required int widthPx,
    required int heightPx,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, widthPx.toDouble(), heightPx.toDouble()),
    );

    canvas.drawRect(
      Rect.fromLTWH(0, 0, widthPx.toDouble(), heightPx.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    canvas.drawLine(
      Offset.zero,
      Offset(widthPx.toDouble(), 0),
      Paint()
        ..color = const Color(0xFF000000)
        ..strokeWidth = 1,
    );

    final lines = <String>[
      if (name.trim().isNotEmpty) name.trim().toUpperCase(),
      if (date.trim().isNotEmpty) 'DOP: ${date.trim()}',
    ];
    if (lines.isNotEmpty) {
      final double padding = 4;
      final double lineBox = (heightPx - padding * 2) / lines.length;
      final double maxWidth = widthPx - padding * 2;

      TextPainter layout(String text, double size) => TextPainter(
            text: TextSpan(
              text: text,
              style: TextStyle(
                color: const Color(0xFF000000),
                fontSize: size,
                fontWeight: FontWeight.w600,
                height: 1.0,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();

      // One shared size for every line: the largest that lets ALL lines fit,
      // so a long name never ends up much smaller than the date.
      double fontSize = (lineBox * 0.8).clamp(6, 48);
      while (fontSize > 6) {
        final fits = lines.every((l) {
          final tp = layout(l, fontSize);
          final ok = tp.width <= maxWidth && tp.height <= lineBox;
          tp.dispose();
          return ok;
        });
        if (fits) break;
        fontSize -= 0.5;
      }

      for (int i = 0; i < lines.length; i++) {
        final tp = TextPainter(
          text: TextSpan(
            text: lines[i],
            style: TextStyle(
              color: const Color(0xFF000000),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: maxWidth);
        final dx = (widthPx - tp.width) / 2;
        final dy = padding + lineBox * i + (lineBox - tp.height) / 2;
        tp.paint(canvas, Offset(dx, dy));
        tp.dispose();
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(widthPx, heightPx);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    if (data == null) {
      throw StateError('Slate rendering failed');
    }
    return data.buffer.asUint8List();
  }
}
