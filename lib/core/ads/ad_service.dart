import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'admob_controller.dart';

/// Everything the UI needs from the ad network. Swapped for [NoAdService]
/// in tests so no platform plugin is touched.
abstract class AdService {
  /// Runs Google's consent flow (EEA/UK), starts the SDK and preloads ads.
  Future<void> initialize();

  /// True once consent allows ad requests and the SDK has started.
  bool get canShowAds;

  /// Notifies when [canShowAds] changes (ads start in the background, so
  /// banners appear as soon as the SDK is ready).
  ValueListenable<bool> get ready;

  String get bannerUnitId;

  /// Shows a rewarded ad. Resolves when the ad closes (or cannot load).
  Future<RewardOutcome> showRewarded();

  /// Call after a finished export; shows an interstitial only when the
  /// frequency cap allows it.
  Future<void> onExportCompleted();

  Future<bool> privacyOptionsRequired();
  Future<void> showPrivacyOptions();

  /// Releases loaded ads and listeners.
  void dispose();
}

/// Is the device actually online (DNS reaches Google's ad servers)?
typedef ConnectivityCheck = Future<bool> Function();

Future<bool> defaultConnectivityCheck() async {
  try {
    final r = await InternetAddress.lookup('googleads.g.doubleclick.net')
        .timeout(const Duration(seconds: 5));
    return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
  } catch (_) {
    return false;
  }
}

final connectivityCheckProvider =
    Provider<ConnectivityCheck>((ref) => defaultConnectivityCheck);

final adServiceProvider = Provider<AdService>((ref) {
  final service = GoogleAdService();
  ref.onDispose(service.dispose);
  return service;
});

class GoogleAdService implements AdService {
  final AdMobController _caps = AdMobController();
  final ValueNotifier<bool> _readyNotifier = ValueNotifier(false);
  bool get _ready => _readyNotifier.value;
  Future<void>? _init;
  RewardedAd? _rewarded;
  InterstitialAd? _interstitial;

  @override
  bool get canShowAds => _ready;

  @override
  ValueListenable<bool> get ready => _readyNotifier;

  @override
  String get bannerUnitId => AdMobController.bannerAdUnitId;

  @override
  Future<void> initialize() => _init ??= _doInitialize();

  Future<void> _doInitialize() async {
    final consentDone = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((_) {
          if (!consentDone.isCompleted) consentDone.complete();
        });
      },
      (_) {
        if (!consentDone.isCompleted) consentDone.complete();
      },
    );
    await consentDone.future
        .timeout(const Duration(seconds: 20), onTimeout: () {});

    if (!await ConsentInformation.instance.canRequestAds()) return;
    // Your own phones see real ads marked "Test Ad", so clicking them never
    // counts as invalid traffic (which can get an AdMob account banned).
    final testDevices = AdMobController.testDeviceIds;
    if (testDevices.isNotEmpty) {
      await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(testDeviceIds: testDevices));
    }
    await MobileAds.instance.initialize();
    _readyNotifier.value = true;
    _loadRewarded();
    _loadInterstitial();
  }

  void _loadRewarded() {
    RewardedAd.load(
      adUnitId: AdMobController.rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => _rewarded = ad,
        onAdFailedToLoad: (_) => _rewarded = null,
      ),
    );
  }

  void _loadInterstitial() {
    InterstitialAd.load(
      adUnitId: AdMobController.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) => _interstitial = ad,
        onAdFailedToLoad: (_) => _interstitial = null,
      ),
    );
  }

  Future<RewardedAd?> _rewardedOrLoad() async {
    if (_rewarded != null) return _rewarded;
    final c = Completer<RewardedAd?>();
    RewardedAd.load(
      adUnitId: AdMobController.rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => c.isCompleted ? ad.dispose() : c.complete(ad),
        onAdFailedToLoad: (_) => c.isCompleted ? null : c.complete(null),
      ),
    );
    return c.future
        .timeout(AdMobController.adLoadTimeout, onTimeout: () => null);
  }

  @override
  Future<RewardOutcome> showRewarded() async {
    if (!_ready) await initialize();
    if (!_ready) return RewardOutcome.unavailable;
    final ad = await _rewardedOrLoad();
    _rewarded = null;
    if (ad == null) {
      _loadRewarded();
      return RewardOutcome.unavailable;
    }
    final done = Completer<RewardOutcome>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _loadRewarded();
        if (!done.isCompleted) {
          done.complete(earned ? RewardOutcome.earned : RewardOutcome.skipped);
        }
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _loadRewarded();
        if (!done.isCompleted) done.complete(RewardOutcome.unavailable);
      },
    );
    await ad.show(onUserEarnedReward: (_, __) => earned = true);
    return done.future;
  }

  @override
  Future<void> onExportCompleted() async {
    if (!_ready || !_caps.shouldTriggerPostExportInterstitial()) return;
    final ad = _interstitial;
    _interstitial = null;
    if (ad == null) {
      _loadInterstitial();
      return;
    }
    final done = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete();
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete();
      },
    );
    await ad.show();
    return done.future;
  }

  @override
  Future<bool> privacyOptionsRequired() async {
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((_) {});
  }

  @override
  void dispose() {
    _rewarded?.dispose();
    _rewarded = null;
    _interstitial?.dispose();
    _interstitial = null;
    _readyNotifier.dispose();
  }
}

/// No ads at all (tests, previews). Rewarded always reports [outcome].
class NoAdService implements AdService {
  RewardOutcome outcome;
  int rewardedShown = 0;
  int exportsReported = 0;

  NoAdService({this.outcome = RewardOutcome.earned});

  @override
  Future<void> initialize() async {}

  @override
  bool get canShowAds => false;

  @override
  final ValueListenable<bool> ready = ValueNotifier(false);

  @override
  String get bannerUnitId => '';

  @override
  Future<RewardOutcome> showRewarded() async {
    rewardedShown++;
    return outcome;
  }

  @override
  Future<void> onExportCompleted() async => exportsReported++;

  @override
  Future<bool> privacyOptionsRequired() async => false;

  @override
  Future<void> showPrivacyOptions() async {}

  bool disposed = false;

  @override
  void dispose() => disposed = true;
}
