import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:document_shrinking/core/utils/image_quality.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

/// A JPEG carrying a camera make and a GPS position in EXIF.
Uint8List jpegWithGps() {
  final im = img.Image(width: 160, height: 120);
  img.fill(im, color: img.ColorRgb8(120, 90, 200));
  im.exif.imageIfd['Make'] = 'LeakyCam';
  im.exif.gpsIfd['GPSLatitudeRef'] = 'N';
  im.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(51, 1);
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

/// PNG whose transparent pixels hide a green colour.
Uint8List pngHiddenColour() {
  final im = img.Image(width: 80, height: 60, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(36, 120, 24, 0));
  img.fillRect(im,
      x1: 30, y1: 20, x2: 50, y2: 40, color: img.ColorRgba8(200, 0, 0, 255));
  return Uint8List.fromList(img.encodePng(im));
}

bool hasBytes(Uint8List hay, String needle) {
  final n = needle.codeUnits;
  outer:
  for (var i = 0; i + n.length <= hay.length; i++) {
    for (var j = 0; j < n.length; j++) {
      if (hay[i + j] != n[j]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  test('the fixture really carries EXIF (guards the tests below)', () {
    final src = jpegWithGps();
    expect(hasBytes(src, 'LeakyCam'), isTrue);
    expect(img.decodeJpg(src)!.exif.gpsIfd.isEmpty, isFalse);
  });

  group('no EXIF/GPS in outputs', () {
    for (final (label, fmt, side, kb) in <(String, OutputFormat, int?, int?)>[
      ('JPG, no limit', OutputFormat.jpg, null, null),
      ('JPG, KB limit', OutputFormat.jpg, null, 100),
      ('JPG, resized', OutputFormat.jpg, 100, null),
      ('PNG', OutputFormat.png, null, null),
    ]) {
      test('Convert: $label', () async {
        final r = await ImageConverter.convert(
            bytes: jpegWithGps(),
            name: 'p.jpg',
            format: fmt,
            maxSide: side,
            maxKb: kb);
        expect(hasBytes(r.bytes, 'LeakyCam'), isFalse);
        final d = img.decodeImage(r.bytes)!;
        expect(d.exif.gpsIfd.isEmpty, isTrue);
      });
    }

    for (final size in PdfPageSize.values) {
      test('Images to PDF: ${size.name}', () async {
        final pdf = await PdfTools.imagesToPdf([jpegWithGps()], size: size);
        expect(hasBytes(pdf, 'LeakyCam'), isFalse);
        expect(hasBytes(pdf, 'Exif'), isFalse);
      });
    }

    test('rgb8 strips EXIF even when no conversion is needed', () {
      final d = img.decodeJpg(jpegWithGps())!;
      expect(ImageQuality.rgb8(d).exif.isEmpty, isTrue);
    });
  });

  group('transparency is flattened onto white', () {
    test('rgb8', () {
      final out = ImageQuality.rgb8(img.decodePng(pngHiddenColour())!);
      final corner = out.getPixel(2, 2);
      expect([corner.r, corner.g, corner.b], [255, 255, 255]);
      final mid = out.getPixel(40, 30);
      expect([mid.r, mid.g, mid.b], [200, 0, 0]);
    });

    test('Images to PDF page shows white, not the hidden colour', () async {
      final pdf = await PdfTools.imagesToPdf([pngHiddenColour()],
          size: PdfPageSize.fitImage);
      final jpg = (await PdfTools.renderPages(pdf, dpi: 72)).first;
      final page = img.decodeJpg(jpg)!;
      final c = page.getPixel(3, 3);
      expect(c.r, greaterThan(245));
      expect(c.g, greaterThan(245));
      expect(c.b, greaterThan(245));
    });
  });
}
