import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_banner.dart';
import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/app_info.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/portal/portal_screen.dart';
import 'package:document_shrinking/features/quick_tools/quick_tool_screen.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/tools/tools_screen.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:document_shrinking/models/input_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _sampleJpg({int width = 120, int height = 120, int quality = 85}) =>
    Uint8List.fromList(
      img.encodeJpg(img.Image(width: width, height: height), quality: quality),
    );

Uint8List _fakePdf({bool encrypted = false}) => Uint8List.fromList(
      ascii.encode(
        '%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n'
        '2 0 obj<</Type/Pages/Count 1/Kids[3 0 R]>>endobj\n'
        '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\n'
        'xref\n0 4\n'
        'trailer<</Size 4/Root 1 0 R${encrypted ? '/Encrypt 4 0 R' : ''}>>\n'
        'startxref\n180\n%%EOF',
      ),
    );

void main() {
  late DocumentRepository repo;
  late NoAdService ads;

  setUp(() {
    repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
    ads = NoAdService();
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(ads),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: home,
        ),
      );

  group('Phase 3 UI & UX upgrades', () {
    testWidgets('QuickTool defaults min size to 1 KB and applies KB chips',
        (tester) async {
      final shared = _sampleJpg();
      await tester.pumpWidget(app(QuickToolScreen(
        mode: QuickToolMode.photo,
        initialFiles: [InputFile(shared, 'shared_photo.jpg')],
      )));
      await tester.pumpAndSettle();

      final minField = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Min size'));
      expect(minField.controller!.text, '1');

      await tester.tap(find.text('500 KB'));
      await tester.pumpAndSettle();
      final maxField = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Max size'));
      expect(maxField.controller!.text, '500');

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(StudioEditorScreen), findsOneWidget);
      expect(find.text('shared_photo.jpg'), findsOneWidget);
    });

    test('WBPSC presets moved from University into Exams category', () {
      final wbpsc = repo.allPresets
          .where((p) => p.presetId.startsWith('wbpsc_'))
          .toList();
      expect(wbpsc, isNotEmpty);
      for (final p in wbpsc) {
        expect(p.category, 'Exams');
      }
    });

    testWidgets('PortalScreen shows SSC live-photo guidance note',
        (tester) async {
      await tester.pumpWidget(app(
          const PortalScreen(portalName: 'SSC CGL (Combined Graduate Level)')));
      await tester.pumpAndSettle();

      expect(find.text('0 of 2 documents ready'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.textContaining('capture your photograph live'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(
          find.textContaining('capture your photograph live'), findsOneWidget);
    });

    testWidgets(
        'VerificationReport has no inline ad, supports zoomable Before/After, PDF paging and Adjust in Studio',
        (tester) async {
      final photo =
          repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
      final before = _sampleJpg(width: 200, height: 200);
      final after = _sampleJpg(width: 413, height: 531);

      await tester.pumpWidget(app(VerificationReportScreen(
        preset: photo,
        sourcePreviewBytes: before,
        sourceSizeBytes: 512 * 1024,
        result: ShrinkResult(
          outputBytes: after,
          appliedQuality: 90,
          paddedBytesCount: 0,
          width: 413,
          height: 531,
          dpi: 200,
          durationMs: 1,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.byType(AdBannerSlot), findsNothing);
      expect(find.text('Tap preview to zoom & compare Before / After'),
          findsOneWidget);

      await tester
          .tap(find.text('Tap preview to zoom & compare Before / After'));
      await tester.pumpAndSettle();
      expect(find.text('Before / After inspection'), findsOneWidget);
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);

      await tester.tap(find.text('Before'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close preview'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Adjust in Studio'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Adjust in Studio'), findsOneWidget);

      final pdfPreset =
          repo.allPresets.firstWhere((p) => p.docFormat.toUpperCase() == 'PDF');
      await tester.pumpWidget(app(VerificationReportScreen(
        key: const ValueKey('pdf-report'),
        preset: pdfPreset,
        result: ShrinkResult(
          outputBytes: _fakePdf(),
          appliedQuality: 85,
          paddedBytesCount: 0,
          width: 1240,
          height: 1754,
          dpi: 150,
          durationMs: 2,
          pageCount: 2,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.text('Page 1 of 2 • Tap to inspect'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 2 • Tap to inspect'), findsOneWidget);
    });

    testWidgets(
        'Studio blocks encrypted PDF before ad gate and offers Unlock recovery',
        (tester) async {
      final pdfPreset =
          repo.allPresets.firstWhere((p) => p.docFormat.toUpperCase() == 'PDF');
      await tester.pumpWidget(app(StudioEditorScreen(
        preset: pdfPreset,
        initialFiles: [
          InputFile(_fakePdf(encrypted: true), 'locked_doc.pdf'),
        ],
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Fit to portal spec'));
      await tester.pumpAndSettle();

      expect(find.textContaining('password-protected'), findsOneWidget);
      expect(find.text('Unlock PDF'), findsOneWidget);
      expect(ads.rewardedShown, 0);
    });

    testWidgets(
        'Studio supports page reordering for PDF slots and live Slate preview',
        (tester) async {
      final pdfPreset =
          repo.allPresets.firstWhere((p) => p.docFormat.toUpperCase() == 'PDF');
      await tester.pumpWidget(app(StudioEditorScreen(
        preset: pdfPreset,
        initialFiles: [
          InputFile(_sampleJpg(width: 60, height: 60), 'p1.jpg'),
          InputFile(_sampleJpg(width: 80, height: 80), 'p2.jpg'),
        ],
      )));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Move page up'), findsOneWidget);
      expect(find.byTooltip('Move page down'), findsOneWidget);

      await tester.tap(find.byTooltip('Move page down').first);
      await tester.pumpAndSettle();

      final slatePreset = repo.allPresets
          .firstWhere((p) => p.requiresNameDopSlate && !p.flexibleSize);
      await tester.pumpWidget(app(StudioEditorScreen(
          key: const ValueKey('slate'), preset: slatePreset)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
          find.widgetWithText(TextField, 'Candidate name'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.enterText(
          find.widgetWithText(TextField, 'Candidate name'), 'Anita Sen');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('ANITA SEN'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('ANITA SEN'), findsOneWidget);
    });

    testWidgets(
        'Vault uses plain-English slot names, filter chips and action sheet',
        (tester) async {
      final photoPreset =
          repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
      final pdfPreset =
          repo.allPresets.firstWhere((p) => p.docFormat.toUpperCase() == 'PDF');
      final now = DateTime(2026, 12, 12, 10, 30);

      await repo.saveDocumentVersion(
        DocumentRecord(
          documentId: 'd1',
          title: 'Passport Photo',
          sourceMimeType: 'image/jpeg',
          originalLocalUri: 'a.jpg',
          originalSizeBytes: 50000,
          sha256Checksum: 'h1',
          createdAt: now,
        ),
        DocumentVersion(
          versionId: 'v1',
          documentId: 'd1',
          presetId: photoPreset.presetId,
          versionNumber: 1,
          outputLocalUri: 'mem1.jpg',
          outputMimeType: 'image/jpeg',
          outputSizeBytes: 30000,
          targetMinKb: photoPreset.minSizeKb,
          targetMaxKb: photoPreset.maxSizeKb,
          outputWidthPx: 413,
          outputHeightPx: 531,
          outputDpi: 200,
          jpegQualityApplied: 90,
          paddingBytesAdded: 0,
          whiteBgFilterApplied: false,
          complianceStatus: 'PASSED',
          processingDurationMs: 10,
          createdAt: now,
          exportUnlocked: true,
        ),
        outputBytes: _sampleJpg(width: 48, height: 48),
      );
      await repo.saveDocumentVersion(
        DocumentRecord(
          documentId: 'd2',
          title: 'Marksheet PDF',
          sourceMimeType: 'application/pdf',
          originalLocalUri: 'b.pdf',
          originalSizeBytes: 80000,
          sha256Checksum: 'h2',
          createdAt: now.add(const Duration(minutes: 1)),
        ),
        DocumentVersion(
          versionId: 'v2',
          documentId: 'd2',
          presetId: pdfPreset.presetId,
          versionNumber: 1,
          outputLocalUri: 'mem2.pdf',
          outputMimeType: 'application/pdf',
          outputSizeBytes: 60000,
          targetMinKb: pdfPreset.minSizeKb,
          targetMaxKb: pdfPreset.maxSizeKb,
          outputWidthPx: 1240,
          outputHeightPx: 1754,
          outputDpi: 150,
          jpegQualityApplied: 85,
          paddingBytesAdded: 0,
          whiteBgFilterApplied: false,
          complianceStatus: 'PASSED',
          processingDurationMs: 12,
          createdAt: now.add(const Duration(minutes: 1)),
          exportUnlocked: true,
        ),
        outputBytes: _fakePdf(),
      );

      await tester.pumpWidget(app(const VaultHistoryScreen()));
      await tester.pumpAndSettle();

      expect(find.textContaining('Preset:'), findsNothing);
      expect(find.text(photoPreset.slotName), findsOneWidget);
      expect(find.text(pdfPreset.slotName), findsOneWidget);
      expect(find.text('Marksheet PDF'), findsOneWidget);

      await tester.tap(find.text('PDFs'));
      await tester.pumpAndSettle();
      expect(find.text('Passport Photo'), findsNothing);
      expect(find.text('Marksheet PDF'), findsOneWidget);

      await tester.tap(find.text('Marksheet PDF'));
      await tester.pumpAndSettle();
      expect(find.text('View file'), findsOneWidget);
      expect(find.text('Redo in Studio'), findsOneWidget);
    });

    testWidgets('ToolsScreen searches tools and hides banner when inactive',
        (tester) async {
      await tester.pumpWidget(app(const ToolsScreen(isActive: false)));
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerSlot), findsNothing);

      await tester.pumpWidget(app(
          const ToolsScreen(key: ValueKey('tools-active'), isActive: true)));
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerSlot), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Watermark');
      await tester.pumpAndSettle();
      expect(find.text('Watermark & page numbers'), findsOneWidget);
      expect(find.text('Merge PDFs'), findsNothing);
    });

    testWidgets('SettingsScreen shows Storage section, cache clear and version',
        (tester) async {
      await tester.pumpWidget(app(const SettingsScreen()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Clear temporary cache'), 200);
      expect(find.text('Saved Vault files'), findsOneWidget);

      await tester.scrollUntilVisible(find.text(kAppVersionLabel), 200);
      expect(find.text(kAppVersionLabel), findsOneWidget);
    });
  });
}
