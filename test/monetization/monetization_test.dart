import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/billing/billing_service.dart';
import 'package:document_shrinking/core/billing/pro_controller.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/allowance.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/monetization/job_decision.dart';
import 'package:document_shrinking/core/monetization/tool_tier.dart';
import 'package:document_shrinking/core/pdf/pdf_tools.dart';
import 'package:document_shrinking/features/pro/job_gate.dart';
import 'package:document_shrinking/features/pro/pro_screen.dart';
import 'package:document_shrinking/features/pro/processing_screen.dart';
import 'package:document_shrinking/features/tools/merge_pdf_screen.dart';
import 'package:document_shrinking/features/tools/organize_pdf_screen.dart';
import 'package:document_shrinking/features/tools/tool_output_screen.dart';
import 'package:document_shrinking/features/tools/widgets/tool_common.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

import '../helpers/pump.dart';

/// An ad service whose full-screen ad "plays" for [interstitialLength].
class FakeAds implements AdService {
  bool hasInterstitial;
  Duration interstitialLength;
  RewardOutcome outcome;
  bool loaded;
  int interstitials = 0;
  int rewarded = 0;
  int initializeCalls = 0;
  bool enabled = true;

  FakeAds({
    this.hasInterstitial = true,
    this.interstitialLength = const Duration(seconds: 2),
    this.outcome = RewardOutcome.earned,
    this.loaded = false,
  });

  @override
  Future<void> initialize() async => initializeCalls++;
  @override
  bool get canShowAds => loaded;
  @override
  final ValueNotifier<bool> ready = ValueNotifier(false);
  @override
  String get bannerUnitId => '';
  @override
  String get nativeUnitId => '';
  @override
  Future<RewardOutcome> showRewarded() async {
    rewarded++;
    return outcome;
  }

  @override
  Future<RewardOutcome> showRewardedInterstitial() async => outcome;

  @override
  Future<bool> showProcessingInterstitial() async {
    if (!hasInterstitial) return false;
    interstitials++;
    await Future<void>.delayed(interstitialLength);
    return true;
  }

  @override
  Future<bool> showAppOpenIfAllowed({
    required DateTime? backgroundedAt,
    required bool firstLaunch,
  }) async =>
      false;

  @override
  void suppressNextAppOpen() {}

  @override
  void clearAppOpenSuppression() {}

  @override
  bool shouldRequestCollapsible(String placementKey) => false;

  @override
  void markCollapsibleExpanded(String placementKey) {}

  @override
  void setEnabled(bool on) => enabled = on;
  @override
  Future<bool> privacyOptionsRequired() async => false;
  @override
  Future<void> showPrivacyOptions() async {}
  @override
  void dispose() {}
}

final _now = DateTime(2026, 11, 27, 10);

/// A stand-in tool: "Run" goes through [JobGate] exactly like a real tool.
class _Harness extends StatefulWidget {
  final ToolId tool;
  final String Function() inputKey;
  final bool Function() fail;

  const _Harness({
    required this.tool,
    required this.inputKey,
    required this.fail,
  });

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  Future<void> _run() async {
    final pass = await JobGate.start(
      context,
      tool: widget.tool,
      inputKey: widget.inputKey(),
      title: 'Working',
      firstStage: 'Step 1',
      fileLabel: 'file.pdf',
    );
    if (pass == null) return;
    try {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (widget.fail()) throw Exception('boom');
      if (!mounted) return;
      await pass.deliver(
          context, (_) => const Scaffold(body: Center(child: Text('RESULT'))));
    } catch (_) {
      if (mounted) showToolSnack(context, 'Failed: boom', error: true);
    } finally {
      pass.end();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: FilledButton(onPressed: _run, child: const Text('Run')),
        ),
      );
}

void main() {
  // ------------------------------------------------------------ pure rules
  group('decideJob', () {
    test('every combination', () {
      JobMode d(
              {bool pro = false,
              ToolTier tier = ToolTier.free,
              bool paid = false,
              int left = 0,
              bool online = true}) =>
          decideJob(
              isPro: pro,
              tier: tier,
              alreadyPaid: paid,
              freeUsesLeft: left,
              online: online);
      // Pro and already-paid files never need an ad, online or not.
      for (final tier in ToolTier.values) {
        for (final online in [true, false]) {
          expect(d(pro: true, tier: tier, online: online), JobMode.plain);
          expect(d(paid: true, tier: tier, online: online), JobMode.plain);
        }
      }
      // Free tools: free uses first, then the ad while processing.
      expect(d(left: 3), JobMode.plain);
      expect(d(left: 3, online: false), JobMode.plain);
      expect(d(left: 0), JobMode.adWhileProcessing);
      expect(d(left: 0, online: false), JobMode.blockedOffline);
      // Premium tools: rewarded ad first, even with free uses left.
      expect(d(tier: ToolTier.premium, left: 10), JobMode.rewardedFirst);
      expect(d(tier: ToolTier.premium, online: false), JobMode.blockedOffline);
    });

    test('tool split matches the agreed plan', () {
      expect(ToolId.values.where((t) => t.isPremium).toSet(), {
        ToolId.removeBackground,
        ToolId.passportPhoto,
        ToolId.fillSign,
        ToolId.redact,
        ToolId.watermark,
        ToolId.unlock,
        ToolId.organise,
        ToolId.ocr,
      });
      expect(ToolId.straighten.isPremium, isFalse);
      expect(ToolId.studio.isPremium, isFalse);
    });
  });

  group('Monthly allowance', () {
    ProviderContainer at(DateTime Function() clock) =>
        ProviderContainer(overrides: [clockProvider.overrideWithValue(clock)]);

    test('3 a month, shared, and reads never change state', () {
      var now = _now;
      final c = at(() => now);
      addTearDown(c.dispose);
      final n = c.read(allowanceProvider.notifier);
      expect(n.limit, 3);
      expect(n.left, 3);
      final before = c.read(allowanceProvider);
      expect(n.left, 3);
      expect(identical(c.read(allowanceProvider), before), isTrue);
      for (var i = 0; i < 3; i++) {
        n.useOne();
      }
      expect(n.left, 0);
      expect(c.read(freeUsesLeftProvider), 0);
      // A new month brings them back.
      now = DateTime(2026, 12, 1, 0, 1);
      expect(n.left, 3);
      c.invalidate(freeUsesLeftProvider); // the app does this on resume
      expect(c.read(freeUsesLeftProvider), 3);
    });

    test('setting the clock back does not bring uses back', () {
      var now = DateTime(2026, 12, 2);
      final c = at(() => now);
      addTearDown(c.dispose);
      final n = c.read(allowanceProvider.notifier);
      for (var i = 0; i < 3; i++) {
        n.useOne();
      }
      now = DateTime(2026, 11, 20); // back into last month
      expect(n.left, 0);
    });

    test('restore keeps the saved count; the notice shows once a month', () {
      final c = at(() => _now);
      addTearDown(c.dispose);
      final n = c.read(allowanceProvider.notifier);
      n.useOne(); // a use before the file was read
      n.restore({
        'free_uses_month': '2026-11',
        'free_uses_used': 2,
        'free_uses_last_seen': DateTime(2026, 11, 26).toIso8601String(),
      });
      expect(n.left, 1);
      expect(n.takeUsedUpNotice(), isFalse, reason: 'one use still left');
      n.useOne();
      expect(n.takeUsedUpNotice(), isTrue);
      expect(n.takeUsedUpNotice(), isFalse);
      final saved = AllowanceNotifier.toJson(c.read(allowanceProvider));
      expect(saved['free_uses_used'], 3);
      expect(saved['free_uses_notice_month'], '2026-11');
    });
  });

  group('Pro status', () {
    test('trusted offline for 14 days after Google Play confirmed it', () {
      final v = DateTime(2026, 11, 1);
      final s = ProStatus(active: true, plan: 'monthly', verifiedAt: v);
      expect(EntitlementNotifier.isProAt(s, v.add(const Duration(days: 13))),
          isTrue);
      expect(EntitlementNotifier.isProAt(s, v.add(const Duration(days: 15))),
          isFalse);
      expect(EntitlementNotifier.isProAt(s, DateTime(2026, 10, 1)), isFalse,
          reason: 'clock set far back');
      expect(EntitlementNotifier.isProAt(ProStatus.none, v), isFalse);
    });

    test('restored from settings and confirmed by Google Play', () async {
      final billing = FakeBillingService(active: false);
      final c = ProviderContainer(overrides: [
        clockProvider.overrideWithValue(() => _now),
        billingServiceProvider.overrideWithValue(billing),
      ]);
      addTearDown(c.dispose);
      c.read(entitlementProvider.notifier).restore({
        'pro_active': true,
        'pro_plan': 'yearly',
        'pro_verified_at': DateTime(2026, 11, 20).toIso8601String(),
      });
      expect(c.read(isProProvider), isTrue);
      // Google Play says it lapsed.
      await c.read(proControllerProvider).refresh();
      expect(c.read(isProProvider), isFalse);
      // No answer (offline) keeps the cached status.
      billing.active = null;
      c.read(entitlementProvider.notifier).confirmed(active: true);
      await c.read(proControllerProvider).refresh();
      expect(c.read(isProProvider), isTrue);
      // A finished purchase turns Pro on; a pending one does not.
      billing.active = false;
      await c.read(proControllerProvider).refresh();
      c.read(proControllerProvider).start();
      billing.emit(const PurchaseUpdate(PurchaseState.pending));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(isProProvider), isFalse);
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(isProProvider), isTrue);
    });

    test('duplicate active updates preserve the purchased plan id', () async {
      final billing = FakeBillingService(available: demoPlans);
      final c = ProviderContainer(overrides: [
        clockProvider.overrideWithValue(() => _now),
        billingServiceProvider.overrideWithValue(billing),
      ]);
      addTearDown(c.dispose);
      final ctrl = c.read(proControllerProvider)..listen();
      expect(await ctrl.buy(demoPlans.first), isTrue);
      // Simulates listener + purchase() both emitting active back-to-back.
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await Future<void>.delayed(Duration.zero);
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(isProProvider), isTrue);
      expect(c.read(entitlementProvider).plan, 'yearly');
    });
  });

  test('JobKey is stable and differs per input', () {
    final a = Uint8List.fromList(List.generate(1000, (i) => i % 251));
    final b = Uint8List.fromList(List.generate(1000, (i) => (i + 1) % 251));
    final big = Uint8List(3 * 1024 * 1024)..[2 * 1024 * 1024] = 1;
    expect(JobKey.of([a]), JobKey.of([Uint8List.fromList(a)]));
    expect(JobKey.of([a]), isNot(JobKey.of([b])));
    expect(JobKey.of([a, b]), isNot(JobKey.of([b, a])));
    expect(JobKey.of([a], extra: 'x'), isNot(JobKey.of([a], extra: 'y')));
    expect(JobKey.of([big]), JobKey.of([Uint8List.fromList(big)]));
  });

  test('cooldown also starts after a rewarded ad', () {
    final caps = AdMobController();
    caps.interstitialShown(now: _now);
    expect(
        caps.mayShowProcessingInterstitial(
            now: _now.add(const Duration(seconds: 10))),
        isFalse);
  });

  // ------------------------------------------------- processing controller
  group('Processing timing', () {
    testWidgets('full-screen ad: result waits for it to close and for 5 s',
        (t) async {
      final c = ProcessingController(
          ads: FakeAds(interstitialLength: const Duration(seconds: 2)),
          firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 2, milliseconds: 100));
      expect(ok, isNull, reason: 'ad closed, but 5 s not over');
      await t.pump(const Duration(seconds: 3));
      expect(ok, isTrue);
      c.dispose();
    });

    testWidgets('a long ad is not cut short and adds no extra wait', (t) async {
      final c = ProcessingController(
          ads: FakeAds(interstitialLength: const Duration(seconds: 15)),
          firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 14));
      expect(ok, isNull);
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      expect(ok, isTrue);
      c.dispose();
    });

    testWidgets('no ad at all: result right away', (t) async {
      final c = ProcessingController(
          ads: FakeAds(hasInterstitial: false), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump();
      expect(ok, isTrue);
      c.dispose();
    });

    testWidgets('banner on screen: the 5 s minimum applies', (t) async {
      final c = ProcessingController(
          ads: FakeAds(hasInterstitial: false, loaded: true), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.bannerShown();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 4));
      expect(ok, isNull);
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      expect(ok, isTrue);
      c.dispose();
    });

    testWidgets('no full-screen ad: waits up to 5 s for the banner', (t) async {
      // For example inside the 90 s cooldown: ads work, but no interstitial.
      final c = ProcessingController(
          ads: FakeAds(hasInterstitial: false, loaded: true), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 4, milliseconds: 900));
      expect(ok, isNull, reason: 'still waiting for the banner');
      await t.pump(const Duration(milliseconds: 200));
      expect(ok, isTrue, reason: 'banner never came: result without an ad');
      c.dispose();
    });

    testWidgets('banner arrives during the wait: shown until 5 s are up',
        (t) async {
      final c = ProcessingController(
          ads: FakeAds(hasInterstitial: false, loaded: true), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 2));
      c.bannerShown();
      await t.pump(const Duration(seconds: 2));
      expect(ok, isNull);
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      expect(ok, isTrue);
      c.dispose();
    });

    testWidgets('cancel during the banner wait: no result', (t) async {
      final c = ProcessingController(
          ads: FakeAds(hasInterstitial: false, loaded: true), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(seconds: 1));
      c.cancel();
      await t.pump();
      expect(ok, isFalse);
      c.dispose();
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('cancel: no result', (t) async {
      final c = ProcessingController(ads: FakeAds(), firstStage: 'x');
      bool? ok;
      c.attemptInterstitial();
      c.ready().then((v) => ok = v);
      await t.pump(const Duration(milliseconds: 500));
      c.cancel();
      await t.pump();
      expect(ok, isFalse);
      await t.pump(const Duration(seconds: 3));
      c.dispose();
    });
  });

  // ----------------------------------------------------- gate, end to end
  group('Job gate', () {
    late FakeAds ads;
    late ProviderContainer container;
    var online = true;
    var fail = false;
    var key = 'a';

    Future<void> pumpHarness(WidgetTester t,
        {ToolId tool = ToolId.merge,
        bool pro = false,
        BillingService? billing}) async {
      container = ProviderContainer(overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => online),
        clockProvider.overrideWithValue(() => _now),
        if (pro) isProProvider.overrideWithValue(true),
        if (billing != null) billingServiceProvider.overrideWithValue(billing),
      ]);
      addTearDown(container.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: _Harness(tool: tool, inputKey: () => key, fail: () => fail),
        ),
      ));
    }

    void useAll() => container.read(allowanceProvider.notifier).restore({
          'free_uses_month': '2026-11',
          'free_uses_used': 3,
          'free_uses_last_seen': _now.toIso8601String(),
          'free_uses_notice_month': '2026-11',
        });

    int left() => container.read(freeUsesLeftProvider);

    Future<void> back(WidgetTester t) async {
      Navigator.of(t.element(find.text('RESULT'))).pop();
      await t.pumpAndSettle();
    }

    final adText = find.textContaining('A short ad plays while your file');

    setUp(() {
      ads = FakeAds();
      online = true;
      fail = false;
      key = 'a';
    });

    testWidgets('free uses: 3 files with no ad, each counted once', (t) async {
      await pumpHarness(t);
      for (var i = 0; i < 3; i++) {
        key = 'file$i';
        await t.tap(find.text('Run'));
        await t.pump(const Duration(seconds: 1, milliseconds: 10));
        await t.pumpAndSettle();
        expect(adText, findsNothing);
        expect(find.text('RESULT'), findsOneWidget);
        await back(t);
      }
      expect(left(), 0);
      // The same file again is free.
      key = 'file1';
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.interstitials, 0);
    });

    final usedUpBanner =
        find.text('You\'ve used your 3 free uses for November');

    void usedUpNoNoticeYet() =>
        container.read(allowanceProvider.notifier).restore({
          'free_uses_month': '2026-11',
          'free_uses_used': 3,
          'free_uses_last_seen': _now.toIso8601String(),
        });

    testWidgets('used up: Pro screen once, then the ad plays before the result',
        (t) async {
      await pumpHarness(t);
      usedUpNoNoticeYet();
      key = 'fourth';
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      expect(usedUpBanner, findsOneWidget);
      await t.tap(find.text('Continue with a short ad'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400)); // slide in
      expect(adText, findsOneWidget);
      expect(find.text('file.pdf'), findsOneWidget,
          reason: 'the screen shows the user\'s file, not just an animation');
      // Ad starts 300 ms after the screen is in, plays 2 s; work takes 1 s.
      await t.pump(const Duration(seconds: 3));
      expect(ads.interstitials, 1);
      expect(find.text('RESULT'), findsNothing, reason: '5 s minimum');
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(adText, findsNothing);
      await back(t);

      // Same file again: already paid, no ad and no processing screen.
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.interstitials, 1);
      await back(t);

      // A new file: no second Pro screen this month.
      key = 'twelfth';
      ads.hasInterstitial = false; // no ad available
      await t.tap(find.text('Run'));
      await t.pump();
      expect(usedUpBanner, findsNothing);
      await t.pump(const Duration(milliseconds: 400));
      expect(adText, findsOneWidget);
      // No ad: the result comes as soon as the work is done (1 s).
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
    });

    testWidgets('used up: back from the Pro screen runs nothing', (t) async {
      await pumpHarness(t);
      usedUpNoNoticeYet();
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      expect(usedUpBanner, findsOneWidget);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      expect(find.text('Run'), findsOneWidget);
      expect(adText, findsNothing);
      expect(find.text('RESULT'), findsNothing);
      expect(ads.interstitials, 0);
    });

    testWidgets('used up: buying Pro there makes the file with no ad',
        (t) async {
      final billing = FakeBillingService(available: demoPlans);
      await pumpHarness(t, billing: billing);
      usedUpNoNoticeYet();
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start 7-day free trial'));
      await t.pump();
      expect(billing.bought.single.basePlanId, 'yearly');
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await t.pump();
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(adText, findsNothing);
      expect(ads.interstitials, 0);
      expect(container.read(isProProvider), isTrue);
    });

    testWidgets('cancel on the processing screen shows no result', (t) async {
      await pumpHarness(t);
      useAll();
      ads.hasInterstitial = false;
      key = 'c';
      await t.tap(find.text('Run'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Cancel'));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(adText, findsNothing);
      expect(find.text('RESULT'), findsNothing);
      expect(find.text('Run'), findsOneWidget);
      // Nothing was paid for this file: the next run shows the screen again.
      await t.tap(find.text('Run'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(adText, findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
    });

    testWidgets('a failed job closes the processing screen and says why',
        (t) async {
      await pumpHarness(t);
      useAll();
      ads.hasInterstitial = false;
      fail = true;
      await t.tap(find.text('Run'));
      await t.pump();
      await t.pump(const Duration(seconds: 1, milliseconds: 100));
      await t.pumpAndSettle();
      expect(adText, findsNothing);
      expect(find.text('Failed: boom'), findsOneWidget);
      expect(find.text('RESULT'), findsNothing);
    });

    testWidgets('used up and offline: asks to go online, nothing runs',
        (t) async {
      await pumpHarness(t);
      useAll();
      online = false;
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      expect(find.text('You are offline'), findsOneWidget);
      expect(find.textContaining('Your free uses for this month are used'),
          findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(adText, findsNothing);
      expect(find.text('RESULT'), findsNothing);
    });

    testWidgets('free uses left work offline', (t) async {
      await pumpHarness(t);
      online = false;
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(left(), 2);
    });

    testWidgets('premium tool: one rewarded ad first, then free re-runs',
        (t) async {
      await pumpHarness(t, tool: ToolId.unlock);
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      expect(find.text('Watch a short ad to unlock this PDF'), findsOneWidget);
      expect(find.text('Get SnapSpec Pro'), findsOneWidget);
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(ads.rewarded, 0);
      expect(find.text('RESULT'), findsNothing);

      // Closed early: still locked.
      ads.outcome = RewardOutcome.skipped;
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      await t.tap(find.text('Watch ad'));
      await t.pumpAndSettle();
      expect(find.text('Watch the ad to the end to use this tool.'),
          findsOneWidget);
      expect(find.text('RESULT'), findsNothing);

      ads.outcome = RewardOutcome.earned;
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      await t.tap(find.text('Watch ad'));
      await t.pump();
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(adText, findsNothing, reason: 'no second ad on top');
      expect(ads.interstitials, 0);
      expect(left(), 3, reason: 'premium tools do not use free uses');
      await back(t);

      // Same file again (a wrong password, say): no new ad.
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.rewarded, 2);
    });

    testWidgets('premium tool: "Get SnapSpec Pro" opens the Pro screen',
        (t) async {
      final billing = FakeBillingService(available: demoPlans);
      await pumpHarness(t, tool: ToolId.redact, billing: billing);
      Future<void> openPro() async {
        await t.tap(find.text('Run'));
        await t.pumpAndSettle();
        await t.tap(find.text('Get SnapSpec Pro'));
        await t.pumpAndSettle();
        expect(find.text('This is a premium tool'), findsOneWidget);
      }

      // Back: nothing runs.
      key = 'p1';
      await openPro();
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsNothing);
      expect(ads.rewarded, 0);

      // "Watch a short ad instead": the rewarded ad, then the file.
      await openPro();
      await t.tap(find.text('Watch a short ad instead'));
      await t.pump();
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.rewarded, 1);
      await back(t);

      // Buying Pro there: the file is made with no ad.
      key = 'p2';
      await openPro();
      await t.tap(find.text('Start 7-day free trial'));
      await t.pump();
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await t.pump();
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.rewarded, 1);
    });

    testWidgets('premium tool offline: asks to go online', (t) async {
      await pumpHarness(t, tool: ToolId.removeBackground);
      online = false;
      await t.tap(find.text('Run'));
      await t.pumpAndSettle();
      expect(find.textContaining('Premium tools are free with one short ad'),
          findsOneWidget);
      expect(ads.rewarded, 0);
    });

    testWidgets('Pro: no ads, no sheets, no limit, works offline', (t) async {
      await pumpHarness(t, pro: true);
      useAll();
      online = false;
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.interstitials + ads.rewarded, 0);
      await back(t);
      await pumpHarness(t, tool: ToolId.redact, pro: true);
      await t.tap(find.text('Run'));
      await t.pump(const Duration(seconds: 1, milliseconds: 10));
      await t.pumpAndSettle();
      expect(find.text('RESULT'), findsOneWidget);
      expect(ads.rewarded, 0);
    });
  });

  // ------------------------------------------------------------ Pro screen
  group('Pro screen', () {
    Future<FakeBillingService> pumpPro(WidgetTester t,
        {List<ProPlan> plans = demoPlans,
        bool pro = false,
        ProReason? reason}) async {
      t.view.physicalSize = const Size(1080, 9000);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final billing = FakeBillingService(available: plans);
      await t.pumpWidget(ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          billingServiceProvider.overrideWithValue(billing),
          adServiceProvider.overrideWithValue(NoAdService()),
          clockProvider.overrideWithValue(() => _now),
          if (pro) isProProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: ProScreen(reason: reason)),
      ));
      await t.pumpAndSettle();
      return billing;
    }

    testWidgets('yearly is the hero: pre-selected, badge, per-month, trial',
        (t) async {
      final billing = await pumpPro(t);
      // Benefits and the comparison with the free plan.
      for (final s in [
        'No ads',
        'Every premium tool',
        'No monthly limit',
        'Works offline',
        'Unlimited',
        '3 a month',
      ]) {
        expect(find.text(s), findsWidgets, reason: s);
      }
      // Yearly first and selected.
      expect(t.getTopLeft(find.text('Yearly')).dy,
          lessThan(t.getTopLeft(find.text('Monthly')).dy));
      expect(find.text('Best value — save 41%'), findsOneWidget);
      expect(find.text('₹699 / year'), findsOneWidget);
      expect(find.text('only ₹58/month'), findsOneWidget);
      expect(find.text('7-day free trial'), findsOneWidget);
      expect(find.text('₹99 / month'), findsOneWidget);
      // The required wording next to the button, with the trial end date.
      expect(find.text('Start 7-day free trial'), findsOneWidget);
      expect(
          find.text('Free for 7 days, then ₹699/year from 4 Dec 2026. Renews '
              'every year until you cancel. Cancel anytime in Google Play '
              'before 4 Dec 2026 and you won\'t be charged.'),
          findsOneWidget);
      for (final s in ['Restore purchases', 'Terms', 'Privacy policy']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('Continue with a short ad'), findsNothing,
          reason: 'only when opened because the free uses ran out');

      // Monthly: plain price and renewal wording.
      await t.tap(find.text('Monthly'));
      await t.pump();
      expect(billing.bought, isEmpty, reason: 'choosing is not buying');
      expect(find.text('Get Monthly for ₹99'), findsOneWidget);
      expect(
          find.text('₹99 a month, charged today. Renews every month until you '
              'cancel. Cancel anytime in Google Play.'),
          findsOneWidget);
      await t.tap(find.text('Get Monthly for ₹99'));
      await t.pump();
      expect(billing.bought.single.basePlanId, 'monthly');
    });

    testWidgets('US prices, no trial: 44% badge and a plain yearly button',
        (t) async {
      final billing = await pumpPro(t, plans: const [
        ProPlan(
            basePlanId: 'monthly',
            price: r'$2.99',
            priceMicros: 2990000,
            currencyCode: 'USD',
            period: 'P1M',
            autoRenews: true),
        ProPlan(
            basePlanId: 'yearly',
            price: r'$19.99',
            priceMicros: 19990000,
            currencyCode: 'USD',
            period: 'P1Y',
            autoRenews: true),
      ]);
      expect(find.text('Best value — save 44%'), findsOneWidget);
      expect(find.text(r'only $1.67/month'), findsOneWidget);
      expect(find.textContaining('free trial'), findsNothing);
      await t.tap(find.text(r'Get Yearly for $19.99'));
      await t.pump();
      expect(billing.bought.single.basePlanId, 'yearly');
      expect(
          find.text(r'$19.99 a year, charged today. Renews every year until '
              'you cancel. Cancel anytime in Google Play.'),
          findsOneWidget);
    });

    testWidgets('a plan marked remotely is the one pre-selected', (t) async {
      await pumpPro(t, plans: [
        demoPlans[0],
        const ProPlan(
            basePlanId: 'monthly',
            price: '₹99.00',
            priceMicros: 99000000,
            currencyCode: 'INR',
            period: 'P1M',
            autoRenews: true,
            highlight: true),
      ]);
      expect(t.getTopLeft(find.text('Monthly')).dy,
          lessThan(t.getTopLeft(find.text('Yearly')).dy));
      expect(find.text('Get Monthly for ₹99'), findsOneWidget);
      expect(find.text('Best value'), findsOneWidget);
    });

    testWidgets('nothing on sale: says why, still offers restore', (t) async {
      await pumpPro(t, plans: const []);
      expect(find.textContaining('can\'t be bought right now'), findsOneWidget);
      expect(find.text('Restore purchases'), findsOneWidget);
      expect(find.textContaining('free trial'), findsNothing);
    });

    testWidgets('already Pro: thanks and a manage link, nothing to buy',
        (t) async {
      await pumpPro(t, pro: true);
      expect(find.text('You have SnapSpec Pro. Thank you!'), findsOneWidget);
      expect(find.text('Manage or cancel in Google Play'), findsOneWidget);
      expect(find.text('Choose your plan'), findsNothing);
      expect(find.text('Start 7-day free trial'), findsNothing);
    });

    testWidgets(
        'pending payment clears the loading spinner so the user is not trapped',
        (t) async {
      final billing = await pumpPro(t);
      await t.tap(find.text('Start 7-day free trial'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      billing.emit(const PurchaseUpdate(PurchaseState.pending));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Start 7-day free trial'), findsOneWidget);
      expect(
        find.textContaining('Waiting for Google Play to confirm your payment'),
        findsOneWidget,
      );
      final restoreBtn = t.widget<TextButton>(
          find.widgetWithText(TextButton, 'Restore purchases'));
      expect(restoreBtn.onPressed, isNotNull);
    });

    testWidgets(
        'duplicate active events pop ProScreen only once and preserve plan',
        (t) async {
      t.view.physicalSize = const Size(1080, 9000);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final billing = FakeBillingService(available: demoPlans);
      final container = ProviderContainer(overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        billingServiceProvider.overrideWithValue(billing),
        adServiceProvider.overrideWithValue(NoAdService()),
        clockProvider.overrideWithValue(() => _now),
      ]);
      addTearDown(container.dispose);

      ProOutcome? outcome;
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: FilledButton(
                  onPressed: () async {
                    outcome = await ProScreen.open(
                      ctx,
                      reason: ProReason.premiumTool,
                    );
                  },
                  child: const Text('CALLER_SCREEN'),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('CALLER_SCREEN'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start 7-day free trial'));
      await t.pump();

      // Emit active twice before the route transition completes.
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await t.pump();
      billing.emit(const PurchaseUpdate(PurchaseState.active));
      await t.pumpAndSettle();

      expect(outcome, ProOutcome.becamePro);
      expect(find.text('CALLER_SCREEN'), findsOneWidget);
      expect(container.read(entitlementProvider).plan, 'yearly');
    });
  });

  // ------------------------------------------- real tool screens, not Pro
  group('Real tools', () {
    setUpAll(() async {
      PdfTools.initializer = pdfrxInitialize;
      await PdfTools.ensureInitialized();
    });

    Future<Uint8List> textPdf(String label, int pages) async {
      final d = pw.Document();
      for (var i = 0; i < pages; i++) {
        d.addPage(pw.Page(build: (_) => pw.Text('$label page ${i + 1}')));
      }
      return d.save();
    }

    Widget app(Widget home, FakeAds ads, ProviderContainer c) =>
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
              theme: buildAppTheme(highContrast: false), home: home),
        );

    ProviderContainer containerFor(FakeAds ads) {
      final c = ProviderContainer(overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(ads),
        connectivityCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    testWidgets('Merge (free) uses one free use; the same files again do not',
        (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final ads = FakeAds();
      final c = containerFor(ads);
      final a = await textPdf('A', 1), b = await textPdf('B', 1);
      await t.pumpWidget(app(
          MergePdfScreen(
              initialFiles: [PickedFile(a, 'a.pdf'), PickedFile(b, 'b.pdf')]),
          ads,
          c));
      await pumpUntilFound(t, find.text('Merge 2 PDFs'));
      await t.tap(find.text('Merge 2 PDFs'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      expect(find.byType(ToolOutputScreen), findsOneWidget);
      expect(c.read(freeUsesLeftProvider), 2);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Merge 2 PDFs'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      expect(c.read(freeUsesLeftProvider), 2);
      expect(ads.interstitials + ads.rewarded, 0);
    });

    testWidgets('Organise (premium) asks for the rewarded ad first', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final ads = FakeAds();
      final c = containerFor(ads);
      await t.pumpWidget(app(
          OrganizePdfScreen(
              initialFile: PickedFile(await textPdf('O', 2), 'o.pdf')),
          ads,
          c));
      await pumpUntilFound(t, find.text('2 of 2 pages kept'));
      await t.tap(find.byTooltip('Remove page 1'));
      await t.pump();
      await t.tap(find.text('Save PDF'));
      // The busy spinner never settles: pump for the sheet instead.
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Watch a short ad to save the reorganised PDF'),
          findsOneWidget);
      await t.tap(find.text('Watch ad'));
      await pumpUntilFound(t, find.byType(ToolOutputScreen),
          timeout: const Duration(seconds: 20));
      expect(find.byType(ToolOutputScreen), findsOneWidget);
      expect(ads.rewarded, 1);
      expect(c.read(freeUsesLeftProvider), 3);
      final out = t
          .widget<ToolOutputScreen>(find.byType(ToolOutputScreen))
          .outputs
          .single
          .bytes;
      final pages = (await t.runAsync(() async {
        final d = await PdfDocument.openData(out);
        final n = d.pages.length;
        await d.dispose();
        return n;
      }))!;
      expect(pages, 1);
    });
  });
}
