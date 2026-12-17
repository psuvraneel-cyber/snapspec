import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../gate/internet_gate.dart';

/// Compact, dismissible first-run card on Home that helps new users jump
/// straight into Exam forms, Govt IDs, or general PDF/photo tools and pick
/// English or Hindi without a blocking carousel.
class GoalPickerBanner extends ConsumerWidget {
  final void Function(String category) onOpenCategory;
  final VoidCallback? onOpenTools;

  const GoalPickerBanner({
    super.key,
    required this.onOpenCategory,
    this.onOpenTools,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final restored = ref.watch(settingsRestoredProvider);
    final done = ref.watch(onboardingDoneProvider);
    if (!restored || done) return const SizedBox.shrink();

    final c = AppColors.of(context);
    final locale = ref.watch(appLocaleCodeProvider);

    void selectGoal(UserGoal goal) {
      ref.read(userGoalProvider.notifier).state = goal;
      ref.read(onboardingDoneProvider.notifier).state = true;
      switch (goal) {
        case UserGoal.exams:
          onOpenCategory('Exams');
        case UserGoal.govtId:
          onOpenCategory('Govt_ID');
        case UserGoal.tools:
          onOpenTools?.call();
        case UserGoal.unset:
          break;
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Container(
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: Radii.xlAll,
          border: c.cardBorder(c.primary),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.rocket_launch_outlined, size: 20, color: c.primary),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'What are you preparing today?',
                    style: AppText.bodyStrong.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () =>
                      ref.read(onboardingDoneProvider.notifier).state = true,
                  child: const Text('Skip'),
                ),
              ],
            ),
            Text(
              'Jump straight to matching size rules or tools.',
              style: AppText.caption.copyWith(color: c.mutedInk),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                ActionChip(
                  avatar:
                      Icon(Icons.school_outlined, size: 18, color: c.primary),
                  label: const Text('Exam form'),
                  onPressed: () => selectGoal(UserGoal.exams),
                ),
                ActionChip(
                  avatar:
                      Icon(Icons.badge_outlined, size: 18, color: c.primary),
                  label: const Text('Govt ID / Passport'),
                  onPressed: () => selectGoal(UserGoal.govtId),
                ),
                ActionChip(
                  avatar:
                      Icon(Icons.handyman_outlined, size: 18, color: c.primary),
                  label: const Text('PDF & photo tools'),
                  onPressed: () => selectGoal(UserGoal.tools),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Language:',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
                ChoiceChip(
                  label: const Text('English'),
                  selected: locale == 'en',
                  onSelected: (_) =>
                      ref.read(appLocaleCodeProvider.notifier).state = 'en',
                ),
                ChoiceChip(
                  label: const Text('हिन्दी'),
                  selected: locale == 'hi',
                  onSelected: (_) =>
                      ref.read(appLocaleCodeProvider.notifier).state = 'hi',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
