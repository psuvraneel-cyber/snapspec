import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/home/widgets/popular_tools.dart';
import 'package:document_shrinking/features/home_search/home_search_screen.dart';
import 'package:document_shrinking/features/privacy/privacy_promise_screen.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/features/tools/merge_pdf_screen.dart';
import 'package:document_shrinking/l10n/app_localizations.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DocumentRepository repo;
  setUp(() {
    repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
  });

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
  }

  Widget app(Widget home) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      );

  testWidgets('Home leads with privacy and tools, forms come after', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeShell()));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('Private PDF & photo tools'), findsOneWidget);
    expect(find.text('Everything happens on your phone. Nothing is uploaded.'),
        findsOneWidget);
    expect(find.text('Your files never leave your phone'), findsOneWidget);
    final privacyY =
        t.getTopLeft(find.text('Your files never leave your phone')).dy;
    final toolsY = t.getTopLeft(find.text('Popular tools')).dy;
    expect(privacyY, lessThan(toolsY));
    for (final title in popularToolTitles) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    await t.scrollUntilVisible(find.text('Forms with exact size rules'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(t.getTopLeft(find.text('Forms with exact size rules')).dy,
        greaterThan(t.getTopLeft(find.text('Popular tools')).dy));
  });

  testWidgets('Privacy card opens the privacy promise', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeShell()));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await t.tap(find.text('Your files never leave your phone'));
    await t.pumpAndSettle();
    expect(find.byType(PrivacyPromiseScreen), findsOneWidget);
  });

  testWidgets('Privacy promise keeps its honest disclosures', (t) async {
    phone(t);
    await t.pumpWidget(app(const PrivacyPromiseScreen()));
    await t.pumpAndSettle();
    final all =
        PrivacyPromiseScreen.points.map((p) => '${p.$2} ${p.$3}').join(' ');
    // Ads and ML Kit statistics must stay disclosed next to the promise.
    expect(all, contains('advertising ID'));
    expect(all, contains('anonymous usage statistics'));
    expect(all, contains('no accounts'));
    await t.scrollUntilVisible(find.text('Read the full privacy policy'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Read the full privacy policy'), findsOneWidget);
  });

  testWidgets('"All tools" opens the Tools tab', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeShell()));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await t.tap(find.text('All tools'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Extract text (OCR)'), findsOneWidget);
  });

  testWidgets('A popular tool tile opens its tool', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeShell()));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await t.tap(find.text('Merge PDFs').first);
    await t.pumpAndSettle();
    expect(find.byType(MergePdfScreen), findsOneWidget);
  });

  testWidgets('Search finds tools as well as forms', (t) async {
    phone(t);
    await t.pumpWidget(app(const HomeSearchScreen()));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'merge');
    await t.pumpAndSettle();
    expect(find.text('Merge PDFs'), findsOneWidget);
    await t.tap(find.text('Merge PDFs'));
    await t.pumpAndSettle();
    expect(find.byType(MergePdfScreen), findsOneWidget);
  });

  testWidgets('Picking a form for a shared file never lists tools', (t) async {
    phone(t);
    await t.pumpWidget(app(HomeSearchScreen(onPick: (_) {})));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'photo');
    await t.pumpAndSettle();
    expect(find.text('Passport & visa photo'), findsNothing);
  });

  testWidgets('Settings lists SnapSpec Pro, then Privacy with the promise',
      (t) async {
    // Tall enough that every section is built (the list is lazy).
    t.view.physicalSize = const Size(1080, 6000);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const SettingsScreen()));
    await t.pumpAndSettle();
    final proY = t.getTopLeft(find.text('SnapSpec Pro')).dy;
    final privacyY = t.getTopLeft(find.text('Privacy')).dy;
    final displayY = t.getTopLeft(find.text('Display')).dy;
    expect(proY, lessThan(privacyY));
    expect(privacyY, lessThan(displayY));
    expect(find.text('Get SnapSpec Pro'), findsOneWidget);
    expect(find.text('Restore purchases'), findsOneWidget);
    await t.tap(find.text('Privacy promise'));
    await t.pumpAndSettle();
    expect(find.byType(PrivacyPromiseScreen), findsOneWidget);
  });

  testWidgets('Boot screen carries the new tagline', (t) async {
    await t.pumpWidget(const MaterialApp(home: BootScreen()));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Private PDF & photo tools'), findsOneWidget);
  });
}
