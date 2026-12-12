// Every image engine, end to end: outputs never carry EXIF/GPS, and
// transparent input areas come out white (never the colour hidden behind
// them). Guards fixes #2 and #3 of the tools benchmark across all tools,
// not just Convert and Images to PDF.
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/pdf/searchable_pdf.dart';
import 'package:document_shrinking/core/photo/cutout.dart';
import 'package:document_shrinking/core/photo/id_photo.dart';
import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:document_shrinking/core/photo/perspective.dart';
import 'package:document_shrinking/core/photo/prepare.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/features/tools/straighten_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

const leak = 'LeakyCam';

/// 400 x 300 photo with camera make + GPS in EXIF.
Uint8List gpsJpeg() {
  final im = img.Image(width: 400, height: 300);
  img.fill(im, color: img.ColorRgb8(120, 90, 200));
  img.fillRect(im,
      x1: 150, y1: 100, x2: 250, y2: 200, color: img.ColorRgb8(20, 160, 40));
  im.exif.imageIfd['Make'] = leak;
  im.exif.gpsIfd['GPSLatitudeRef'] = 'N';
  im.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(51, 1);
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

/// 400 x 300 PNG: transparent everywhere (hiding green), opaque red centre.
Uint8List hiddenPng() {
  final im = img.Image(width: 400, height: 300, numChannels: 4);
  img.fill(im, color: img.ColorRgba8(36, 120, 24, 0));
  img.fillRect(im,
      x1: 150,
      y1: 100,
      x2: 250,
      y2: 200,
      color: img.ColorRgba8(200, 0, 0, 255));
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

/// Asserts the corner of an output image is white (not the hidden green).
void expectWhiteCorner(Uint8List bytes, {int x = 3, int y = 3}) {
  final d = img.decodeImage(bytes)!;
  final c = d.getPixel(x, y);
  expect([c.r, c.g, c.b].every((v) => v > 240), isTrue,
      reason: 'corner is (${c.r}, ${c.g}, ${c.b}), expected white');
}

Future<img.Image> pdfPage(Uint8List pdf) async => img
    .decodeJpg((await PdfTools.renderPages(pdf, dpi: 72, pages: [0])).first)!;

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  // Each case runs one engine on [input] and returns the bytes it would save
  // or share (or embed in a PDF).
  final engines = <String, Future<Uint8List> Function(Uint8List input)>{
    'prepareJpeg (Passport, OCR, Remove bg, Straighten input)': (b) async =>
        (await prepareJpeg(b))!.$1,
    'Convert JPG': (b) async =>
        (await ImageConverter.convert(bytes: b, name: 'x')).bytes,
    'Convert JPG ≤ 50 KB': (b) async =>
        (await ImageConverter.convert(bytes: b, name: 'x', maxKb: 50)).bytes,
    'Resize to KB (keepShape)': (b) async => (await ShrinkEngine.shrinkImage(
            ShrinkRequest(
                sourceBytes: b,
                targetWidth: 3000,
                targetHeight: 3000,
                minKb: 5,
                maxKb: 50,
                fitMode: FitMode.keepShape)))
        .outputBytes,
    'Studio photo (cover)': (b) async => (await ShrinkEngine.shrinkImage(
            ShrinkRequest(
                sourceBytes: b,
                targetWidth: 200,
                targetHeight: 230,
                minKb: 5,
                maxKb: 50)))
        .outputBytes,
    'Signature cleaner (contain + clean)': (b) async =>
        (await ShrinkEngine.shrinkImage(ShrinkRequest(
                sourceBytes: b,
                targetWidth: 140,
                targetHeight: 60,
                minKb: 1,
                maxKb: 20,
                cleanWhitePaper: true,
                fitMode: FitMode.contain)))
            .outputBytes,
    'Passport digital photo': (b) async => (await IdPhotoMaker.make(
            sourceBytes: b,
            crop: const IdCrop(0, 0, 300, 300),
            spec: IdPhotoSpecs.byId('us_passport')))
        .digitalJpeg,
    'Passport print sheet': (b) async => (await IdPhotoMaker.make(
            sourceBytes: b,
            crop: const IdCrop(0, 0, 300, 300),
            spec: IdPhotoSpecs.byId('us_passport')))
        .printSheetJpeg,
    'Straighten': (b) =>
        Perspective.warp(b, Perspective.defaultCorners(400, 300)),
    'Straighten + scanner look': (b) async => cleanPaperJpeg(
        await Perspective.warp(b, Perspective.defaultCorners(400, 300))),
    'Remove background (white)': (b) async => (await Cutout.apply(
            imageBytes: b,
            mask: List.filled(16, 1.0),
            maskWidth: 4,
            maskHeight: 4,
            background: CutoutBackground.white))
        .bytes,
  };

  final pdfEngines = <String, Future<Uint8List> Function(Uint8List input)>{
    'Images to PDF (fit)': (b) =>
        PdfTools.imagesToPdf([b], size: PdfPageSize.fitImage),
    'Searchable PDF (OCR)': (b) =>
        SearchablePdf.build([OcrPage(b, const [])], size: PdfPageSize.fitImage),
    'Compress PDF / Studio PDF slot': (b) async =>
        (await PdfShrinker.shrinkPagesToPdf(
                PdfShrinkRequest(pageImagesBytes: [b], minKb: 1, maxKb: 300)))
            .pdfBytes,
  };

  group('no EXIF/GPS in any output', () {
    for (final e in {...engines, ...pdfEngines}.entries) {
      test(e.key, () async {
        final out = await e.value(gpsJpeg());
        expect(hasBytes(out, leak), isFalse);
        expect(hasBytes(out, 'Exif'), isFalse);
      });
    }
  });

  group('transparent areas come out white', () {
    for (final e in engines.entries) {
      test(e.key, () async {
        final out = await e.value(hiddenPng());
        expectWhiteCorner(out);
      });
    }
    for (final e in pdfEngines.entries) {
      test(e.key, () async {
        final page = await pdfPage(await e.value(hiddenPng()));
        final c = page.getPixel(3, 3);
        expect([c.r, c.g, c.b].every((v) => v > 240), isTrue,
            reason: 'corner is (${c.r}, ${c.g}, ${c.b}), expected white');
      });
    }
  });
}
