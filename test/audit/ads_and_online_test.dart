import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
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
    photo = repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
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

  testWidgets('ADS-1: the app opens offline; ads start only once online',
      (tester) async {
    var isOnline = false;
    final ads = NoAdService();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(repo),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => isOnline),
        // Settings were restored at launch (the app widget does this).
        settingsRestoredProvider.overrideWith((ref) => true),
      ],
      child: MaterialApp(
        theme: buildAppTheme(highContrast: false),
        builder: (context, child) => InternetGate(
            recheckEvery: const Duration(seconds: 30), child: child!),
        home: const Scaffold(body: Text('Home content')),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Home content'), findsOneWidget);
    expect(find.text('Connect to the internet'), findsNothing);
    expect(ads.initializeCalls, 0, reason: 'offline: ads not started');

    isOnline = true;
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(ads.initializeCalls, greaterThan(0));
  });

  testWidgets('ADS-1b: a Pro user never starts the ad service', (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        documentRepositoryProvider.overrideWithValue(repo),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => true),
        settingsRestoredProvider.overrideWith((ref) => true),
        isProProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        theme: buildAppTheme(highContrast: false),
        builder: (context, child) => InternetGate(child: child!),
        home: const Scaffold(body: Text('Home content')),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Home content'), findsOneWidget);
    expect(ads.initializeCalls, 0);
  });

  testWidgets('ADS-2: Save and Share on the Result screen never ask for an ad',
      (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save photo'));
    await tester.pumpAndSettle();
    expect(find.text('Watch ad'), findsNothing);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Watch ad'), findsNothing);
    expect(ads.rewardedShown, 0);
  });

  testWidgets('ADS-4: saving works offline, with no ad', (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
      online: () => false,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save photo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You are offline'), findsNothing);
    expect(ads.rewardedShown, 0);
  });

  testWidgets('ADS-5: files in the Vault can be shared again without an ad',
      (tester) async {
    final ads = NoAdService();
    await tester.pumpWidget(app(
      VerificationReportScreen(preset: photo, result: fittedPhoto()),
      ads: ads,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep in Vault only'));
    await tester.pumpAndSettle();
    expect(repo.allVersions, hasLength(1));

    await tester.pumpWidget(app(const VaultHistoryScreen(), ads: ads));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share again'));
    await tester.pumpAndSettle();
    expect(find.text('Watch ad'), findsNothing);
    expect(ads.rewardedShown, 0);
  });

  test('ADS-6: no two full-screen ads within 60 s (Aggressive Max)', () {
    final caps = AdMobController();
    final t0 = DateTime(2026, 11, 18, 10);
    expect(caps.mayShowProcessingInterstitial(now: t0), isTrue);
    caps.interstitialShown(now: t0);
    expect(
        caps.mayShowProcessingInterstitial(
            now: t0.add(const Duration(seconds: 59))),
        isFalse,
        reason: 'inside the 60 s cooldown');
    expect(
        caps.mayShowProcessingInterstitial(
            now: t0.add(const Duration(seconds: 60))),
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
