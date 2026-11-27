import 'tool_tier.dart';

/// What has to happen before a tool may make a file.
enum JobMode {
  /// Make the file straight away (Pro, a free use left, or this file is
  /// already paid for).
  plain,

  /// Premium tool: one rewarded ad first, then make the file.
  rewardedFirst,

  /// Free tool with no free uses left: make the file behind the processing
  /// screen, where an ad plays before the result is shown.
  adWhileProcessing,

  /// An ad is needed but the phone is offline.
  blockedOffline,
}

/// The rule, kept free of Flutter so it can be tested on its own.
JobMode decideJob({
  required bool isPro,
  required ToolTier tier,
  required bool alreadyPaid,
  required int freeUsesLeft,
  required bool online,
}) {
  if (isPro || alreadyPaid) return JobMode.plain;
  if (tier == ToolTier.premium) {
    return online ? JobMode.rewardedFirst : JobMode.blockedOffline;
  }
  if (freeUsesLeft > 0) return JobMode.plain;
  return online ? JobMode.adWhileProcessing : JobMode.blockedOffline;
}
