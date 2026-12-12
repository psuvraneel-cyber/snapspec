import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'ad_service.dart';
import 'admob_controller.dart';

/// Asks the user to watch a rewarded ad before a premium tool makes a file.
/// Returns true when the job may go ahead. The caller has already checked
/// that the phone is online.
class RewardGate {
  /// [onGetPro] opens SnapSpec Pro when the user picks it instead of the ad.
  /// It returns true when the user is now Pro (go ahead, no ad), false when
  /// they'd rather watch the ad, and null when they backed out.
  static Future<bool> run(BuildContext context,
      {required String action,
      Future<bool?> Function(BuildContext context)? onGetPro}) async {
    final messenger = ScaffoldMessenger.of(context);
    final c = AppColors.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final ads = container.read(adServiceProvider);

    final watch = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xxl, 0, Space.xxl, Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.ondemand_video_rounded, size: 40, color: c.primary),
              const SizedBox(height: Space.md),
              Text(
                'Watch a short ad to $action',
                textAlign: TextAlign.center,
                style: AppText.section.copyWith(color: c.ink),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'This is a premium tool. One short ad unlocks it for this file, '
                'including any re-tries. SnapSpec Pro removes all ads.',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: c.mutedInk),
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, 'watch'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.onPrimary,
                  minimumSize: const Size.fromHeight(52),
                  shape:
                      const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Watch ad'),
              ),
              if (onGetPro != null)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'pro'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Get SnapSpec Pro'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'no'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: const Text('Not now'),
              ),
            ],
          ),
        ),
      ),
    );
    if (watch == 'pro' && onGetPro != null && context.mounted) {
      final r = await onGetPro(context);
      if (r == true) return true;
      if (r == null) return false;
    } else if (watch != 'watch') {
      return false;
    }

    final online = await container.read(connectivityCheckProvider)();
    if (!online) {
      messenger.showSnackBar(const SnackBar(
        content: Text(
            'Connect to the internet to watch an ad and unlock this tool.'),
        behavior: SnackBarBehavior.floating,
      ));
      return false;
    }

    final outcome = await ads.showRewarded();
    final decision = AdMobController.decide(online: online, outcome: outcome);
    switch (decision) {
      case RewardDecision.unlocked:
        return true;
      case RewardDecision.unlockedNoAd:
        messenger.showSnackBar(const SnackBar(
          content: Text('No ad was available right now, so this one is on us.'),
          behavior: SnackBarBehavior.floating,
        ));
        return true;
      case RewardDecision.locked:
        messenger.showSnackBar(const SnackBar(
          content: Text('Watch the ad to the end to use this tool.'),
          behavior: SnackBarBehavior.floating,
        ));
        return false;
      case RewardDecision.blockedOffline:
        return false;
    }
  }
}
