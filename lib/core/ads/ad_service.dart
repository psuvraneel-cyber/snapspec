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

  /// Empty string if Native Advanced is unconfigured in a prod build.
  String get nativeUnitId;

  /// Shows a rewarded video ad. Resolves when the ad closes (or cannot load).
  Future<RewardOutcome> showRewarded();

  /// Shows an opt-in rewarded interstitial ad (caller must display a clear
  /// intro prompt with decline option first per AdMob policy).
  Future<RewardOutcome> showRewardedInterstitial();

  /// Shows the full-screen ad on the processing screen if the cooldown and
  /// session cap allow it. Waits briefly for preload if empty.
  Future<bool> showProcessingInterstitial();

  /// Shows an App Open ad on warm resume when allowed by caps & suppression.
  Future<bool> showAppOpenIfAllowed({
    required DateTime? backgroundedAt,
    required bool firstLaunch,
  });

  /// Call right before opening camera, scanner, file/photo picker, share
  /// sheet, Play Billing, or browser so returning never triggers App Open.
  void suppressNextAppOpen();

  /// Clears any pending App Open suppression when a resume skips the App Open
  /// check (for example returning offline) so it never leaks to a later resume.
  void clearAppOpenSuppression();

  /// True if a collapsible bottom banner may expand on [placementKey].
  bool shouldRequestCollapsible(String placementKey);

  void markCollapsibleExpanded(String placementKey);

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
  bool _showingFullScreen = false;

  RewardedAd? _rewarded;
  RewardedInterstitialAd? _rewardedInterstitial;
  DateTime? _rewardedInterstitialLoadedAt;
  InterstitialAd? _interstitial;
  DateTime? _interstitialLoadedAt;
  AppOpenAd? _appOpen;
  DateTime? _appOpenLoadedAt;

  @override
  bool get canShowAds => _ready;

  @override
  ValueListenable<bool> get ready => _readyNotifier;

  @override
  String get bannerUnitId => AdMobController.bannerAdUnitId;

  @override
  String get nativeUnitId => AdMobController.nativeAdUnitId;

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
    final testDevices = AdMobController.testDeviceIds;
    if (testDevices.isNotEmpty) {
      await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(testDeviceIds: testDevices));
    }
    await MobileAds.instance.initialize();
    _sdkStarted = true;
    if (_disabled) return;
    _readyNotifier.value = true;
    _preloadAll();
  }

  void _preloadAll() {
    _loadRewarded();
    _loadInterstitial();
    _loadRewardedInterstitial();
    _loadAppOpen();
  }

  void _loadRewarded() {
    if (_disabled) return;
    RewardedAd.load(
      adUnitId: AdMobController.rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          if (_disabled) {
            ad.dispose();
            return;
          }
          _rewarded?.dispose();
          _rewarded = ad;
        },
        onAdFailedToLoad: (_) => _rewarded = null,
      ),
    );
  }

  void _loadRewardedInterstitial() {
    if (_disabled) return;
    final unitId = AdMobController.rewardedInterstitialAdUnitId;
    if (unitId.isEmpty) return;
    RewardedInterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (_disabled) {
            ad.dispose();
            return;
          }
          _rewardedInterstitial?.dispose();
          _rewardedInterstitial = ad;
          _rewardedInterstitialLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (_) => _rewardedInterstitial = null,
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
          if (_disabled) {
            ad.dispose();
            return;
          }
          _interstitial?.dispose();
          _interstitial = ad;
          _interstitialLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (_) => _interstitial = null,
      ),
    );
  }

  void _loadAppOpen() {
    if (_disabled) return;
    final unitId = AdMobController.appOpenAdUnitId;
    if (unitId.isEmpty) return;
    AppOpenAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          if (_disabled) {
            ad.dispose();
            return;
          }
          _appOpen?.dispose();
          _appOpen = ad;
          _appOpenLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (_) => _appOpen = null,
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

  Future<RewardedInterstitialAd?> _rewardedInterstitialOrLoad() async {
    final unitId = AdMobController.rewardedInterstitialAdUnitId;
    if (unitId.isEmpty) return null;
    var pre = _rewardedInterstitial;
    _rewardedInterstitial = null;
    final loadedAt = _rewardedInterstitialLoadedAt;
    if (pre != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) > const Duration(minutes: 55)) {
      pre.dispose();
      pre = null;
    }
    if (pre != null) return pre;
    final c = Completer<RewardedInterstitialAd?>();
    RewardedInterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) => c.isCompleted ? ad.dispose() : c.complete(ad),
        onAdFailedToLoad: (_) => c.isCompleted ? null : c.complete(null),
      ),
    );
    return c.future
        .timeout(AdMobController.adLoadTimeout, onTimeout: () => null);
  }

  Future<InterstitialAd?> _interstitialOrShortWait() async {
    var ad = _interstitial;
    _interstitial = null;
    final loadedAt = _interstitialLoadedAt;
    if (ad != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) > const Duration(minutes: 55)) {
      ad.dispose();
      ad = null;
    }
    if (ad != null) return ad;
    final c = Completer<InterstitialAd?>();
    InterstitialAd.load(
      adUnitId: AdMobController.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (loaded) =>
            c.isCompleted ? loaded.dispose() : c.complete(loaded),
        onAdFailedToLoad: (_) => c.isCompleted ? null : c.complete(null),
      ),
    );
    return c.future.timeout(AdMobController.interstitialPreloadWait,
        onTimeout: () => null);
  }

  @override
  Future<RewardOutcome> showRewarded() async {
    if (_disabled || _showingFullScreen) return RewardOutcome.unavailable;
    if (!_ready) await initialize();
    if (!_ready) return RewardOutcome.unavailable;
    final ad = await _rewardedOrLoad();
    if (ad == null) {
      _loadRewarded();
      return RewardOutcome.unavailable;
    }
    final done = Completer<RewardOutcome>();
    var earned = false;
    _showingFullScreen = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _caps.rewardedShown(),
      onAdDismissedFullScreenContent: (a) {
        _showingFullScreen = false;
        a.dispose();
        _loadRewarded();
        if (!done.isCompleted) {
          done.complete(earned ? RewardOutcome.earned : RewardOutcome.skipped);
        }
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        _showingFullScreen = false;
        a.dispose();
        _loadRewarded();
        if (!done.isCompleted) done.complete(RewardOutcome.unavailable);
      },
    );
    try {
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      _showingFullScreen = false;
      ad.dispose();
      _loadRewarded();
      return RewardOutcome.unavailable;
    }
    return done.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _showingFullScreen = false;
      ad.dispose();
      _loadRewarded();
      return earned ? RewardOutcome.earned : RewardOutcome.unavailable;
    });
  }

  @override
  Future<RewardOutcome> showRewardedInterstitial() async {
    if (_disabled ||
        _showingFullScreen ||
        !_caps.mayShowRewardedInterstitial()) {
      return RewardOutcome.unavailable;
    }
    if (!_ready) await initialize();
    if (!_ready) return RewardOutcome.unavailable;
    final ad = await _rewardedInterstitialOrLoad();
    if (ad == null) {
      _loadRewardedInterstitial();
      return RewardOutcome.unavailable;
    }
    final done = Completer<RewardOutcome>();
    var earned = false;
    _showingFullScreen = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _caps.rewardedShown(),
      onAdDismissedFullScreenContent: (a) {
        _showingFullScreen = false;
        a.dispose();
        _loadRewardedInterstitial();
        if (!done.isCompleted) {
          done.complete(earned ? RewardOutcome.earned : RewardOutcome.skipped);
        }
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        _showingFullScreen = false;
        a.dispose();
        _loadRewardedInterstitial();
        if (!done.isCompleted) done.complete(RewardOutcome.unavailable);
      },
    );
    try {
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      _showingFullScreen = false;
      ad.dispose();
      _loadRewardedInterstitial();
      return RewardOutcome.unavailable;
    }
    return done.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _showingFullScreen = false;
      ad.dispose();
      _loadRewardedInterstitial();
      return earned ? RewardOutcome.earned : RewardOutcome.unavailable;
    });
  }

  @override
  Future<bool> showProcessingInterstitial() async {
    if (!_ready ||
        _disabled ||
        _showingFullScreen ||
        !_caps.mayShowProcessingInterstitial()) {
      return false;
    }
    final ad = await _interstitialOrShortWait();
    if (ad == null) {
      _loadInterstitial();
      return false;
    }
    final done = Completer<bool>();
    _showingFullScreen = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _caps.interstitialShown(),
      onAdDismissedFullScreenContent: (a) {
        _showingFullScreen = false;
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete(true);
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        _showingFullScreen = false;
        a.dispose();
        _loadInterstitial();
        if (!done.isCompleted) done.complete(false);
      },
    );
    try {
      await ad.show();
    } catch (_) {
      _showingFullScreen = false;
      ad.dispose();
      _loadInterstitial();
      return false;
    }
    return done.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _showingFullScreen = false;
      ad.dispose();
      _loadInterstitial();
      return true;
    });
  }

  @override
  Future<bool> showAppOpenIfAllowed({
    required DateTime? backgroundedAt,
    required bool firstLaunch,
  }) async {
    if (!_ready || _disabled || _showingFullScreen) return false;
    if (!_caps.mayShowAppOpen(
        backgroundedAt: backgroundedAt, firstLaunch: firstLaunch)) {
      return false;
    }
    var ad = _appOpen;
    _appOpen = null;
    final loadedAt = _appOpenLoadedAt;
    // App Open ads expire after 4 hours per AdMob policy.
    if (ad != null &&
        loadedAt != null &&
        DateTime.now().difference(loadedAt) >= const Duration(hours: 4)) {
      ad.dispose();
      ad = null;
    }
    if (ad == null) {
      _loadAppOpen();
      return false;
    }
    final done = Completer<bool>();
    _showingFullScreen = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _caps.appOpenShown(),
      onAdDismissedFullScreenContent: (a) {
        _showingFullScreen = false;
        a.dispose();
        _loadAppOpen();
        if (!done.isCompleted) done.complete(true);
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        _showingFullScreen = false;
        a.dispose();
        _loadAppOpen();
        if (!done.isCompleted) done.complete(false);
      },
    );
    try {
      await ad.show();
    } catch (_) {
      _showingFullScreen = false;
      ad.dispose();
      _loadAppOpen();
      return false;
    }
    return done.future.timeout(const Duration(seconds: 60), onTimeout: () {
      _showingFullScreen = false;
      ad?.dispose();
      _loadAppOpen();
      return true;
    });
  }

  @override
  void suppressNextAppOpen() => _caps.suppressNextAppOpen();

  @override
  void clearAppOpenSuppression() => _caps.clearAppOpenSuppression();

  @override
  bool shouldRequestCollapsible(String placementKey) =>
      _caps.mayExpandCollapsible(placementKey);

  @override
  void markCollapsibleExpanded(String placementKey) =>
      _caps.markCollapsibleExpanded(placementKey);

  @override
  void setEnabled(bool enabled) {
    if (!enabled) {
      _disabled = true;
      _readyNotifier.value = false;
      _rewarded?.dispose();
      _rewarded = null;
      _rewardedInterstitial?.dispose();
      _rewardedInterstitial = null;
      _interstitial?.dispose();
      _interstitial = null;
      _appOpen?.dispose();
      _appOpen = null;
      return;
    }
    if (!_disabled) return;
    _disabled = false;
    if (_sdkStarted) {
      _readyNotifier.value = true;
      _preloadAll();
    } else {
      _init = null;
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
    _rewardedInterstitial?.dispose();
    _rewardedInterstitial = null;
    _interstitial?.dispose();
    _interstitial = null;
    _appOpen?.dispose();
    _appOpen = null;
    _readyNotifier.dispose();
  }
}

/// No ads at all (tests, previews). Rewarded always reports [outcome].
class NoAdService implements AdService {
  RewardOutcome outcome;
  RewardOutcome rewardedInterstitialOutcome;
  int rewardedShown = 0;
  int rewardedInterstitialShown = 0;
  int processingAdsRequested = 0;
  int appOpenRequests = 0;
  int appOpenSuppressions = 0;
  int initializeCalls = 0;
  bool enabled = true;
  final Set<String> _expandedPlacements = {};

  NoAdService({
    this.outcome = RewardOutcome.earned,
    this.rewardedInterstitialOutcome = RewardOutcome.earned,
  });

  @override
  Future<void> initialize() async => initializeCalls++;

  @override
  bool get canShowAds => false;

  @override
  final ValueListenable<bool> ready = ValueNotifier(false);

  @override
  String get bannerUnitId => '';

  @override
  String get nativeUnitId => '';

  @override
  Future<RewardOutcome> showRewarded() async {
    rewardedShown++;
    return outcome;
  }

  @override
  Future<RewardOutcome> showRewardedInterstitial() async {
    rewardedInterstitialShown++;
    return rewardedInterstitialOutcome;
  }

  @override
  Future<bool> showProcessingInterstitial() async {
    processingAdsRequested++;
    return false;
  }

  @override
  Future<bool> showAppOpenIfAllowed({
    required DateTime? backgroundedAt,
    required bool firstLaunch,
  }) async {
    appOpenRequests++;
    return false;
  }

  @override
  void suppressNextAppOpen() => appOpenSuppressions++;

  @override
  void clearAppOpenSuppression() {
    appOpenSuppressions = 0;
  }

  @override
  bool shouldRequestCollapsible(String placementKey) =>
      !_expandedPlacements.contains(placementKey);

  @override
  void markCollapsibleExpanded(String placementKey) =>
      _expandedPlacements.add(placementKey);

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
