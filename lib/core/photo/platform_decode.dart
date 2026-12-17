import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'image_converter.dart';

/// Makes any photo readable by the Dart image engines. Formats
/// package:image can't open (HEIC/HEIF from iPhones) are decoded by the
/// phone's own decoder and handed back as PNG. Non-JPEG/PNG formats (BMP,
/// WebP, GIF) are normalized to PNG so downstream validators accept them.
class PlatformDecode {
  PlatformDecode._();

  static bool _isJpegOrPng(Uint8List b) =>
      (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) ||
      (b.length >= 8 &&
          b[0] == 0x89 &&
          b[1] == 0x50 &&
          b[2] == 0x4E &&
          b[3] == 0x47 &&
          b[4] == 0x0D &&
          b[5] == 0x0A &&
          b[6] == 0x1A &&
          b[7] == 0x0A);

  static Future<Uint8List?> toReadable(Uint8List bytes) async {
    final normalized = await Isolate.run(() {
      final decoded = ImageConverter.tryDecode(bytes);
      if (decoded == null) return null;
      return _isJpegOrPng(bytes)
          ? bytes
          : Uint8List.fromList(img.encodePng(decoded));
    });
    if (normalized != null) return normalized;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
