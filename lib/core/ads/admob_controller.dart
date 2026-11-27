/// Ad unit IDs, frequency caps and the rewarded-unlock rule.
///
/// Real IDs are passed at build time:
///   flutter build appbundle --dart-define=ENV=prod \
///     --dart-define=ADMOB_BANNER_ID=ca-app-pub-xxx/yyy \
///     --dart-define=ADMOB_INTERSTITIAL_ID=ca-app-pub-xxx/yyy \
///     --dart-define=ADMOB_REWARDED_ID=ca-app-pub-xxx/yyy
/// Without them (or outside ENV=prod) Google's official test units are used.
class AdMobController {
  static const String env = String.fromEnvironment('ENV', defaultValue: 'dev');
  static const Duration adLoadTimeout = Duration(seconds: 8);
  static const Duration interstitialCooldown = Duration(seconds: 90);

  DateTime? _lastInterstitialShownAt;

  static String _id(String value, String testId) =>
      env == 'prod' && value.trim().isNotEmpty ? value.trim() : testId;

  static String get rewardedAdUnitId => _id(
      const String.fromEnvironment('ADMOB_REWARDED_ID'),
      'ca-app-pub-3940256099942544/5224354917');

  static String get interstitialAdUnitId => _id(
      const String.fromEnvironment('ADMOB_INTERSTITIAL_ID'),
      'ca-app-pub-3940256099942544/1033173712');

  /// Comma-separated device IDs that always get test ads, even in prod.
  /// Find yours in logcat ("Use RequestConfiguration...setTestDeviceIds").
  static List<String> get testDeviceIds =>
      const String.fromEnvironment('ADMOB_TEST_DEVICE_IDS')
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

  static String get bannerAdUnitId => _id(
      const String.fromEnvironment('ADMOB_BANNER_ID'),
      'ca-app-pub-3940256099942544/9214589741'); // adaptive banner test unit

  /// Frequency cap for the ad on the processing screen: never within 90 s of
  /// the previous interstitial, so two quick jobs never get two full-screen
  /// ads back to back.
  bool mayShowProcessingInterstitial({DateTime? now}) {
    final t = now ?? DateTime.now();
    final last = _lastInterstitialShownAt;
    return last == null || t.difference(last) >= interstitialCooldown;
  }

  void interstitialShown({DateTime? now}) =>
      _lastInterstitialShownAt = now ?? DateTime.now();

  /// Whether a premium tool may go ahead after the rewarded step.
  ///
  /// * Offline: blocked — the ad needs the internet.
  /// * Ad watched to the end: unlocked.
  /// * Ad closed early: stays locked.
  /// * Online but no ad could be loaded (no fill / error): unlocked, so a
  ///   missing ad never locks the user out.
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
