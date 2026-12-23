import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/billing/billing_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/allowance.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/home_screen.dart';
import 'package:document_shrinking/features/pro/pro_screen.dart';
import 'package:document_shrinking/features/tools/tools_screen.dart';
import 'package:document_shrinking/features/tools/widgets/next_step_strip.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _FakeTrialBilling implements BillingService {
  @override
  Stream<PurchaseUpdate> get updates => const Stream.empty();

  @override
  Future<List<ProPlan>> plans() async => const [
        ProPlan(
          basePlanId: 'yearly',
          price: '₹699.00',
          priceMicros: 699000000,
          currencyCode: 'INR',
          period: 'P1Y',
          autoRenews: true,
          freeTrialPeriod: 'P7D',
          highlight: true,
        ),
        ProPlan(
          basePlanId: 'monthly',
          price: '₹99.00',
          priceMicros: 99000000,
          currencyCode: 'INR',
          period: 'P1M',
          autoRenews: true,
        ),
      ];

  @override
  Future<bool> buy(ProPlan plan) async => false;

  @override
  Future<bool?> hasActivePro() async => false;

  @override
  Future<bool?> restore() async => false;

  @override
  void dispose() {}
}

void main() {
  group('Aggressive Max AdMobController', () {
    test('enforces 60 s global cooldown across all full-screen formats', () {
      final c = AdMobController();
      final t0 = DateTime(2026, 12, 23, 10, 0);
      expect(c.mayShowProcessingInterstitial(now: t0), isTrue);
      c.interstitialShown(now: t0);
      expect(
          c.mayShowProcessingInterstitial(
              now: t0.add(const Duration(seconds: 59))),
          isFalse);
      expect(
          c.mayShowRewardedInterstitial(
              now: t0.add(const Duration(seconds: 59))),
          isFalse);
      expect(
          c.mayShowProcessingInterstitial(
              now: t0.add(const Duration(seconds: 60))),
          isTrue);
      expect(
          c.mayShowRewardedInterstitial(
              now: t0.add(const Duration(seconds: 60))),
          isTrue);

      // Rewarded video also resets the global full-screen cooldown.
      final t1 = t0.add(const Duration(minutes: 2));
      c.rewardedShown(now: t1);
      expect(
          c.mayShowProcessingInterstitial(
              now: t1.add(const Duration(seconds: 30))),
          isFalse);
      expect(
          c.mayShowProcessingInterstitial(
              now: t1.add(const Duration(seconds: 60))),
          isTrue);
    });

    test('caps unprompted interstitials at 8 per 30-min rolling window', () {
      final c = AdMobController();
      final t0 = DateTime(2026, 12, 23, 10, 0);
      for (var i = 0; i < 8; i++) {
        final t = t0.add(Duration(minutes: i * 2));
        expect(c.mayShowProcessingInterstitial(now: t), isTrue);
        c.interstitialShown(now: t);
      }
      // 9th inside 30 min window is blocked.
      expect(
          c.mayShowProcessingInterstitial(
              now: t0.add(const Duration(minutes: 20))),
          isFalse);
      // Once the oldest ages past 30 min, another slot opens.
      expect(
          c.mayShowProcessingInterstitial(
              now: t0.add(const Duration(minutes: 31))),
          isTrue);
    });

    test('App Open enforces first-launch, 5m bg, 1h cap, and Intent suppress',
        () {
      final c = AdMobController();
      final bg = DateTime(2026, 12, 23, 10, 0);
      final resumeOk = bg.add(const Duration(minutes: 5));

      // First launch never shows App Open.
      expect(
          c.mayShowAppOpen(
              now: resumeOk, backgroundedAt: bg, firstLaunch: true),
          isFalse);
      // Under 5 min in background is skipped.
      expect(
          c.mayShowAppOpen(
              now: bg.add(const Duration(minutes: 4)),
              backgroundedAt: bg,
              firstLaunch: false),
          isFalse);
      // Suppress flag swallows exactly one return (e.g. from camera/picker).
      c.suppressNextAppOpen();
      expect(
          c.mayShowAppOpen(
              now: resumeOk, backgroundedAt: bg, firstLaunch: false),
          isFalse);
      // Next eligible resume succeeds.
      expect(
          c.mayShowAppOpen(
              now: resumeOk, backgroundedAt: bg, firstLaunch: false),
          isTrue);
      c.appOpenShown(now: resumeOk);
      // Blocked for 1 hour.
      expect(
          c.mayShowAppOpen(
              now: resumeOk.add(const Duration(minutes: 59)),
              backgroundedAt: resumeOk.add(const Duration(minutes: 50)),
              firstLaunch: false),
          isFalse);
      expect(
          c.mayShowAppOpen(
              now: resumeOk.add(const Duration(hours: 1)),
              backgroundedAt: resumeOk.add(const Duration(minutes: 50)),
              firstLaunch: false),
          isTrue);
    });

    test('collapsible banners cap at 5 min independently per placement', () {
      final c = AdMobController();
      final t0 = DateTime(2026, 12, 23, 10, 0);
      expect(c.mayExpandCollapsible('tools_bottom', now: t0), isTrue);
      expect(c.mayExpandCollapsible('portal_bottom', now: t0), isTrue);
      c.markCollapsibleExpanded('tools_bottom', now: t0);
      expect(
          c.mayExpandCollapsible('tools_bottom',
              now: t0.add(const Duration(minutes: 4))),
          isFalse);
      expect(
          c.mayExpandCollapsible('portal_bottom',
              now: t0.add(const Duration(minutes: 4))),
          isTrue);
      expect(
          c.mayExpandCollapsible('tools_bottom',
              now: t0.add(const Duration(minutes: 5))),
          isTrue);
    });

    test('new optional units use official Google test IDs outside prod', () {
      expect(AdMobController.appOpenAdUnitId,
          'ca-app-pub-3940256099942544/9257395921');
      expect(AdMobController.nativeAdUnitId,
          'ca-app-pub-3940256099942544/2247696110');
      expect(AdMobController.rewardedInterstitialAdUnitId,
          'ca-app-pub-3940256099942544/5354046379');
    });
  });

  group('AllowanceNotifier bonus free uses', () {
    test('grantBonus increases left and round-trips through JSON', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final n = container.read(allowanceProvider.notifier);
      expect(n.left, 3);
      n.useOne();
      n.useOne();
      n.useOne();
      expect(n.left, 0);
      n.grantBonus(1);
      expect(n.left, 1);

      final saved = AllowanceNotifier.toJson(container.read(allowanceProvider));
      expect(saved['free_uses_bonus'], 1);

      final restored = ProviderContainer();
      addTearDown(restored.dispose);
      restored.read(allowanceProvider.notifier).restore(saved);
      expect(restored.read(allowanceProvider.notifier).left, 1);
    });
  });

  group('Flagship UI Polish', () {
    test('ToolEntry smart search aliases match real user phrases', () {
      final redact = pdfTools.firstWhere((t) => t.title == 'Redact PDF');
      expect(redact.matches('aadhaar'), isTrue);
      final resize =
          photoTools.firstWhere((t) => t.title == 'Resize photo to KB');
      expect(resize.matches('50kb'), isTrue);
      final convert =
          photoTools.firstWhere((t) => t.title == 'Convert & resize images');
      expect(convert.matches('iphone'), isTrue);
    });

    testWidgets(
        'HomeScreen renders header status pill, semantic tools, & dark mode cleanly',
        (tester) async {
      final repo = DocumentRepository();
      repo.seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            documentRepositoryProvider.overrideWithValue(repo),
            adServiceProvider.overrideWithValue(NoAdService()),
            settingsRestoredProvider.overrideWith((ref) => true),
          ],
          child: MaterialApp(
            theme:
                buildAppTheme(highContrast: false, brightness: Brightness.dark),
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 free'), findsOneWidget);
      expect(find.text('Your files never leave your phone'), findsOneWidget);
      expect(find.text('Specs'), findsOneWidget);
      expect(find.text('PRO'), findsNWidgets(2));
    });

    testWidgets('ToolsScreen category filter chips filter cleanly',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adServiceProvider.overrideWithValue(NoAdService()),
            isProProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: const ToolsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Photos'));
      await tester.pumpAndSettle();
      expect(find.text('Passport & visa photo'), findsOneWidget);
      expect(find.text('Merge PDFs'), findsNothing);
    });

    testWidgets('ProScreen shows visual 3-step trial timeline for P7D plan',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            billingServiceProvider.overrideWithValue(_FakeTrialBilling()),
            adServiceProvider.overrideWithValue(NoAdService()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: const ProScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('How your free trial works'), findsOneWidget);
      expect(find.text('Today — Free'), findsOneWidget);
      expect(find.text('Day 5 — Easy to cancel'), findsOneWidget);
    });

    testWidgets(
        'NextStepStrip chains PDF and Image outputs while skipping current tool',
        (tester) async {
      final dummy = Uint8List.fromList([1, 2, 3, 4]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [isProProvider.overrideWithValue(false)],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: Scaffold(
              body: NextStepStrip(
                currentTitle: 'Merge PDFs',
                outputs: [ToolOutput('merged.pdf', dummy, 'application/pdf')],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continue with this file'), findsOneWidget);
      expect(find.text('Compress PDF'), findsOneWidget);
      expect(find.text('Fill & sign'), findsOneWidget);
      expect(find.text('Extract text'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [isProProvider.overrideWithValue(false)],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: Scaffold(
              body: NextStepStrip(
                currentTitle: 'Resize photo',
                outputs: [ToolOutput('photo.jpg', dummy, 'image/jpeg')],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Make PDF'), findsOneWidget);
      expect(find.text('Resize to KB'), findsNothing);
      expect(find.text('Passport photo'), findsOneWidget);
      expect(find.text('Remove bg'), findsOneWidget);
    });

    testWidgets(
        'VerificationReportScreen shows Up next slot for multi-slot portal',
        (tester) async {
      final repo = DocumentRepository();
      repo.seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
      final photo =
          repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
      final bytes = Uint8List.fromList(
          img.encodeJpg(img.Image(width: 413, height: 531), quality: 90));
      final res = ShrinkResult(
        outputBytes: bytes,
        appliedQuality: 90,
        paddedBytesCount: 0,
        width: 413,
        height: 531,
        dpi: 200,
        durationMs: 10,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            documentRepositoryProvider.overrideWithValue(repo),
            adServiceProvider.overrideWithValue(NoAdService()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: VerificationReportScreen(preset: photo, result: res),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Up next for ${photo.portalName}'),
          findsOneWidget);
      expect(find.text('Continue with this file'), findsOneWidget);
    });
  });
}
