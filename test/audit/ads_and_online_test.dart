import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/vault_history/vault_history_screen.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late DocumentRepository repo;
  late PortalPreset photo;

  setUp(() {
    repo = DocumentRepository();
    repo.seedPresetsFromJsonString(
        File('assets/presets/portal_specs_v1.json').readAsStringSync());
    photo = repo.allPresets.firstWhere((p) => p.presetId == 'ssc_cgl_photo');
  });

  Widget app(
    Widget home, {
    required NoAdService ads,
    bool Function()? online,
    bool gate = false,
  }) =>
      ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(ads),
          connectivityCheckProvider
              .overrideWithValue(() async => online?.call() ?? true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          builder:
              gate ? (context, child) => InternetGate(child: child!) : null,
          home: home,
        ),
      );

  ShrinkResult fittedPhoto() {
    final bytes = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 413, height: 531), quality: 90));
    return ShrinkResult(
      outputBytes: bytes,
      appliedQuality: 90,
      paddedBytesCount: 0,
      width: 413,
      height: 531,
      dpi: 200,
      durationMs: 1,
    );
  }

  testWidgets('ADS-1: offline shows the connect screen; Try again recovers',
      (tester) async {
    var isOnline = false;
    await tester.pumpWidget(app(
      const Scaffold(body: Text('Home content')),
      ads: NoAdService(),
      online: () => isOnline,
      gate: true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet'), findsOneWidget);
    expect(find.text('Home content'), findsNothing);

    isOnline = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Connect to the internet'), findsNothing);
    expect(find.text('Home content'), findsOneWidget);
  });

  testWidgets('ADS-2: Save asks for an ad; "Not now" does not unlock',
      (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save to Gallery'));
    await tester.pumpAndSettle();
    expect(find.text('Watch a short ad to save this photo'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(ads.rewardedShown, 0);
  });

  testWidgets('ADS-3: closing the ad early keeps the file locked',
      (tester) async {
    final ads = NoAdService(outcome: RewardOutcome.skipped);
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch ad'));
    await tester.pumpAndSettle();
    expect(ads.rewardedShown, 1);
    expect(find.text('Watch the ad to the end to unlock this file.'),
        findsOneWidget);
    expect(repo.allVersions, isEmpty, reason: 'nothing exported or kept');
  });

  testWidgets('ADS-4: offline at save time is blocked without showing an ad',
      (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
      online: () => false,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Gallery'));
    await tester.pumpAndSettle();
    expect(find.text('You are offline. Connect to the internet to continue.'),
        findsOneWidget);
    expect(ads.rewardedShown, 0);
  });

  testWidgets(
      'ADS-5: "Keep in Vault only" stays locked; re-sharing from the Vault needs the ad',
      (tester) async {
    final ads = NoAdService(outcome: RewardOutcome.skipped);
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep in Vault only'));
    await tester.pumpAndSettle();
    expect(repo.allVersions.single.exportUnlocked, isFalse);

    await tester.pumpWidget(app(const VaultHistoryScreen(), ads: ads));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share again'));
    await tester.pumpAndSettle();
    expect(find.text('Watch a short ad to share this file'), findsOneWidget);
    await tester.tap(find.text('Watch ad'));
    await tester.pumpAndSettle();
    expect(ads.rewardedShown, 1);
    expect(repo.allVersions.single.exportUnlocked, isFalse,
        reason: 'ad was closed early');

    // Watching to the end unlocks it for good.
    ads.outcome = RewardOutcome.earned;
    await tester.tap(find.byTooltip('Share again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch ad'));
    await tester.pumpAndSettle();
    expect(repo.allVersions.single.exportUnlocked, isTrue);
  });

  test('ADS-6: interstitial cap — once per 2 exports, 90 s apart', () {
    final caps = AdMobController();
    final t0 = DateTime(2026, 11, 18, 10);
    expect(caps.shouldTriggerPostExportInterstitial(now: t0), isFalse);
    expect(caps.shouldTriggerPostExportInterstitial(now: t0), isTrue);
    expect(
        caps.shouldTriggerPostExportInterstitial(
            now: t0.add(const Duration(seconds: 10))),
        isFalse);
    expect(
        caps.shouldTriggerPostExportInterstitial(
            now: t0.add(const Duration(seconds: 20))),
        isFalse,
        reason: 'inside the 90 s cooldown');
    expect(
        caps.shouldTriggerPostExportInterstitial(
            now: t0.add(const Duration(seconds: 120))),
        isTrue);
  });

  test('ADS-7: test ad units are used outside production builds', () {
    expect(AdMobController.bannerAdUnitId,
        startsWith('ca-app-pub-3940256099942544/'));
    expect(AdMobController.rewardedAdUnitId,
        startsWith('ca-app-pub-3940256099942544/'));
    expect(AdMobController.interstitialAdUnitId,
        startsWith('ca-app-pub-3940256099942544/'));
  });
}
