import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/legal.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(Widget home) {
    final repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
    return ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(repo),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
      ],
      child: MaterialApp(theme: buildAppTheme(highContrast: false), home: home),
    );
  }

  test('LEGAL-1: policy links point at the published GitHub Pages site', () {
    for (final url in [Legal.privacyUrl, Legal.termsUrl, Legal.disclaimerUrl]) {
      expect(url, startsWith('https://psuvraneel-cyber.github.io/snapspec/'));
    }
    expect(Legal.shortDisclaimer, contains('not affiliated'));
    expect(Legal.fullDisclaimer, contains(Legal.disclaimerUrl));
    for (final (_, url) in Legal.officialSources) {
      expect(url, startsWith('https://'));
    }
  });

  testWidgets('LEGAL-2: Settings shows the disclaimer and legal links',
      (tester) async {
    await tester.pumpWidget(app(const SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Terms and conditions'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Not affiliated with any government'), findsOneWidget);
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('Terms and conditions'), findsOneWidget);

    await tester.ensureVisible(find.text('Not affiliated with any government'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not affiliated with any government'));
    await tester.pumpAndSettle();
    expect(find.textContaining('acting on behalf of'), findsOneWidget);
  });

  testWidgets('LEGAL-3: Home ends with the non-affiliation notice',
      (tester) async {
    await tester.pumpWidget(app(const HomeShell()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(Legal.shortDisclaimer), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text(Legal.shortDisclaimer), findsOneWidget);
    expect(find.text('Official sources'), findsOneWidget);
  });
}
