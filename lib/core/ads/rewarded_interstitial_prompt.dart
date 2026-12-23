import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../monetization/allowance.dart';
import '../monetization/entitlement.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'ad_service.dart';
import 'admob_controller.dart';

/// Policy-compliant opt-in Rewarded Interstitial flow.
///
/// AdMob strictly forbids unprompted rewarded interstitials without an explicit
/// intro prompt stating the reward and offering a decline action. Watching the
/// short video grants **+1 bonus ad-free use** for free tools.
class RewardedInterstitialPrompt {
  static Future<bool> show(BuildContext context) async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (container.read(isProProvider)) return false;
    final ads = container.read(adServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final c = AppColors.of(context);

    final accepted = await showModalBottomSheet<bool>(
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
              Container(
                padding: const EdgeInsets.all(Space.md),
                decoration: BoxDecoration(
                  color: c.tint(TintKey.amber).wash,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.card_giftcard_rounded,
                  size: 36,
                  color: c.tint(TintKey.amber).ink,
                ),
              ),
              const SizedBox(height: Space.md),
              Text(
                'Earn +1 ad-free use',
                textAlign: TextAlign.center,
                style: AppText.section.copyWith(color: c.ink),
              ),
              const SizedBox(height: Space.sm),
              Text(
                'Watch a short sponsored video to add 1 extra ad-free run for '
                'free tools. You can skip this anytime.',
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
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: const Text('Watch short video'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                child: const Text('No thanks'),
              ),
            ],
          ),
        ),
      ),
    );
    if (accepted != true) return false;

    final online = await container.read(connectivityCheckProvider)();
    if (!online) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Connect to the internet to earn a bonus ad-free use.'),
        behavior: SnackBarBehavior.floating,
      ));
      return false;
    }

    var outcome = await ads.showRewardedInterstitial();
    // If rewarded interstitial isn't configured in prod yet or failed to load,
    // gracefully try the regular rewarded unit so the user still gets the perk.
    if (outcome == RewardOutcome.unavailable) {
      outcome = await ads.showRewarded();
    }

    if (outcome == RewardOutcome.earned) {
      container.read(allowanceProvider.notifier).grantBonus();
      messenger.showSnackBar(const SnackBar(
        content: Text('+1 ad-free use added!'),
        behavior: SnackBarBehavior.floating,
      ));
      return true;
    }
    if (outcome == RewardOutcome.skipped) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Watch the video to the end to earn +1 ad-free use.'),
        behavior: SnackBarBehavior.floating,
      ));
    } else {
      messenger.showSnackBar(const SnackBar(
        content: Text('No video ad is available right now. Try again shortly.'),
        behavior: SnackBarBehavior.floating,
      ));
    }
    return false;
  }
}

/// Compact inline card inviting free users to earn +1 bonus ad-free use via
/// an explicit opt-in Rewarded Interstitial video. Hidden for Pro users and
/// when ads are offline/unavailable.
class BonusUseCard extends ConsumerWidget {
  const BonusUseCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isProProvider)) return const SizedBox.shrink();
    final ads = ref.watch(adServiceProvider);
    final c = AppColors.of(context);
    final amber = c.tint(TintKey.amber);
    return ValueListenableBuilder<bool>(
      valueListenable: ads.ready,
      builder: (context, ready, _) {
        if (!ready) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: Space.md),
          child: Material(
            color: amber.wash,
            borderRadius: Radii.lgAll,
            child: InkWell(
              borderRadius: Radii.lgAll,
              onTap: () => RewardedInterstitialPrompt.show(context),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.md, vertical: Space.sm),
                decoration: BoxDecoration(
                  borderRadius: Radii.lgAll,
                  border: c.highContrast
                      ? c.cardBorder(amber.ink)
                      : Border.all(color: amber.ink.withValues(alpha: 0.2)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.card_giftcard_rounded,
                        color: amber.ink, size: 22),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Earn +1 ad-free use',
                            style: AppText.bodyStrong.copyWith(
                              color: c.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Watch one short video — skip the wait next time.',
                            style: AppText.caption.copyWith(color: c.mutedInk),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    Text(
                      'Watch',
                      style: AppText.caption.copyWith(
                        color: amber.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Icon(Icons.chevron_right, color: amber.ink, size: 18),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
