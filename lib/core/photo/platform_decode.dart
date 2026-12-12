import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'image_converter.dart';

/// Makes any photo readable by the Dart image engines. Formats
/// package:image can't open (HEIC/HEIF from iPhones) are decoded by the
/// phone's own decoder and handed back as PNG. Returns null if neither can
/// read the file.
class PlatformDecode {
  PlatformDecode._();

  static Future<Uint8List?> toReadable(Uint8List bytes) async {
    if (await Isolate.run(() => ImageConverter.tryDecode(bytes) != null)) {
      return bytes;
    }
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
