import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'ad_service.dart';
import 'admob_controller.dart';

/// Asks the user to watch a rewarded ad before saving or sharing a file.
/// Returns true when the export may go ahead.
class RewardGate {
  static Future<bool> run(BuildContext context, WidgetRef ref,
      {required String action}) async {
    final messenger = ScaffoldMessenger.of(context);
    final c = AppColors.of(context);

    final online = await ref.read(connectivityCheckProvider)();
    if (!online) {
      messenger.showSnackBar(const SnackBar(
        content: Text('You are offline. Connect to the internet to continue.'),
        behavior: SnackBarBehavior.floating,
      ));
      return false;
    }
    if (!context.mounted) return false;

    final watch = await showModalBottomSheet<bool>(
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
                'SnapSpec is free thanks to ads. One ad unlocks saving and sharing this file.',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: c.mutedInk),
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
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
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: const Text('Not now'),
              ),
            ],
          ),
        ),
      ),
    );
    if (watch != true) return false;

    final outcome = await ref.read(adServiceProvider).showRewarded();
    final decision = AdMobController.decide(online: true, outcome: outcome);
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
          content: Text('Watch the ad to the end to unlock this file.'),
          behavior: SnackBarBehavior.floating,
        ));
        return false;
      case RewardDecision.blockedOffline:
        return false;
    }
  }
}
