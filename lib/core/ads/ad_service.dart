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

  /// Shows the full-screen ad on the processing screen if one is loaded and
  /// the cooldown allows it. Resolves `true` when the ad has been shown and
  /// closed, `false` straight away when no ad was shown.
  Future<bool> showProcessingInterstitial();

  /// SnapSpec Pro turns ads off (`false`) and releases the loaded ones;
  /// `true` allows them again if Pro ends.
  void setEnabled(bool enabled);

  Future<bool> privacyOptionsRequired();
  Future<void> showPrivacyOptions();

  /// Releases loaded ads and listeners.
  void dispose();
}

/// Is the device actually online (DNS reaches Google's ad servers)?
typedef ConnectivityCheck = Future<bool> Function();

Future<bool> defaultConnectivityCheck() async {
  for (final host in const [
    'connectivitycheck.gstatic.com',
    'googleads.g.doubleclick.net',
  ]) {
    try {
      final r = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 4));
      if (r.isNotEmpty && r.first.rawAddress.isNotEmpty) return true;
    } catch (_) {
      // Try next host.
    }
  }
  return false;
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
  DateTime? _lastInitFailure;
  bool _disabled = false;
  bool _sdkStarted = false;
  RewardedAd? _rewarded;
  DateTime? _interstitialLoadedAt;
  InterstitialAd? _interstitial;

  @override
  bool get canShowAds => _ready;

  @override
  ValueListenable<bool> get ready => _readyNotifier;

  @override
  String get bannerUnitId => AdMobController.bannerAdUnitId;

  @override
  Future<void> initialize() {
    if (_disabled) return Future.value();
    if (_init != null) return _init!;
    final lastFail = _lastInitFailure;
    if (lastFail != null &&
        DateTime.now().difference(lastFail) < const Duration(seconds: 60)) {
      return Future.value();
    }
    return _init = _doInitialize();
  }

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

    if (!await ConsentInformation.instance.canRequestAds()) {
      _lastInitFailure = DateTime.now();
      _init = null;
      return;
    }
    _lastInitFailure = null;
    // Your own phones see real ads marked "Test Ad", so clicking them never
    // counts as invalid traffic (which can get an AdMob account banned).
    final testDevices = AdMobController.testDeviceIds;
    if (testDevices.isNotEmpty) {
      await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(testDeviceIds: testDevices));
    }
    await MobileAds.instance.initialize();
    _sdkStarted = true;
    if (_disabled) return;
    _readyNotifier.value = true;
    _loadRewarded();
    _loadInterstitial();
  }

  void _loadRewarded() {
    if (_disabled) return;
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
    if (_disabled) return;
    InterstitialAd.load(
      adUnitId: AdMobController.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitial = ad;
          _interstitialLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (_) => _interstitial = null,
      ),
    );
  }

  Future<RewardedAd?> _rewardedOrLoad() async {
    final pre = _rewarded;
    _rewarded = null;
    if (pre != null) return pre;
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
    if (_disabled) return RewardOutcome.unavailable;
    if (!_ready) await initialize();
    if (!_ready) return RewardOutcome.unavailable;
    final ad = await _rewardedOrLoad();
    if (ad == null) {
      _loadRewarded();
      return RewardOutcome.unavailable;
    }
    final done = Completer<RewardOutcome>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      // No interstitial right after a rewarded ad.
      onAdShowedFullScreenContent: (_) => _caps.interstitialShown(),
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
    try {
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      ad.dispose();
      _loadRewarded();
      return RewardOutcome.unavailable;
    }
    return done.future.timeout(const Duration(seconds: 90), onTimeout: () {
      ad.dispose();
      _loadRewarded();
      return earned ? RewardOutcome.earned : RewardOutcome.unavailable;
    });
  }

  @override
  Future<bool> showProcessingInterstitial() async {
    if (!_ready || _disabled || !_caps.mayShowProcessingInterstitial()) {
      return false;
    }
    var ad = _interstitial;
    _interstitial = null;
    // Loaded ads expire after an hour; a stale one is replaced, not shown.
    final loadedAt = _interstitialLoadedAt;
    if (ad != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) > const Duration(minutes: 55)) {
      ad.dispose();
      ad = null;
    }
    if (ad == null) {
      _loadInterstitial();
      return false;
    }
    final done = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _caps.interstitialShown(),
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete(true);
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete(false);
      },
    );
    try {
      await ad.show();
    } catch (_) {
      ad.dispose();
      _loadInterstitial();
      return false;
    }
    // A lost callback must never leave the processing screen waiting.
    return done.future.timeout(const Duration(seconds: 90), onTimeout: () {
      ad?.dispose();
      _loadInterstitial();
      return true;
    });
  }

  @override
  void setEnabled(bool enabled) {
    if (!enabled) {
      _disabled = true;
      _readyNotifier.value = false;
      _rewarded?.dispose();
      _rewarded = null;
      _interstitial?.dispose();
      _interstitial = null;
      return;
    }
    if (!_disabled) return;
    _disabled = false;
    if (_sdkStarted) {
      _readyNotifier.value = true;
      _loadRewarded();
      _loadInterstitial();
    } else {
      _init = null; // start from scratch on the next initialize()
    }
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
  int processingAdsRequested = 0;
  int initializeCalls = 0;
  bool enabled = true;

  NoAdService({this.outcome = RewardOutcome.earned});

  @override
  Future<void> initialize() async => initializeCalls++;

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
  Future<bool> showProcessingInterstitial() async {
    processingAdsRequested++;
    return false;
  }

  @override
  void setEnabled(bool on) => enabled = on;

  @override
  Future<bool> privacyOptionsRequired() async => false;

  @override
  Future<void> showPrivacyOptions() async {}

  bool disposed = false;

  @override
  void dispose() => disposed = true;
}
