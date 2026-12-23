import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/billing/pro_controller.dart';
import '../../core/monetization/allowance.dart';
import '../../core/monetization/entitlement.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'pro_screen.dart';

/// "2 of 3 free uses left this month · Get Pro", or the Pro badge.
class FreeUsesNote extends ConsumerWidget {
  const FreeUsesNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final isPro = ref.watch(isProProvider);
    final left = ref.watch(freeUsesLeftProvider);
    final limit = AllowanceNotifier.monthlyFreeUses;
    final text = isPro
        ? 'SnapSpec Pro: no ads, every tool.'
        : left > 0
            ? '$left of $limit free uses left this month, without ads.'
            : 'Free uses for this month are used: a short ad plays while '
                'each file is made.';
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: Radii.mdAll,
        onTap: () => ProScreen.open(context),
        child: ConstrainedBox(
          // Full-size tap target.
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: Space.xs, vertical: Space.sm),
            child: Row(
              children: [
                Icon(
                    isPro
                        ? Icons.workspace_premium
                        : Icons.local_activity_outlined,
                    size: 20,
                    color: c.primary),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(text,
                      style: AppText.caption
                          .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
                ),
                if (!isPro) ...[
                  const SizedBox(width: Space.sm),
                  Text('Get Pro',
                      style: AppText.caption.copyWith(
                          color: c.primary, fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small "Premium" label for premium tools (hidden for Pro users).
class PremiumTag extends ConsumerWidget {
  const PremiumTag({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isProProvider)) return const SizedBox.shrink();
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.warningWash,
        borderRadius: Radii.pillAll,
        border: c.highContrast ? c.cardBorder(c.warning) : null,
      ),
      child: Text('PRO',
          style: AppText.caption.copyWith(
            fontSize: 10,
            color: c.warning,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
          )),
    );
  }
}

/// The SnapSpec Pro rows at the top of Settings.
class ProSettingsCard extends ConsumerWidget {
  const ProSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final isPro = ref.watch(isProProvider);
    final left = ref.watch(freeUsesLeftProvider);
    final limit = AllowanceNotifier.monthlyFreeUses;
    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.workspace_premium_outlined, color: c.primary),
          title: Text(isPro ? 'SnapSpec Pro is active' : 'Get SnapSpec Pro'),
          subtitle: Text(isPro
              ? 'No ads, every premium tool, works offline. Manage or cancel '
                  'in Google Play.'
              : 'No ads, every premium tool, works offline. $left of $limit '
                  'free uses left this month.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => ProScreen.open(context),
        ),
        Divider(height: 1, color: c.border),
        ListTile(
          leading: Icon(Icons.restore, color: c.primary),
          title: const Text('Restore purchases'),
          subtitle: const Text('Bought Pro before? Bring it back here.'),
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            await ref.read(proControllerProvider).restore();
            messenger.showSnackBar(SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(ref.read(isProProvider)
                  ? 'SnapSpec Pro is active on this phone.'
                  : 'No SnapSpec Pro purchase was found for the Google '
                      'account on this phone, or Google Play could not be '
                      'reached.'),
            ));
          },
        ),
      ],
    );
  }
}
