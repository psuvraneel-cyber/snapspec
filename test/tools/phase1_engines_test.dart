import 'dart:convert' show latin1, utf8;
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/pdf/pdf_compressor.dart';
import 'package:document_shrinking/core/pdf/pdf_objects.dart';
import 'package:document_shrinking/core/pdf/pdf_tidy.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/core/photo/cutout.dart';
import 'package:document_shrinking/core/photo/id_photo.dart';
import 'package:document_shrinking/core/photo/image_converter.dart';
import 'package:document_shrinking/core/photo/perspective.dart';
import 'package:document_shrinking/core/security/file_validator.dart';
import 'package:document_shrinking/core/utils/compliance_checker.dart';
import 'package:document_shrinking/core/utils/dpi_header_patcher.dart';
import 'package:document_shrinking/core/utils/image_quality.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/core/utils/temp_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' as pdfw;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

Uint8List _lzwEncode(Uint8List input) {
  // Simple valid PDF LZW encoder (LSB? No, MSB-first, 9-bit Clear + codes + EOD)
  final bytes = <int>[];
  var bitBuf = 0;
  var bitCount = 0;
  void writeCode(int code, int bits) {
    bitBuf = (bitBuf << bits) | code;
    bitCount += bits;
    while (bitCount >= 8) {
      bitCount -= 8;
      bytes.add((bitBuf >> bitCount) & 0xFF);
      bitBuf &= (1 << bitCount) - 1;
    }
  }

  writeCode(256, 9); // Clear
  for (final b in input) {
    writeCode(b, 9);
  }
  writeCode(257, 9); // EOD
  if (bitCount > 0) {
    bytes.add((bitBuf << (8 - bitCount)) & 0xFF);
  }
  return Uint8List.fromList(bytes);
}

Uint8List _runLengthEncodeRepeated(int byte, int count) =>
    Uint8List.fromList([257 - count, byte, 128]);

Future<Uint8List> _sampleTextPdf(String line) async {
  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: pdfw.PdfPageFormat.a4,
    build: (_) => pw.Center(
      child: pw.Text(line, style: const pw.TextStyle(fontSize: 18)),
    ),
  ));
  return doc.save();
}

void main() {
  setUpAll(() async {
    PdfTools.initializer = pdfrxInitialize;
    await PdfTools.ensureInitialized();
  });

  group('Phase 1 — PDF, Image & Security Engine Upgrades', () {
    test('PdfShrinker respects Letter pageFormat & uses incremental padding',
        () async {
      final page = img.Image(width: 400, height: 500);
      img.fill(page, color: img.ColorRgb8(248, 248, 248));
      final jpg = Uint8List.fromList(img.encodeJpg(page, quality: 75));

      final res = await PdfShrinker.shrinkPagesToPdf(
        PdfShrinkRequest(
          pageImagesBytes: [jpg],
          minKb: 30,
          maxKb: 80,
          pageFormat: pdfw.PdfPageFormat.letter,
        ),
      );
      expect(res.pdfBytes.length, greaterThanOrEqualTo(30 * 1024));
      expect(res.pdfBytes.length, lessThanOrEqualTo(80 * 1024));
      expect(res.paddedBytesCount, greaterThan(0));
      final sizes = await PdfTools.pageSizes(res.pdfBytes);
      expect(sizes.single.width, closeTo(pdfw.PdfPageFormat.letter.width, 1));
      expect(sizes.single.height, closeTo(pdfw.PdfPageFormat.letter.height, 1));
      final s = ComplianceChecker.pdfStructure(res.pdfBytes);
      expect(s.valid, isTrue);
      expect(s.pageCount, 1);
    });

    test('PdfShrinker.isEncryptedPdf handles streams containing /Encrypt text',
        () async {
      final doc = pw.Document();
      // Construct a valid PDF containing raw ASCII "/Encrypt" text inside content
      doc.addPage(pw.Page(
        build: (_) => pw.Center(child: pw.Text('Doc about /Encrypt metadata')),
      ));
      final validPdf = await doc.save();
      expect(PdfShrinker.isEncryptedPdf(validPdf), isFalse);

      // Synthetic encrypted sample still detected
      expect(
        PdfShrinker.isEncryptedPdf(
          Uint8List.fromList(
            latin1.encode('%PDF-1.7\n1 0 obj << /Encrypt 2 0 R >> endobj'),
          ),
        ),
        isTrue,
      );
    });

    test('ComplianceChecker.pdfStructure parses /ObjStm compressed PDFs',
        () async {
      final a = await _sampleTextPdf('Page one');
      final b = await _sampleTextPdf('Page two');
      final merged = await PdfTools.merge([a, b]);
      // PdfTidy saves with object streams (/ObjStm), where /Type /Page is inside compressed streams
      expect(latin1.decode(merged), contains('/ObjStm'));
      final s = ComplianceChecker.pdfStructure(merged);
      expect(s.valid, isTrue);
      expect(s.pageCount, 2);
    });

    test('DpiAndPaddingPatcher finds APP0 JFIF even after APP1/EXIF segment',
        () {
      final im = img.Image(width: 64, height: 64);
      img.fill(im, color: img.ColorRgb8(180, 180, 180));
      im.exif.imageIfd['Make'] = 'TestCam';
      final baseJpg = Uint8List.fromList(img.encodeJpg(im, quality: 90));
      // Build JPEG with EXIF APP1 BEFORE JFIF APP0
      final exifSeg = baseJpg[2] == 0xFF && baseJpg[3] == 0xE0
          ? baseJpg
          : Uint8List.fromList([
              0xFF,
              0xD8,
              0xFF,
              0xE1,
              0x00,
              0x08,
              0x45,
              0x78,
              0x69,
              0x66,
              0x00,
              0x00,
              ...baseJpg.sublist(2),
            ]);
      final patched = DpiAndPaddingPatcher.patchJfifDpiHeader(exifSeg, 300);
      expect(DpiAndPaddingPatcher.readJfifDpi(patched), 300);
    });

    test('FileInputValidator & TempFiles block trailing-dot reserved names',
        () async {
      expect(FileInputValidator.sanitizeExportFilename('nul.'), 'doc_nul.');
      expect(
          FileInputValidator.sanitizeExportFilename('CON.jpg'), 'doc_CON.jpg');
      expect(FileInputValidator.sanitizeExportFilename('CON..pdf'), 'CON_pdf');

      final prevRoot = TempFiles.tempRoot;
      final tmp = await Directory.systemTemp.createTemp('snapspec_tmp_test_');
      TempFiles.tempRoot = () async => tmp;
      try {
        final f = await TempFiles.writeForShare('../../nul.', [1, 2, 3]);
        expect(f.parent.path, endsWith('share'));
        expect(f.existsSync(), isTrue);
        expect(f.readAsBytesSync(), [1, 2, 3]);
      } finally {
        TempFiles.tempRoot = prevRoot;
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test('ImageQuality clears ICC/PNG textData, casts & far corner specks', () {
      final pngIm = img.Image(width: 32, height: 32);
      pngIm.iccProfile =
          img.IccProfile('sRGB', img.IccProfileCompression.none, Uint8List(8));
      pngIm.textData = {'Author': 'SecretPerson'};
      ImageQuality.stripMetadata(pngIm);
      expect(pngIm.iccProfile, isNull);
      expect(pngIm.textData, isNull);

      // Warm yellow paper (225, 200, 160) with dark ink stroke
      final warm = img.Image(width: 120, height: 120);
      img.fill(warm, color: img.ColorRgb8(225, 200, 160));
      img.fillRect(warm,
          x1: 30, y1: 50, x2: 90, y2: 70, color: img.ColorRgb8(20, 20, 40));
      final cleaned = ImageQuality.cleanDocument(warm);
      final bgPixel = cleaned.getPixel(10, 10);
      expect(bgPixel.r, greaterThan(245));
      expect(bgPixel.g, greaterThan(245));
      expect(bgPixel.b, greaterThan(245));

      // Speck far from centered ink should be ignored by inkBounds
      final sheet = img.Image(width: 400, height: 400);
      img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(sheet,
          x1: 140, y1: 160, x2: 260, y2: 240, color: img.ColorRgb8(10, 10, 10));
      // Small speck in upper-left corner
      img.fillRect(sheet,
          x1: 20, y1: 20, x2: 24, y2: 24, color: img.ColorRgb8(10, 10, 10));
      final b = ImageQuality.inkBounds(sheet)!;
      expect(b.x, greaterThan(60));
      expect(b.y, greaterThan(60));
    });

    test(
        'PdfObjects decodes UTF-8 BOM, LZWDecode, RunLengthDecode & NUL inline images',
        () {
      final bomStr = PdfString(
          Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('हिंदी')]));
      expect(bomStr.text, 'हिंदी');

      final rawPayload = Uint8List.fromList([10, 20, 30, 40, 50]);
      final lzwStream = PdfStream(
          {'Filter': const PdfName('LZWDecode')}, _lzwEncode(rawPayload));
      expect(decodePdfStream(lzwStream), rawPayload);

      final rlStream = PdfStream({'Filter': const PdfName('RunLengthDecode')},
          _runLengthEncodeRepeated(0x42, 7));
      expect(decodePdfStream(rlStream), List.filled(7, 0x42));

      // Inline uncompressed 2x2 grayscale ending in 0x00 pixel byte
      final content = Uint8List.fromList([
        ...'BI /W 2 /H 2 /BPC 8 /CS /G ID '.codeUnits,
        0x10,
        0x20,
        0x30,
        0x00,
        ...' EI Q'.codeUnits,
      ]);
      final imgs = findInlineImages(content);
      expect(imgs, hasLength(1));
      expect(imgs.single.data, [0x10, 0x20, 0x30, 0x00]);
    });

    test('PdfTools.findTextRects finds search text with normalized boxes',
        () async {
      final pdf = await _sampleTextPdf('Passport ID AB1234567 verified');
      final hits = await PdfTools.findTextRects(pdf, 'AB1234567');
      expect(hits, isNotEmpty);
      expect(hits.first.page, 0);
      expect(hits.first.left, inInclusiveRange(0.0, 1.0));
      expect(hits.first.right, greaterThan(hits.first.left));
      expect(hits.first.bottom, greaterThan(hits.first.top));
    });

    test('Perspective.detectCorners detects bright doc on dark table', () {
      final scene = img.Image(width: 300, height: 400);
      img.fill(scene, color: img.ColorRgb8(25, 25, 30));
      img.fillRect(scene,
          x1: 50,
          y1: 60,
          x2: 245,
          y2: 340,
          color: img.ColorRgb8(240, 240, 235));
      final corners = Perspective.detectCorners(scene);
      expect(Perspective.validate(corners, 300, 400), isNull);
      expect(corners[0].x, inInclusiveRange(35, 70));
      expect(corners[0].y, inInclusiveRange(45, 80));
      expect(corners[2].x, inInclusiveRange(230, 260));
      expect(corners[2].y, inInclusiveRange(325, 355));
    });

    test('Cutout bilinear upsampling smooths coarse mask transitions',
        () async {
      final im = img.Image(width: 80, height: 80);
      img.fill(im, color: img.ColorRgb8(20, 40, 180));
      final bytes = Uint8List.fromList(img.encodePng(im));
      final mask = [0.0, 1.0, 0.0, 1.0];
      final res = await Cutout.apply(
          imageBytes: bytes, mask: mask, maskWidth: 2, maskHeight: 2);
      final out = img.decodePng(res.bytes)!;
      // Near center boundary, bilinear interpolation creates smooth mid-alpha
      final midAlpha = out.getPixel(40, 40).a;
      expect(midAlpha, inInclusiveRange(90, 170));
    });

    test('IdPhotoMaker hits tight KB limit cleanly via yuv420 + fallback',
        () async {
      final portrait = img.Image(width: 400, height: 400);
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 400; x++) {
          portrait.setPixelRgb(
              x, y, (x * 7 + y) % 255, (y * 11) % 255, (x + y * 3) % 255);
        }
      }
      final bytes = Uint8List.fromList(img.encodeJpg(portrait, quality: 95));
      const tightSpec = IdPhotoSpec(
        id: 'tight_test',
        country: 'Test',
        document: 'Tight Spec',
        widthMm: 51,
        heightMm: 51,
        headMinMm: 25,
        headMaxMm: 35,
        digitalWidth: 600,
        digitalHeight: 600,
        digitalMinKb: 5,
        digitalMaxKb: 22,
        background: 'White',
        sourceUrl: 'https://example.org',
      );
      final out = await IdPhotoMaker.make(
        sourceBytes: bytes,
        spec: tightSpec,
        crop: const IdCrop(0, 0, 400, 400),
      );
      expect(out.digitalJpeg.length,
          lessThanOrEqualTo(tightSpec.digitalMaxKb! * 1024));
    });

    test('PdfCompressor shrinks multi-page image PDF cleanly inside window',
        () async {
      final im = img.Image(width: 900, height: 1200);
      for (var y = 0; y < 1200; y++) {
        for (var x = 0; x < 900; x++) {
          im.setPixelRgb(x, y, (x * 3) % 255, (y * 5) % 255, (x + y) % 255);
        }
      }
      final doc = pw.Document();
      final mem =
          pw.MemoryImage(Uint8List.fromList(img.encodeJpg(im, quality: 92)));
      doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Image(mem))));
      doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Image(mem))));
      final raw = await doc.save();

      final shrunk = await PdfCompressor.compress(raw, minKb: 10, maxKb: 120);
      expect(shrunk, isNotNull);
      expect(shrunk!.bytes.length, inInclusiveRange(10 * 1024, 120 * 1024));
      expect(shrunk.pageCount, 2);
    });

    test('PdfTidy deduplicates identical large image streams on merge',
        () async {
      final im = img.Image(width: 160, height: 160);
      for (var y = 0; y < 160; y++) {
        for (var x = 0; x < 160; x++) {
          im.setPixelRgb(x, y, (x * 7) % 255, (y * 13) % 255, 180);
        }
      }
      final jpg = Uint8List.fromList(img.encodeJpg(im, quality: 85));
      final p1 = await PdfTools.imagesToPdf([jpg]);
      final p2 = await PdfTools.imagesToPdf([jpg]);
      final merged = await PdfTools.merge([p1, p2]);
      final compacted = tidyPdf(TidyJob(merged))!;
      expect(compacted.length, lessThan(p1.length + p2.length));
    });

    test('ImageConverter quantizes flat PNG graphics under tight KB limit',
        () async {
      final doc = img.Image(width: 800, height: 800);
      img.fill(doc, color: img.ColorRgb8(255, 255, 255));
      for (var i = 0; i < 400; i += 20) {
        img.fillRect(doc,
            x1: i,
            y1: i,
            x2: i + 10,
            y2: i + 40,
            color: img.ColorRgb8(10 + i ~/ 2, 20, 30));
      }
      final raw = Uint8List.fromList(img.encodePng(doc));
      final res = await ImageConverter.convert(
          bytes: raw, name: 'diagram.png', format: OutputFormat.png, maxKb: 15);
      expect(res.warnings, isEmpty);
      expect(res.bytes.length, lessThanOrEqualTo(15 * 1024));
    });
  });
}
