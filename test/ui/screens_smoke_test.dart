import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/home_search/home_search_screen.dart';
import 'package:document_shrinking/features/portal/portal_screen.dart';
import 'package:document_shrinking/features/quick_tools/quick_tool_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/l10n/app_localizations.dart';
import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/settings_store.dart';
import 'package:document_shrinking/core/theme/app_palette.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:document_shrinking/models/portal_preset.dart';

void main() {
  late DocumentRepository sharedRepo;
  late List<PortalPreset> samplePresets;

  setUpAll(() {
    sharedRepo = DocumentRepository();
    final jsonStr =
        File('assets/presets/portal_specs_v1.json').readAsStringSync();
    sharedRepo.seedPresetsFromJsonString(jsonStr);
    samplePresets = sharedRepo.allPresets;
  });

  Widget createTestApp({
    Widget? home,
    bool highContrast = false,
    DocumentRepository? repo,
  }) {
    final activeRepo = repo ?? sharedRepo;
    return ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(activeRepo),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
        highContrastProvider.overrideWith((ref) => highContrast),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          final hc = ref.watch(highContrastProvider);
          return MaterialApp(
            title: 'Document Shrinking',
            debugShowCheckedModeBanner: false,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildAppTheme(highContrast: hc),
            home: home ?? const HomeShell(),
          );
        },
      ),
    );
  }

  group('Stage 3 & 5 — UI Screens, Navigation & Localization Smoke Tests', () {
    testWidgets(
        'TC-3.1: HomeSearchScreen renders, searches presets, and filters by category',
        (tester) async {
      await tester.pumpWidget(createTestApp(home: const HomeSearchScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Find your portal'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      // Search for SSC
      await tester.enterText(find.byType(TextField), 'SSC CGL');
      await tester.pumpAndSettle();
      expect(find.textContaining('SSC CGL'), findsWidgets);

      // Switch category chip to Govt_ID (search query is still SSC CGL)
      await tester.ensureVisible(find.text('Government ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Government ID'));
      await tester.pumpAndSettle();
      // No SSC CGL cards should match under Govt_ID category
      expect(find.text('No portal specifications found for "SSC CGL"'),
          findsOneWidget);
    });

    testWidgets(
        'TC-3.1: High contrast recolours screens and is restored after restart',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('settings_test_');
      final store = SettingsStore(dir: () async => dir);
      final container = ProviderContainer(
        overrides: [
          documentRepositoryProvider.overrideWithValue(sharedRepo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
      );
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: DocumentShrinkingApp(settingsStore: store),
      ));
      await tester.pumpAndSettle();
      expect(find.text('What are you applying for?'), findsOneWidget);
      AppColors colors() =>
          AppColors.of(tester.element(find.byType(HomeShell)));
      expect(colors().highContrast, isFalse);

      container.read(highContrastProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(colors().highContrast, isTrue);
      expect(colors().ink, Colors.black);
      final settingsFile = File('${dir.path}/settings.json');
      for (int i = 0;
          i < 40 &&
              !(settingsFile.existsSync() &&
                  settingsFile.readAsStringSync().contains('high_contrast'));
          i++) {
        await tester
            .runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(settingsFile.readAsStringSync(), contains('"high_contrast":true'));

      // "Restart": a fresh app with the same settings file comes back in
      // high contrast.
      final container2 = ProviderContainer(
        overrides: [
          documentRepositoryProvider.overrideWithValue(sharedRepo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
      );
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container2,
        child: DocumentShrinkingApp(
            key: const ValueKey('restart'), settingsStore: store),
      ));
      for (int i = 0; i < 40 && !container2.read(highContrastProvider); i++) {
        await tester
            .runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(container2.read(highContrastProvider), isTrue);
      // Let the branded boot screen finish before the test ends.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      dir.deleteSync(recursive: true);
    });

    testWidgets(
        'TC-3.1: StudioEditorScreen is 100% ad-free and runs shrink simulation',
        (tester) async {
      final preset =
          samplePresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo');

      // Without an upload the Shrink button must be disabled (no fake export)
      await tester.pumpWidget(createTestApp(
        home: StudioEditorScreen(preset: preset),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Upload a photo to continue'), findsOneWidget);
      final disabledBtn = tester.widget<FilledButton>(find.ancestor(
          of: find.text('Fit to portal spec'),
          matching: find.byType(FilledButton)));
      expect(disabledBtn.onPressed, isNull);

      final photo = img.Image(width: 600, height: 800);
      img.fill(photo, color: img.ColorRgb8(200, 180, 160));
      await tester.pumpWidget(createTestApp(
        home: StudioEditorScreen(
          key: const ValueKey('with-upload'),
          preset: preset,
          initialBytes: Uint8List.fromList(img.encodeJpg(photo)),
          initialFileName: 'photo.jpg',
        ),
      ));
      await tester.pumpAndSettle();

      // Verify Studio title and preset specs
      expect(find.text('Passport Photograph'), findsOneWidget);
      expect(find.text(preset.portalName), findsOneWidget);

      // Verify STRICTLY 100% AD-FREE (No Ad banner or sponsored element in StudioEditorScreen)
      expect(find.text('Sponsored'), findsNothing);
      expect(find.text('Advertisement'), findsNothing);

      // Toggle slate and shadow remover
      await tester.tap(find.text('Add Candidate Name & Date of Photo Slate'));
      await tester.pumpAndSettle();

      // Trigger Shrink simulation
      final shrinkBtn = find.text('Fit to portal spec');
      expect(shrinkBtn, findsOneWidget);
      await tester.tap(shrinkBtn);
      // Processing runs in a real isolate and paints a step label per frame:
      // alternate real waiting with frame pumps until the Result appears.
      for (int i = 0; i < 60 && find.text('Result').evaluate().isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      // Verifies navigation to VerificationReportScreen
      expect(find.text('Result'), findsOneWidget);
      expect(find.text('Pixel size'), findsOneWidget);
      expect(find.text('File size'), findsOneWidget);
      expect(find.text('DPI in file header'), findsOneWidget);
      expect(find.text('Size, pixels and format match the portal rules'),
          findsOneWidget);
    });

    testWidgets(
        'TC-3.1: VerificationReportScreen saves to Vault and VaultHistoryScreen displays it',
        (tester) async {
      final localRepo = DocumentRepository();
      localRepo.seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());

      final preset = localRepo.allPresets.first;
      final dummyResult = ShrinkResult(
        outputBytes: Uint8List.fromList([
          0xFF,
          0xD8,
          0xFF,
          0xE0,
          0x00,
          0x10,
          0x4A,
          0x46,
          0x49,
          0x46,
          0x00,
          0x01,
          0x01,
          0x01,
          0x00,
          0xC8,
          0x00,
          0xC8,
          0x00,
          0x00,
          0xFF,
          0xD9
        ]),
        appliedQuality: 85,
        paddedBytesCount: 0,
        width: preset.targetWidthPx,
        height: preset.targetHeightPx,
        dpi: preset.targetDpi,
        durationMs: 42,
      );

      await tester.pumpWidget(createTestApp(
        repo: localRepo,
        home: VerificationReportScreen(
          preset: preset,
          result: dummyResult,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Result'), findsOneWidget);
      // The 22-byte stub has no image frame: the real checker must say so.
      expect(find.text('Some checks need your attention'), findsOneWidget);
      expect(find.text('Could not read'), findsOneWidget);

      await tester.tap(find.text('Keep in Vault only'));
      await tester.pumpAndSettle();
      expect(find.text('In your Vault'), findsOneWidget);
      expect(localRepo.allVersions, hasLength(1));
      expect(localRepo.allVersions.single.complianceStatus, 'FALLBACK_WARNING');

      await tester.pumpWidget(
          createTestApp(repo: localRepo, home: const VaultHistoryScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Your Vault'), findsOneWidget);
      expect(find.text('Preset: ${preset.presetId}'), findsOneWidget);
    });

    testWidgets(
        'TC-3.2: Passes Android Tap Target and WCAG Touch Target guidelines (>= 48x48 dp)',
        (tester) async {
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      final SemanticsHandle handle = tester.ensureSemantics();

      // Verifies tap targets meet Android 48x48 dp guidelines
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      handle.dispose();
    });

    testWidgets(
        'TC-3.2: Layout resilience up to 200% text scaling with zero RenderFlex overflow',
        (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(2.0),
          ),
          child: createTestApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(HomeShell), findsOneWidget);
    });

    testWidgets(
        'UI-2.1: Home shows popular portals, opens a portal checklist and search',
        (tester) async {
      await tester.pumpWidget(createTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Popular portals'), findsOneWidget);
      expect(find.text('SSC CGL'), findsOneWidget);
      expect(find.text('Passport'), findsOneWidget);
      // No continue card without vault history
      expect(find.text('Continue where you left off'), findsNothing);

      await tester.tap(find.text('SSC CGL'));
      await tester.pumpAndSettle();
      expect(find.byType(PortalScreen), findsOneWidget);
      expect(find.text('0 of 3 documents ready'), findsOneWidget);
      expect(find.text('Start'), findsNWidgets(3));

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search exam or ID'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeSearchScreen), findsOneWidget);
    });

    testWidgets(
        'UI-2.2: Continue card appears after saving one of several portal slots',
        (tester) async {
      final repo = DocumentRepository();
      repo.seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
      final slot =
          repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo');
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      await repo.saveDocumentVersion(
        DocumentRecord(
          documentId: 'd1',
          title: 'SSC CGL - Photo',
          sourceMimeType: 'image/jpeg',
          originalLocalUri: 'photo.jpg',
          originalSizeBytes: 4,
          sha256Checksum: 'x',
          createdAt: DateTime(2026, 11, 17),
        ),
        DocumentVersion(
          versionId: 'v1',
          documentId: 'd1',
          presetId: slot.presetId,
          versionNumber: 1,
          outputLocalUri: 'memory',
          outputMimeType: 'image/jpeg',
          outputSizeBytes: 4,
          targetMinKb: slot.minSizeKb,
          targetMaxKb: slot.maxSizeKb,
          outputWidthPx: slot.targetWidthPx,
          outputHeightPx: slot.targetHeightPx,
          outputDpi: slot.targetDpi,
          jpegQualityApplied: 80,
          paddingBytesAdded: 0,
          whiteBgFilterApplied: false,
          complianceStatus: 'PASSED',
          processingDurationMs: 1,
          createdAt: DateTime(2026, 11, 17),
        ),
        outputBytes: bytes,
      );

      await tester.pumpWidget(createTestApp(repo: repo));
      await tester.pumpAndSettle();

      expect(find.text('Continue where you left off'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.textContaining('Next: Candidate Signature'), findsOneWidget);

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 3 documents ready'), findsOneWidget);
      expect(find.text('Redo'), findsOneWidget);
    });

    testWidgets('UI-2.3: Quick tool builds a custom spec for the studio',
        (tester) async {
      await tester.pumpWidget(createTestApp(
          home: const QuickToolScreen(mode: QuickToolMode.photo)));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Min size'), '60');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Max size'), '40');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Minimum KB must be smaller than maximum KB'),
          findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Max size'), '90');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(StudioEditorScreen), findsOneWidget);
      expect(find.text('Resize photo to KB'), findsWidgets);
      expect(find.textContaining('60–90 KB'), findsOneWidget);
    });
  });
}
