import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/theme/app_palette.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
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
}
