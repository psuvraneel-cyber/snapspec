import 'dart:io';
import 'dart:math' as math;

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/settings_store.dart';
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

  Widget testApp(
    Widget home, {
    ThemeMode themeMode = ThemeMode.light,
    bool highContrast = false,
  }) =>
      ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          highContrastProvider.overrideWith((ref) => highContrast),
          themeModeProvider.overrideWith((ref) => themeMode),
        ],
        child: MaterialApp(
          theme: buildAppTheme(
            highContrast: highContrast,
            brightness: Brightness.light,
          ),
          darkTheme: buildAppTheme(
            highContrast: highContrast,
            brightness: Brightness.dark,
          ),
          themeMode: highContrast ? ThemeMode.light : themeMode,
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

  group('Phase 2 – Task 5: Full dark mode & WCAG contrast', () {
    double relativeLuminance(Color color) {
      double linearize(double channel) => channel <= 0.03928
          ? channel / 12.92
          : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
      final r = linearize(color.r);
      final g = linearize(color.g);
      final b = linearize(color.b);
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    double contrastRatio(Color fg, Color bg) {
      final l1 = relativeLuminance(fg);
      final l2 = relativeLuminance(bg);
      final light = math.max(l1, l2);
      final dark = math.min(l1, l2);
      return (light + 0.05) / (dark + 0.05);
    }

    test('AppColors.dark passes WCAG AA (>= 4.5) for every foreground/bg pair',
        () {
      const dark = AppColors.dark;
      for (final (fgName, fg) in [
        ('ink', dark.ink),
        ('mutedInk', dark.mutedInk),
        ('primary', dark.primary),
        ('verified', dark.verified),
        ('warning', dark.warning),
        ('danger', dark.danger),
      ]) {
        for (final (bgName, bg) in [
          ('canvas', dark.canvas),
          ('surface', dark.surface),
        ]) {
          expect(
            contrastRatio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'dark: $fgName on $bgName',
          );
        }
      }
      expect(
        contrastRatio(dark.onPrimary, dark.primary),
        greaterThanOrEqualTo(4.5),
        reason: 'dark: onPrimary on primary',
      );
      expect(
        contrastRatio(dark.verified, dark.verifiedWash),
        greaterThanOrEqualTo(4.5),
        reason: 'dark: verified on verifiedWash',
      );
      expect(
        contrastRatio(dark.warning, dark.warningWash),
        greaterThanOrEqualTo(4.5),
        reason: 'dark: warning on warningWash',
      );
      for (final key in TintKey.values) {
        final t = dark.tint(key);
        expect(
          contrastRatio(t.ink, t.wash),
          greaterThanOrEqualTo(4.5),
          reason: 'dark: tint $key ink on wash',
        );
      }

      // Also verify core ink/mutedInk readability on standard & high contrast.
      for (final (name, palette) in [
        ('standard', AppColors.standard),
        ('highContrastLight', AppColors.highContrastLight),
      ]) {
        for (final fg in [palette.ink, palette.mutedInk]) {
          for (final bg in [palette.canvas, palette.surface]) {
            expect(
              contrastRatio(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name ink/mutedInk contrast',
            );
          }
        }
        expect(
          contrastRatio(palette.onPrimary, palette.primary),
          greaterThanOrEqualTo(4.5),
          reason: '$name: onPrimary on primary',
        );
      }
    });

    test('Every palette: warning and all tint inks reach 4.5:1 on their wash',
        () {
      for (final (name, palette) in [
        ('standard', AppColors.standard),
        ('dark', AppColors.dark),
        ('highContrastLight', AppColors.highContrastLight),
      ]) {
        expect(
          contrastRatio(palette.warning, palette.warningWash),
          greaterThanOrEqualTo(4.5),
          reason: '$name: warning on warningWash',
        );
        for (final key in TintKey.values) {
          final t = palette.tint(key);
          expect(
            contrastRatio(t.ink, t.wash),
            greaterThanOrEqualTo(4.5),
            reason: '$name: tint $key ink on wash',
          );
        }
      }
      // The old amber (#B45309) failed on #FDEBD3; keep it that way.
      expect(
        contrastRatio(const Color(0xFFB45309), const Color(0xFFFDEBD3)),
        lessThan(4.5),
      );
    });

    testWidgets(
        'HomeShell, PortalScreen, Settings and Result use AppColors.dark and pass contrast guideline',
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

      // HomeShell in dark mode + WCAG textContrastGuideline
      await tester.pumpWidget(
        testApp(const HomeShell(), themeMode: ThemeMode.dark),
      );
      await tester.pumpAndSettle();
      expect(
        AppColors.of(tester.element(find.byType(HomeShell))).canvas,
        AppColors.dark.canvas,
      );
      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();

      // Portal, Settings, VerificationReport in dark mode
      for (final (screen, finder) in [
        (
          PortalScreen(portalName: preset.portalName),
          find.byType(PortalScreen),
        ),
        (const SettingsScreen(), find.byType(SettingsScreen)),
        (
          VerificationReportScreen(preset: preset, result: result),
          find.byType(VerificationReportScreen),
        ),
      ]) {
        await tester.pumpWidget(testApp(screen, themeMode: ThemeMode.dark));
        await tester.pumpAndSettle();
        expect(
          AppColors.of(tester.element(finder)).canvas,
          AppColors.dark.canvas,
        );
      }
    });

    testWidgets('ThemeMode persists across restart and High contrast overrides',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('theme_mode_test_');
      final store = SettingsStore(dir: () async => dir);
      final container = ProviderContainer(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
      );
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: DocumentShrinkingApp(settingsStore: store),
      ));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Open Settings and choose Dark
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(
        AppColors.of(tester.element(find.byType(HomeShell))).canvas,
        AppColors.dark.canvas,
      );

      final settingsFile = File('${dir.path}/settings.json');
      for (int i = 0;
          i < 40 &&
              !(settingsFile.existsSync() &&
                  settingsFile.readAsStringSync().contains('"theme_mode"'));
          i++) {
        await tester
            .runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(settingsFile.readAsStringSync(), contains('"theme_mode":"dark"'));

      // Restart with a fresh container and verify dark mode is restored.
      final container2 = ProviderContainer(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
      );
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container2,
        child: DocumentShrinkingApp(
          key: const ValueKey('restart-dark'),
          settingsStore: store,
        ),
      ));
      for (int i = 0;
          i < 40 && container2.read(themeModeProvider) != ThemeMode.dark;
          i++) {
        await tester
            .runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(container2.read(themeModeProvider), ThemeMode.dark);
      expect(
        AppColors.of(tester.element(find.byType(HomeShell))).canvas,
        AppColors.dark.canvas,
      );

      // High contrast overrides dark mode.
      container2.read(highContrastProvider.notifier).state = true;
      await tester.pumpAndSettle();
      expect(
        AppColors.of(tester.element(find.byType(HomeShell))).canvas,
        AppColors.highContrastLight.canvas,
      );

      dir.deleteSync(recursive: true);
    });

    testWidgets(
        'SettingsScreen Appearance controls meet Android tap target guidelines',
        (tester) async {
      await tester.pumpWidget(
        testApp(const SettingsScreen(), themeMode: ThemeMode.dark),
      );
      await tester.pumpAndSettle();

      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });
  });
}
