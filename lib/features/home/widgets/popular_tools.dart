import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../privacy/privacy_promise_screen.dart';
import '../../tools/tools_screen.dart';

/// The six tools most people come for, shown first on Home.
const popularToolTitles = [
  'Scan document',
  'Passport & visa photo',
  'Merge PDFs',
  'Fill & sign',
  'Compress PDF',
  'Convert & resize images',
];

List<ToolEntry> popularTools() {
  final all = [...pdfTools, ...photoTools];
  return [
    for (final t in popularToolTitles) all.firstWhere((e) => e.title == t),
  ];
}

class PopularToolsGrid extends StatelessWidget {
  const PopularToolsGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tools = popularTools();
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - Space.md) / 2;
      return Wrap(
        spacing: Space.md,
        runSpacing: Space.md,
        children: [
          for (final t in tools)
            SizedBox(
              width: w,
              child: Pressable(
                child: Material(
                  color: c.surface,
                  borderRadius: Radii.lgAll,
                  child: InkWell(
                    borderRadius: Radii.lgAll,
                    onTap: () => t.open(context),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 96),
                      padding: const EdgeInsets.all(Space.md),
                      decoration: BoxDecoration(
                        borderRadius: Radii.lgAll,
                        border: c.cardBorder(),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(Space.sm),
                            decoration: BoxDecoration(
                                color: c.primaryWash,
                                borderRadius: Radii.smAll),
                            child: Icon(t.icon, color: c.primary),
                          ),
                          const SizedBox(height: Space.sm),
                          Text(t.title,
                              style: AppText.bodyStrong.copyWith(
                                  color: c.ink, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// "Your files never leave your phone" card that opens the privacy promise.
class PrivacyCard extends StatelessWidget {
  const PrivacyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: c.verifiedWash,
      borderRadius: Radii.lgAll,
      child: InkWell(
        borderRadius: Radii.lgAll,
        onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PrivacyPromiseScreen())),
        child: Container(
          padding: const EdgeInsets.all(Space.md),
          decoration: BoxDecoration(
            borderRadius: Radii.lgAll,
            border: c.highContrast
                ? c.cardBorder(c.verified)
                : c.cardBorder(c.border),
          ),
          child: Row(
            children: [
              Icon(Icons.verified_user_outlined, color: c.verified, size: 28),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your files never leave your phone',
                        style: AppText.bodyStrong.copyWith(
                            color: c.ink, fontWeight: FontWeight.w700)),
                    Text('No uploads. No accounts. See how it works.',
                        style: AppText.caption.copyWith(color: c.mutedInk)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.mutedInk),
            ],
          ),
        ),
      ),
    );
  }
}
