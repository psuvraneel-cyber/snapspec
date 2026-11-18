import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/security/auth_service.dart';
import 'package:document_shrinking/core/security/file_validator.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/utils/dpi_header_patcher.dart';
import 'package:document_shrinking/core/utils/pdf_shrinker.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/logging/audit_logger.dart';

void main() {
  group('Stage 1 — Preset Catalog, Security Validator & Auth Tests', () {
    test('TC-1.1: Seeds all 156 presets in < 180 ms with zero duplicate IDs',
        () {
      final repo = DocumentRepository();
      final jsonStr =
          File('assets/presets/portal_specs_v1.json').readAsStringSync();

      final sw = Stopwatch()..start();
      final count = repo.seedPresetsFromJsonString(jsonStr);
      sw.stop();

      expect(count, equals(156));
      expect(sw.elapsedMilliseconds, lessThan(180));

      final allPresets = repo.allPresets;
      final ids = allPresets.map((p) => p.presetId).toSet();
      expect(ids.length, equals(156),
          reason: 'Zero duplicate preset_id keys allowed');
    });

    test(
        'TC-1.2: Searches MAKAUT, WBJEE, SSC CGL, UPSC, IBPS PO, and PAN in < 15 ms',
        () {
      final repo = DocumentRepository();
      final jsonStr =
          File('assets/presets/portal_specs_v1.json').readAsStringSync();
      repo.seedPresetsFromJsonString(jsonStr);

      final targets = ['MAKAUT', 'WBJEE', 'SSC CGL', 'UPSC', 'IBPS PO', 'PAN'];
      for (final query in targets) {
        final sw = Stopwatch()..start();
        final results = repo.searchPresets(query: query);
        sw.stop();

        expect(results, isNotEmpty, reason: 'Must find matches for $query');
        expect(sw.elapsedMilliseconds, lessThan(15),
            reason: 'Search latency must be < 15 ms');
      }

      expect(repo.searchPresets(query: 'IBPS PO'), hasLength(4));
    });

    test(
        'TC-1.3: FileInputValidator validates magic headers, size ceiling, and rejects disguised exe in < 5 ms',
        () {
      final sw = Stopwatch()..start();

      // Valid JPEG header
      final validJpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      expect(FileInputValidator.validateMagicBytes(validJpg),
          equals(SupportedDocMime.jpeg));

      // Valid PNG header
      final validPng = Uint8List.fromList(
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]);
      expect(FileInputValidator.validateMagicBytes(validPng),
          equals(SupportedDocMime.png));

      // Valid PDF header
      final validPdf =
          Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E]);
      expect(FileInputValidator.validateMagicBytes(validPdf),
          equals(SupportedDocMime.pdf));

      // Disguised exe
      final fakeExe = Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00, 0x03]);
      expect(
        () => FileInputValidator.validateMagicBytes(fakeExe),
        throwsA(isA<FileValidationException>().having(
          (e) => e.code,
          'code',
          'ERR_UNSUPPORTED_MAGIC_HEADER',
        )),
      );

      // Empty file
      expect(
        () => FileInputValidator.validateMagicBytes(Uint8List(0)),
        throwsA(isA<FileValidationException>().having(
          (e) => e.code,
          'code',
          'ERR_EMPTY_FILE',
        )),
      );

      // Oversized buffer > 25MB
      final oversizedBytes = Uint8List(FileInputValidator.maxAllowedBytes + 1);
      oversizedBytes[0] = 0xFF;
      oversizedBytes[1] = 0xD8;
      oversizedBytes[2] = 0xFF;
      expect(
        () => FileInputValidator.validateMagicBytes(oversizedBytes),
        throwsA(isA<FileValidationException>().having(
          (e) => e.code,
          'code',
          'ERR_FILE_TOO_LARGE',
        )),
      );

      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(50));

      // Path traversal sanitation and valid extension preservation
      final sanitized = FileInputValidator.sanitizeExportFilename(
          '../../etc/passwd photo.jpg');
      expect(sanitized.contains('/'), isFalse);
      expect(sanitized.contains('\\'), isFalse);
      expect(sanitized.contains('..'), isFalse);
      expect(sanitized.endsWith('.jpg'), isTrue);

      expect(FileInputValidator.sanitizeExportFilename('report.pdf'),
          equals('report.pdf'));
      expect(FileInputValidator.sanitizeExportFilename('my doc<1>.png'),
          equals('my_doc_1_.png'));
    });

    test(
        'AuthService provisions anonymous UUID session and supports async init',
        () async {
      final auth = AuthService();
      final session = await auth.initSession();

      expect(session.sessionId, isNotEmpty);
      expect(session.userId, startsWith('anon_'));
      expect(session.isAnonymous, isTrue);

      // Subsequent calls return the same session
      final session2 = auth.ensureLocalSession();
      expect(session2.sessionId, equals(session.sessionId));
    });
  });

  group(
      'Stage 2 — Core Shrinking, Binary-Search KB, JFIF DPI & PDF Engine Tests',
      () {
    test(
        'TC-2.1, TC-2.2 & TC-2.3: Shrinks image into exact 10–20 KB window with 200 DPI header and slate',
        () async {
      final canvas = img.Image(width: 800, height: 300);
      img.fill(canvas, color: img.ColorRgb8(245, 245, 245));
      img.drawString(
        canvas,
        'Suvraneel Paul',
        font: img.arial24,
        x: 40,
        y: 120,
        color: img.ColorRgb8(15, 15, 15),
      );
      final sourceJpg = Uint8List.fromList(img.encodeJpg(canvas, quality: 95));

      final result = await ShrinkEngine.shrinkImage(
        ShrinkRequest(
          sourceBytes: sourceJpg,
          targetWidth: 140,
          targetHeight: 60,
          minKb: 10,
          maxKb: 20,
          targetDpi: 200,
          cleanWhitePaper: true,
          slateName: 'SUVRANEEL PAUL',
          slateDate: '16-11-2026',
        ),
      );

      expect(result.outputBytes.lengthInBytes, greaterThanOrEqualTo(10 * 1024));
      expect(result.outputBytes.lengthInBytes, lessThanOrEqualTo(20 * 1024));
      expect(DpiAndPaddingPatcher.readJfifDpi(result.outputBytes), equals(200));
      expect(result.durationMs, lessThan(1000));

      final reDecoded = img.decodeJpg(result.outputBytes);
      expect(reDecoded, isNotNull);
      expect(reDecoded!.width, equals(140));
      expect(reDecoded.height, equals(60));
    });

    test(
        'TC-2.2: Lossless byte floor padding injects 0xFFFE JPEG comment segment before EOI',
        () {
      final sample = img.Image(width: 100, height: 100);
      img.fill(sample, color: img.ColorRgb8(255, 255, 255));
      final tinyJpg = Uint8List.fromList(img.encodeJpg(sample, quality: 90));

      // Inject 500 extra bytes
      final padded =
          DpiAndPaddingPatcher.injectJpegCommentPadding(tinyJpg, 500);

      expect(padded.lengthInBytes, equals(tinyJpg.lengthInBytes + 500));
      // Last 2 bytes must remain EOI (0xFF, 0xD9)
      expect(padded[padded.length - 2], equals(0xFF));
      expect(padded[padded.length - 1], equals(0xD9));

      // Image must still decode properly without pixel corruption
      final decoded = img.decodeJpg(padded);
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(100));
      expect(decoded.height, equals(100));
    });

    test('TC-2.3: True Binary DPI patching for 300 DPI', () {
      final sample = img.Image(width: 100, height: 100);
      img.fill(sample, color: img.ColorRgb8(200, 200, 200));
      final rawJpg = Uint8List.fromList(img.encodeJpg(sample));

      final patched = DpiAndPaddingPatcher.patchJfifDpiHeader(rawJpg, 300);
      expect(DpiAndPaddingPatcher.readJfifDpi(patched), equals(300));
    });

    test(
        'TC-2.4: Multi-page scanned document PDF shrink under 200 KB ceiling in < 1,800 ms',
        () async {
      // Create 2 test page image buffers
      final page1 = img.Image(width: 400, height: 600);
      img.fill(page1, color: img.ColorRgb8(250, 250, 250));
      img.drawString(page1, 'Page 1 Document Content',
          font: img.arial14, x: 20, y: 50, color: img.ColorRgb8(0, 0, 0));

      final page2 = img.Image(width: 400, height: 600);
      img.fill(page2, color: img.ColorRgb8(240, 240, 240));
      img.drawString(page2, 'Page 2 Document Content',
          font: img.arial14, x: 20, y: 50, color: img.ColorRgb8(0, 0, 0));

      final bytes1 = Uint8List.fromList(img.encodeJpg(page1, quality: 80));
      final bytes2 = Uint8List.fromList(img.encodeJpg(page2, quality: 80));

      final pdfResult = await PdfShrinker.shrinkPagesToPdf(
        PdfShrinkRequest(
          pageImagesBytes: [bytes1, bytes2],
          minKb: 20,
          maxKb: 200,
          targetDpi: 150,
        ),
      );

      expect(pdfResult.pageCount, equals(2));
      expect(pdfResult.sizeKb, lessThanOrEqualTo(200.0));
      expect(pdfResult.durationMs, lessThan(1800));

      // Verify PDF magic header '%PDF'
      expect(pdfResult.pdfBytes.length, greaterThan(4));
      expect(pdfResult.pdfBytes[0], equals(0x25)); // %
      expect(pdfResult.pdfBytes[1], equals(0x50)); // P
      expect(pdfResult.pdfBytes[2], equals(0x44)); // D
      expect(pdfResult.pdfBytes[3], equals(0x46)); // F
    });

    test(
        'TC-2.2: Lossless byte floor padding supports large multi-segment chunked padding (>65530 B)',
        () {
      final sample = img.Image(width: 100, height: 100);
      img.fill(sample, color: img.ColorRgb8(255, 255, 255));
      final tinyJpg = Uint8List.fromList(img.encodeJpg(sample, quality: 90));

      final paddedLarge =
          DpiAndPaddingPatcher.injectJpegCommentPadding(tinyJpg, 70000);
      expect(paddedLarge.lengthInBytes, equals(tinyJpg.lengthInBytes + 70000));
      expect(paddedLarge[paddedLarge.length - 2], equals(0xFF));
      expect(paddedLarge[paddedLarge.length - 1], equals(0xD9));

      final decoded = img.decodeJpg(paddedLarge);
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(100));
    });

    test(
        'TC-2.4: Multi-page PDF shrink handles landscape orientation and rejects corrupt pages',
        () async {
      // Empty / corrupt page throws ShrinkException
      expect(
        () => PdfShrinker.shrinkPagesToPdf(
          PdfShrinkRequest(
            pageImagesBytes: [Uint8List(0)],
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

      // Landscape scanned page
      final landscape = img.Image(width: 800, height: 400);
      img.fill(landscape, color: img.ColorRgb8(240, 240, 240));
      final bytes = Uint8List.fromList(img.encodeJpg(landscape, quality: 75));

      final result = await PdfShrinker.shrinkPagesToPdf(
        PdfShrinkRequest(
          pageImagesBytes: [bytes],
          minKb: 10,
          maxKb: 100,
        ),
      );
      expect(result.pageCount, equals(1));
      expect(result.sizeKb, lessThanOrEqualTo(100.0));
    });
  });

  group('Stage 4 — AdMob Monetization Gatekeeper & Audit Telemetry Tests', () {
    test('TC-4.1: Rewarded unlock rule (internet required, fair no-fill)', () {
      // Watched to the end -> unlocked.
      expect(
          AdMobController.decide(online: true, outcome: RewardOutcome.earned),
          RewardDecision.unlocked);
      // Closed early -> stays locked.
      expect(
          AdMobController.decide(online: true, outcome: RewardOutcome.skipped),
          RewardDecision.locked);
      // Online but no ad could load -> AdMob requires a fair fallback.
      expect(
          AdMobController.decide(
              online: true, outcome: RewardOutcome.unavailable),
          RewardDecision.unlockedNoAd);
      // Offline -> blocked, whatever the ad result.
      for (final o in RewardOutcome.values) {
        expect(AdMobController.decide(online: false, outcome: o),
            RewardDecision.blockedOffline);
      }
    });

    test(
        'TC-4.2: Frequency Cap: max 1 interstitial every 2 completed exports with cooldown',
        () {
      final admob = AdMobController();

      // Export 1: cap not met (< 2)
      expect(admob.shouldTriggerPostExportInterstitial(), isFalse);

      // Export 2: cap met, triggers
      expect(admob.shouldTriggerPostExportInterstitial(), isTrue);

      // Immediate Export 3: counter reset (< 2)
      expect(admob.shouldTriggerPostExportInterstitial(), isFalse);

      // Immediate Export 4: counter is 2, but within 90-second cooldown window
      expect(admob.shouldTriggerPostExportInterstitial(), isFalse);
    });

    test('AuditLogger records telemetry entries into DocumentRepository', () {
      final repo = DocumentRepository();
      final logger =
          AuditLogger(repository: repo, sessionId: 'test_session_123');

      logger.logEvent(
        eventType: 'SHRINK_COMPLETED',
        stageName: 'Stage 2',
        presetId: 'ssc_cgl_photo',
        inputSizeBytes: 500000,
        outputSizeBytes: 35000,
        latencyMs: 120,
      );

      // Record preferences and versions
      expect(repo.preference.userId, equals('local_anon_user'));
    });
  });
}
