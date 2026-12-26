/// Ad unit IDs, frequency caps and the rewarded-unlock rule.
///
/// Configured for **Aggressive Max** (compile-time constants, zero Firebase):
/// * 60 s global cooldown between full-screen ads (never back-to-back).
/// * 1 h App Open cap (min 5 min backgrounded, never on first launch, never
///   over returns from camera/scanner/file-picker/share/billing).
/// * 5 min collapsible bottom banner expansion cap per placement.
/// * Up to 8 unprompted interstitials per 30-min rolling window.
///
/// Existing real IDs are passed at build time via config/admob.prod.json:
///   ADMOB_BANNER_ID, ADMOB_INTERSTITIAL_ID, ADMOB_REWARDED_ID
/// Optional new unit IDs:
///   ADMOB_APP_OPEN_ID, ADMOB_NATIVE_ID, ADMOB_REWARDED_INTERSTITIAL_ID
/// Outside ENV=prod Google's official test units are used. Inside ENV=prod,
/// unconfigured optional new units return empty string so test IDs are NEVER
/// shipped to production.
class AdMobController {
  static const String env = String.fromEnvironment('ENV', defaultValue: 'dev');
  static const Duration adLoadTimeout = Duration(seconds: 8);
  static const Duration interstitialPreloadWait = Duration(seconds: 3);

  // Aggressive Max pacing constants (all policy-safe).
  static const Duration interstitialCooldown = Duration(seconds: 60);
  static const Duration appOpenCooldown = Duration(hours: 1);
  static const Duration appOpenMinBackground = Duration(minutes: 5);
  static const Duration collapsibleInterval = Duration(minutes: 5);
  static const Duration sessionWindow = Duration(minutes: 30);
  static const int maxInterstitialsPerWindow = 8;

  DateTime? _lastFullScreenShownAt;
  DateTime? _lastAppOpenShownAt;
  final List<DateTime> _interstitialHistory = [];
  final Map<String, DateTime> _lastCollapsibleByPlacement = {};
  bool _suppressNextAppOpen = false;

  static String _id(String value, String testId) =>
      env == 'prod' && value.trim().isNotEmpty ? value.trim() : testId;

  /// Optional unit ID: uses [testId] in non-prod builds, real [value] in prod,
  /// and empty string in prod when unconfigured (never ships Google test IDs).
  static String _optionalId(String value, String testId) {
    final trimmed = value.trim();
    if (env == 'prod') return trimmed;
    return trimmed.isNotEmpty ? trimmed : testId;
  }

  static String get rewardedAdUnitId => _id(
      const String.fromEnvironment('ADMOB_REWARDED_ID'),
      'ca-app-pub-3940256099942544/5224354917');

  static String get interstitialAdUnitId => _id(
      const String.fromEnvironment('ADMOB_INTERSTITIAL_ID'),
      'ca-app-pub-3940256099942544/1033173712');

  static String get bannerAdUnitId => _id(
      const String.fromEnvironment('ADMOB_BANNER_ID'),
      'ca-app-pub-3940256099942544/9214589741'); // adaptive banner test unit

  static String get appOpenAdUnitId => _optionalId(
      const String.fromEnvironment('ADMOB_APP_OPEN_ID'),
      'ca-app-pub-3940256099942544/9257395921');

  static String get nativeAdUnitId => _optionalId(
      const String.fromEnvironment('ADMOB_NATIVE_ID'),
      'ca-app-pub-3940256099942544/2247696110');

  static String get rewardedInterstitialAdUnitId => _optionalId(
      const String.fromEnvironment('ADMOB_REWARDED_INTERSTITIAL_ID'),
      'ca-app-pub-3940256099942544/5354046379');

  /// Comma-separated device IDs that always get test ads, even in prod.
  static List<String> get testDeviceIds =>
      const String.fromEnvironment('ADMOB_TEST_DEVICE_IDS')
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

  /// Call right before launching an external Intent (camera, document scanner,
  /// photo/file picker, share sheet, Play Billing, or browser link) so the
  /// resume event never triggers an App Open ad.
  void suppressNextAppOpen() {
    _suppressNextAppOpen = true;
  }

  /// Clears any pending suppression flag when a resume does not invoke
  /// [mayShowAppOpen] (e.g. returning offline from camera/picker) so it never
  /// leaks onto a later normal resume.
  void clearAppOpenSuppression() {
    _suppressNextAppOpen = false;
  }

  bool _consumeAppOpenSuppression() {
    final suppressed = _suppressNextAppOpen;
    _suppressNextAppOpen = false;
    return suppressed;
  }

  bool _globalCooldownElapsed(DateTime now) {
    final last = _lastFullScreenShownAt;
    return last == null || now.difference(last) >= interstitialCooldown;
  }

  void _pruneSessionHistory(DateTime now) {
    _interstitialHistory.removeWhere((t) => now.difference(t) >= sessionWindow);
  }

  /// Frequency cap for the ad on the processing screen: never within 60 s of
  /// any previous full-screen ad and max 8 unprompted interstitials / 30 min.
  bool mayShowProcessingInterstitial({DateTime? now}) {
    final t = now ?? DateTime.now();
    _pruneSessionHistory(t);
    return _globalCooldownElapsed(t) &&
        _interstitialHistory.length < maxInterstitialsPerWindow;
  }

  /// Opt-in rewarded interstitial respects the global 60 s gap so users never
  /// hit two full-screen ads back-to-back.
  bool mayShowRewardedInterstitial({DateTime? now}) =>
      _globalCooldownElapsed(now ?? DateTime.now());

  /// App Open gate: never on first launch, never right after returning from an
  /// external app/Intent, min 5 min in background, max once per hour, and
  /// respects the global 60 s cooldown after any other full-screen ad.
  bool mayShowAppOpen({
    DateTime? now,
    DateTime? backgroundedAt,
    required bool firstLaunch,
  }) {
    if (_consumeAppOpenSuppression()) return false;
    if (firstLaunch || backgroundedAt == null) return false;
    final t = now ?? DateTime.now();
    if (t.difference(backgroundedAt) < appOpenMinBackground) return false;
    if (!_globalCooldownElapsed(t)) return false;
    final lastOpen = _lastAppOpenShownAt;
    return lastOpen == null || t.difference(lastOpen) >= appOpenCooldown;
  }

  /// Collapsible adaptive banner gate per screen placement (5 min cap).
  bool mayExpandCollapsible(String placementKey, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final last = _lastCollapsibleByPlacement[placementKey];
    return last == null || t.difference(last) >= collapsibleInterval;
  }

  void markCollapsibleExpanded(String placementKey, {DateTime? now}) {
    _lastCollapsibleByPlacement[placementKey] = now ?? DateTime.now();
  }

  void interstitialShown({DateTime? now}) {
    final t = now ?? DateTime.now();
    _lastFullScreenShownAt = t;
    _pruneSessionHistory(t);
    _interstitialHistory.add(t);
  }

  void rewardedShown({DateTime? now}) {
    _lastFullScreenShownAt = now ?? DateTime.now();
  }

  void appOpenShown({DateTime? now}) {
    final t = now ?? DateTime.now();
    _lastFullScreenShownAt = t;
    _lastAppOpenShownAt = t;
  }

  /// Whether a premium tool may go ahead after the rewarded step.
  static RewardDecision decide({
    required bool online,
    required RewardOutcome outcome,
  }) {
    if (!online) return RewardDecision.blockedOffline;
    return switch (outcome) {
      RewardOutcome.earned => RewardDecision.unlocked,
      RewardOutcome.skipped => RewardDecision.locked,
      RewardOutcome.unavailable => RewardDecision.unlockedNoAd,
    };
  }
}

enum RewardOutcome { earned, skipped, unavailable }

enum RewardDecision { unlocked, unlockedNoAd, locked, blockedOffline }
