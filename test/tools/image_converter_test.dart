import 'dart:math' as math;
import 'dart:typed_data';

import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

img.Image busy(int w, int h) {
  final rng = math.Random(3);
  final im = img.Image(width: w, height: h);
  for (final p in im) {
    p
      ..r = rng.nextInt(256)
      ..g = rng.nextInt(256)
      ..b = rng.nextInt(256);
  }
  return im;
}

void main() {
  test('JPG to PNG keeps pixels and size', () async {
    final jpg = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 320, height: 200), quality: 90));
    final r = await ImageConverter.convert(
        bytes: jpg, name: 'photo.jpg', format: OutputFormat.png);
    expect(r.name, 'photo_snapspec.png');
    expect(r.mime, 'image/png');
    final d = img.decodePng(r.bytes)!;
    expect((d.width, d.height), (320, 200));
  });

  test('PNG with transparency to JPG is flattened onto white', () async {
    final im = img.Image(width: 50, height: 50, numChannels: 4);
    img.fill(im, color: img.ColorRgba8(0, 0, 0, 0));
    final r = await ImageConverter.convert(
        bytes: Uint8List.fromList(img.encodePng(im)), name: 'sig.png');
    final d = img.decodeJpg(r.bytes)!;
    expect(d.getPixel(25, 25).r, greaterThan(245)); // white, not black
  });

  test('WebP and GIF inputs are accepted', () async {
    // package:image can't encode WebP; a GIF stands in for "other formats".
    final gif =
        Uint8List.fromList(img.encodeGif(img.Image(width: 40, height: 30)));
    final r = await ImageConverter.convert(bytes: gif, name: 'anim.gif');
    expect((r.width, r.height), (40, 30));
    expect(r.name, 'anim_snapspec.jpg');
  });

  test('max side shrinks and keeps the shape', () async {
    final jpg =
        Uint8List.fromList(img.encodeJpg(img.Image(width: 4000, height: 3000)));
    final r =
        await ImageConverter.convert(bytes: jpg, name: 'a.jpg', maxSide: 1000);
    expect((r.width, r.height), (1000, 750));
    final r2 = await ImageConverter.convert(
        bytes: jpg, name: 'a.jpg', maxSide: 1000, format: OutputFormat.png);
    expect((r2.width, r2.height), (1000, 750));
  });

  test('small images are never enlarged', () async {
    final jpg =
        Uint8List.fromList(img.encodeJpg(img.Image(width: 300, height: 200)));
    final r =
        await ImageConverter.convert(bytes: jpg, name: 'a.jpg', maxSide: 2000);
    expect((r.width, r.height), (300, 200));
  });

  for (final limit in [SizeLimit.presets[0], SizeLimit.presets[3]]) {
    test('JPG under ${limit.label} on a detailed photo', () async {
      final src =
          Uint8List.fromList(img.encodeJpg(busy(2400, 1600), quality: 95));
      final r = await ImageConverter.convert(
          bytes: src, name: 'big.jpg', maxKb: limit.kb);
      expect(r.bytes.length, lessThanOrEqualTo(limit.kb * 1024));
      expect(r.width / r.height, closeTo(1.5, 0.01));
      expect(img.decodeJpg(r.bytes), isNotNull);
    });
  }

  test('PNG over the limit warns instead of failing silently', () async {
    final png = Uint8List.fromList(img.encodePng(busy(600, 600)));
    final r = await ImageConverter.convert(
        bytes: png, name: 'n.png', format: OutputFormat.png, maxKb: 50);
    expect(r.warnings.single, contains('Choose JPG'));
  });

  test('unsupported or corrupt files give a clear message', () async {
    expect(
        () => ImageConverter.convert(
            bytes: Uint8List.fromList(List.filled(100, 9)), name: 'x.heic'),
        throwsA(isA<ConvertException>()
            .having((e) => e.message, 'message', contains('x.heic'))));
    final jpg = img.encodeJpg(img.Image(width: 10, height: 10));
    expect(
        () => ImageConverter.convert(
            bytes: Uint8List.fromList(jpg), name: 'a', maxSide: 4),
        throwsA(isA<ConvertException>()));
    expect(
        () => ImageConverter.convert(
            bytes: Uint8List.fromList(jpg), name: 'a', maxKb: 1),
        throwsA(isA<ConvertException>()));
  });

  test('output names are safe', () {
    expect(ImageConverter.outputName('my photo (1).HEIC', OutputFormat.jpg),
        'my photo _1__snapspec.jpg');
    expect(ImageConverter.outputName('noext', OutputFormat.png),
        'noext_snapspec.png');
    expect(ImageConverter.outputName('???.jpg', OutputFormat.jpg),
        '____snapspec.jpg'); // "???" -> "___" + "_snapspec"
  });

  test('preset labels match their sizes', () {
    for (final p in SizeLimit.presets) {
      final expected = p.kb >= 1024 ? '${p.kb ~/ 1024} MB' : '${p.kb} KB';
      expect(p.label, expected);
    }
  });
}
