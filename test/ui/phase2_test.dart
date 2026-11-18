import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/theme/app_palette.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/core/widgets/empty_state.dart';
import 'package:document_shrinking/core/widgets/page_header.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/home_search/home_search_screen.dart';
import 'package:document_shrinking/features/portal/portal_screen.dart';
import 'package:document_shrinking/features/quick_tools/quick_tool_screen.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DocumentRepository repo;

  setUpAll(() {
    repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
  });

  Widget testApp(Widget home) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: home,
        ),
      );

  group('Phase 2 – Task 1: Plus Jakarta Sans typeface & licences', () {
    testWidgets('default text theme uses PlusJakartaSans and tabular figures',
        (tester) async {
      late TextTheme capturedTheme;
      await tester.pumpWidget(testApp(Builder(builder: (context) {
        capturedTheme = Theme.of(context).textTheme;
        return const Scaffold(body: Text('SnapSpec 12345'));
      })));
      await tester.pumpAndSettle();

      expect(capturedTheme.bodyMedium?.fontFamily, 'PlusJakartaSans');
      expect(capturedTheme.titleLarge?.fontFamily, 'PlusJakartaSans');
      expect(AppType.numbers.fontFamily, 'PlusJakartaSans');
      expect(
        AppType.numbers.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    testWidgets(
        'licence registry includes Plus Jakarta Sans and Settings opens LicensePage',
        (tester) async {
      registerFontLicenses();
      final entries = await LicenseRegistry.licenses.toList();
      final hasFont =
          entries.any((e) => e.packages.contains('Plus Jakarta Sans'));
      expect(hasFont, isTrue);

      await tester.pumpWidget(testApp(const SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Open-source licences'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('Open-source licences'));
      await tester.pumpAndSettle();
      expect(find.text('Open-source licences'), findsOneWidget);

      await tester.tap(find.text('Open-source licences'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    });
  });

  group('Phase 2 – Task 3: Consistent SnapAppBar headers', () {
    testWidgets('all 7 secondary screens render SnapAppBar with expected text',
        (tester) async {
      final preset =
          repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo');
      final result = ShrinkResult(
        outputBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        appliedQuality: 85,
        paddedBytesCount: 0,
        width: preset.targetWidthPx,
        height: preset.targetHeightPx,
        dpi: preset.targetDpi,
        durationMs: 1,
      );

      final screens = <(Widget, String, String?)>[
        (const HomeSearchScreen(), 'Find your portal', null),
        (PortalScreen(portalName: preset.portalName), 'SSC CGL', null),
        (const VaultHistoryScreen(), 'Your Vault', '0 files on this phone'),
        (const SettingsScreen(), 'Settings', null),
        (
          StudioEditorScreen(preset: preset),
          'Passport Photograph',
          'SSC CGL',
        ),
        (
          VerificationReportScreen(preset: preset, result: result),
          'Result',
          null,
        ),
        (
          const QuickToolScreen(mode: QuickToolMode.photo),
          'Resize photo to KB',
          null,
        ),
      ];

      for (final (screen, expectedTitle, expectedSubtitle) in screens) {
        await tester.pumpWidget(testApp(screen));
        await tester.pumpAndSettle();
        final bar = tester.widget<SnapAppBar>(find.byType(SnapAppBar));
        expect(bar.title, expectedTitle);
        expect(bar.subtitle, expectedSubtitle);
        expect(find.text(expectedTitle), findsWidgets);
        if (expectedSubtitle != null) {
          expect(find.text(expectedSubtitle), findsOneWidget);
        }
      }
    });
  });

  group('Phase 2 – Task 4: Empty states with next step', () {
    testWidgets('Vault empty CTA switches HomeShell back to Home tab',
        (tester) async {
      await tester.pumpWidget(testApp(const HomeShell()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vault'));
      await tester.pumpAndSettle();
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(find.text('Fit your first document'), findsOneWidget);

      await tester.tap(find.text('Fit your first document'));
      await tester.pumpAndSettle();
      expect(find.text('What are you applying for?'), findsOneWidget);
    });

    testWidgets('Vault standalone without onGoHome hides the CTA button',
        (tester) async {
      await tester.pumpWidget(testApp(const VaultHistoryScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(find.text('Fit your first document'), findsNothing);
    });

    testWidgets('Search empty state clears query and resets category to All',
        (tester) async {
      await tester.pumpWidget(testApp(const HomeSearchScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'SSC CGL');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Government ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Government ID'));
      await tester.pumpAndSettle();

      expect(find.text('No match for “SSC CGL”'), findsOneWidget);
      expect(find.text('Clear search'), findsOneWidget);

      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('No match for “SSC CGL”'), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, isEmpty);
      expect(find.textContaining('SSC CGL'), findsWidgets);
    });

    testWidgets(
        'Portal with no slots renders defensive empty state without CTA',
        (tester) async {
      await tester.pumpWidget(
        testApp(const PortalScreen(portalName: 'Nonexistent Portal')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('No documents listed'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });
  });
}
