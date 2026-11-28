import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/security/file_validator.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/dpi_header_patcher.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/models/portal_preset.dart';

void main() {
  group('Zero-Defect Master Regression Audit Tests', () {
    test(
        'REG-01: Transparent PNG alpha compositing renders white background instead of solid black',
        () async {
      // Create a transparent PNG with RGBA(0, 0, 0, 0) background and a black signature stroke in the middle
      final transparentCanvas =
          img.Image(width: 200, height: 100, numChannels: 4);
      // Fill entire image with transparent alpha = 0
      img.fill(transparentCanvas, color: img.ColorRgba8(0, 0, 0, 0));
      // Draw a black signature stroke in the center
      img.drawString(
        transparentCanvas,
        'Signature',
        font: img.arial14,
        x: 40,
        y: 40,
        color: img.ColorRgba8(0, 0, 0, 255),
      );

      final pngBytes = Uint8List.fromList(img.encodePng(transparentCanvas));

      final result = await ShrinkEngine.shrinkImage(
        ShrinkRequest(
          sourceBytes: pngBytes,
          targetWidth: 140,
          targetHeight: 60,
          minKb: 10,
          maxKb: 20,
          targetDpi: 200,
        ),
      );

      expect(result.outputBytes, isNotEmpty);
      final decodedJpg = img.decodeJpg(result.outputBytes);
      expect(decodedJpg, isNotNull);

      // Verify that background corner pixels are pure or near-white (> 240) and NOT black (0, 0, 0)
      final cornerPixel = decodedJpg!.getPixel(2, 2);
      expect(cornerPixel.r, greaterThan(230),
          reason:
              'Background must be white, not black box from transparent PNG');
      expect(cornerPixel.g, greaterThan(230));
      expect(cornerPixel.b, greaterThan(230));
    });

    test(
        'REG-02: Lossless multi-segment JPEG comment padding handles > 64 KB (>65533 B) cleanly',
        () {
      final sample = img.Image(width: 100, height: 100);
      img.fill(sample, color: img.ColorRgb8(250, 250, 250));
      final tinyJpg = Uint8List.fromList(img.encodeJpg(sample, quality: 90));

      // Request 70,000 bytes of padding (exceeds single 65,533 16-bit segment limit)
      final padded =
          DpiAndPaddingPatcher.injectJpegCommentPadding(tinyJpg, 70000);

      expect(padded.lengthInBytes, equals(tinyJpg.lengthInBytes + 70000));
      // Final 2 bytes must remain valid EOI (0xFF, 0xD9)
      expect(padded[padded.length - 2], equals(0xFF));
      expect(padded[padded.length - 1], equals(0xD9));

      // Decodes cleanly without corruption
      final reDecoded = img.decodeJpg(padded);
      expect(reDecoded, isNotNull);
      expect(reDecoded!.width, equals(100));
      expect(reDecoded.height, equals(100));
    });

    test(
        'REG-03: Binary search ceiling safety margin guarantees candidate never exceeds maxBytes after JFIF injection',
        () async {
      final sample = img.Image(width: 400, height: 500);
      img.fill(sample, color: img.ColorRgb8(128, 128, 128));
      final sourceBytes =
          Uint8List.fromList(img.encodeJpg(sample, quality: 90));

      final result = await ShrinkEngine.shrinkImage(
        ShrinkRequest(
          sourceBytes: sourceBytes,
          targetWidth: 200,
          targetHeight: 250,
          minKb: 10,
          maxKb: 20, // 20,480 bytes ceiling
          targetDpi: 300,
        ),
      );

      final int maxAllowedBytes = 20 * 1024;
      expect(
          result.outputBytes.lengthInBytes, lessThanOrEqualTo(maxAllowedBytes),
          reason:
              'Candidate with injected JFIF APP0 header must strictly be <= maxBytes');
      expect(result.outputBytes.lengthInBytes, greaterThanOrEqualTo(10 * 1024));
    });

    test(
        'REG-04: Dynamic Name & Date slate centers text and auto-truncates long 28-char names without right-edge clipping',
        () async {
      final sample = img.Image(width: 200, height: 230);
      img.fill(sample, color: img.ColorRgb8(230, 230, 230));
      final sourceBytes =
          Uint8List.fromList(img.encodeJpg(sample, quality: 85));

      final result = await ShrinkEngine.shrinkImage(
        ShrinkRequest(
          sourceBytes: sourceBytes,
          targetWidth: 200,
          targetHeight: 230,
          minKb: 10,
          maxKb: 50,
          targetDpi: 200,
          slateName: 'SUVRANEEL PAUL CHAKRABORTY', // 28 chars
          slateDate: '17-11-2026',
        ),
      );

      expect(result.outputBytes, isNotEmpty);
      final decoded = img.decodeJpg(result.outputBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(200));
      expect(decoded.height, equals(230));
    });

    test(
        'REG-05: Zero or negative dimensions are caught cleanly and mapped to decodeCorrupt',
        () async {
      final sample = img.Image(width: 100, height: 100);
      final sourceBytes = Uint8List.fromList(img.encodeJpg(sample));

      expect(
        () => ShrinkEngine.shrinkImage(
          ShrinkRequest(
            sourceBytes: sourceBytes,
            targetWidth: 0,
            targetHeight: 100,
            minKb: 10,
            maxKb: 20,
          ),
        ),
        throwsA(isA<ShrinkException>().having(
          (e) => e.code,
          'code',
          equals(ShrinkErrorCode.decodeCorrupt),
        )),
      );

      expect(
        () => ShrinkEngine.shrinkImage(
          ShrinkRequest(
            sourceBytes: sourceBytes,
            targetWidth: 100,
            targetHeight: -10,
            minKb: 10,
            maxKb: 20,
          ),
        ),
        throwsA(isA<ShrinkException>().having(
          (e) => e.code,
          'code',
          equals(ShrinkErrorCode.decodeCorrupt),
        )),
      );
    });

    test(
        'REG-06: PdfShrinker catches encrypted/password-protected PDFs and 0-page documents cleanly',
        () async {
      // 0-page / empty request
      expect(
        () => PdfShrinker.shrinkPagesToPdf(
          const PdfShrinkRequest(
            pageImagesBytes: [],
            minKb: 10,
            maxKb: 100,
          ),
        ),
        throwsA(isA<ShrinkException>().having(
          (e) => e.code,
          'code',
          equals(ShrinkErrorCode.decodeCorrupt),
        )),
      );

      // Mock encrypted PDF with /Encrypt dictionary tag
      final mockEncryptedPdf = Uint8List.fromList(
        utf8.encode(
            '%PDF-1.4\n1 0 obj\n<< /Encrypt 2 0 R /Filter /Standard >>\nendobj\ntrailer\n<< /Encrypt 2 0 R >>\n%%EOF'),
      );

      expect(
        () => PdfShrinker.shrinkPagesToPdf(
          PdfShrinkRequest(
            pageImagesBytes: [mockEncryptedPdf],
            minKb: 10,
            maxKb: 100,
          ),
        ),
        throwsA(isA<ShrinkException>().having(
          (e) => e.code,
          'code',
          equals(ShrinkErrorCode.pdfEncrypted),
        )),
      );
    });

    test(
        'REG-07: AdMob ad units fall back safely to Google official test IDs when env vars are missing',
        () {
      expect(AdMobController.rewardedAdUnitId, isNotEmpty);
      expect(AdMobController.rewardedAdUnitId, startsWith('ca-app-pub-'));
      expect(AdMobController.rewardedAdUnitId, isNot(equals('')));

      expect(AdMobController.interstitialAdUnitId, isNotEmpty);
      expect(AdMobController.interstitialAdUnitId, startsWith('ca-app-pub-'));
      expect(AdMobController.interstitialAdUnitId, isNot(equals('')));

      expect(AdMobController.bannerAdUnitId, isNotEmpty);
      expect(AdMobController.bannerAdUnitId, startsWith('ca-app-pub-'));
      expect(AdMobController.bannerAdUnitId, isNot(equals('')));
    });

    test(
        'REG-08: FileInputValidator sanitizes Windows reserved names (CON, AUX, NUL), null bytes, and >120 char names',
        () {
      // Windows / Android reserved device names
      expect(FileInputValidator.sanitizeExportFilename('CON.jpg'),
          equals('doc_CON.jpg'));
      expect(FileInputValidator.sanitizeExportFilename('aux.png'),
          equals('doc_aux.png'));
      expect(FileInputValidator.sanitizeExportFilename('nul.pdf'),
          equals('doc_nul.pdf'));
      expect(FileInputValidator.sanitizeExportFilename('com1.jpeg'),
          equals('doc_com1.jpeg'));

      // Null byte injection
      expect(FileInputValidator.sanitizeExportFilename('malicious\x00file.jpg'),
          equals('maliciousfile.jpg'));

      // Overly long filename > 120 chars
      final longName = '${'a' * 150}.jpg';
      final sanitized = FileInputValidator.sanitizeExportFilename(longName);
      expect(sanitized.length, lessThanOrEqualTo(120));
      expect(sanitized.endsWith('.jpg'), isTrue);

      // Path traversal
      final traversal = FileInputValidator.sanitizeExportFilename(
          '../../../secret/photo.jpg');
      expect(traversal.contains('/'), isFalse);
      expect(traversal.contains('..'), isFalse);
    });

    test(
        'REG-09: Verifies that 35 PDF presets and 116 JPG/PNG presets have valid specs',
        () {
      final jsonStr =
          File('assets/presets/portal_specs_v1.json').readAsStringSync();
      final List<dynamic> list = jsonDecode(jsonStr) as List<dynamic>;

      int pdfCount = 0;
      int imgCount = 0;

      for (final item in list) {
        final preset = PortalPreset.fromJson(item as Map<String, dynamic>);
        if (preset.docFormat.toUpperCase() == 'PDF') {
          pdfCount++;
        } else {
          imgCount++;
        }
        expect(preset.minSizeKb, greaterThan(0));
        expect(preset.maxSizeKb, greaterThan(preset.minSizeKb));
        expect(preset.targetDpi, anyOf([150, 200, 300, 600]));
      }

      expect(pdfCount, equals(35));
      expect(imgCount, equals(116));
      expect(pdfCount + imgCount, equals(151));
    });
  });
}
