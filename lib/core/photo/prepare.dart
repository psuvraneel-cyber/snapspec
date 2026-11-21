import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Decodes [bytes] (applying EXIF rotation) and re-encodes them as a plain
/// JPEG, so on-device ML (faces, text, subjects) and the image code see
/// exactly the same pixels. Returns null when the photo can't be read.
/// Top-level so the isolate closure captures only the bytes.
Future<(Uint8List, int, int)?> prepareJpeg(Uint8List bytes,
        {int maxSide = 4000}) =>
    Isolate.run(() => _prepare(bytes, maxSide));

(Uint8List, int, int)? _prepare(Uint8List bytes, int maxSide) {
  img.Image? d;
  try {
    d = img.decodeImage(bytes);
  } catch (_) {
    d = null;
  }
  if (d == null) return null;
  var im = d.convert(numChannels: 3);
  if (im.width > maxSide || im.height > maxSide) {
    im = img.copyResize(im,
        width: im.width >= im.height ? maxSide : null,
        height: im.height > im.width ? maxSide : null,
        interpolation: img.Interpolation.average);
  }
  return (
    Uint8List.fromList(img.encodeJpg(im, quality: 95)),
    im.width,
    im.height
  );
}
