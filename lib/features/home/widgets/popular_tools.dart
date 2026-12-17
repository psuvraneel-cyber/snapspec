import 'package:flutter/material.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/responsive_layout.dart';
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
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(builder: (context, box) {
      final cols = adaptiveGridColumns(
        box.maxWidth,
        textScale: textScale,
        minCompact: 2,
      );
      final singleCol =
          box.maxWidth < 330 || (textScale >= 1.8 && box.maxWidth < 360);
      final count = singleCol ? 1 : cols;
      final rows = <Widget>[];
      for (int i = 0; i < tools.length; i += count) {
        rows.add(Padding(
          padding:
              EdgeInsets.only(bottom: i + count < tools.length ? Space.md : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int j = 0; j < count; j++) ...[
                  if (j > 0) const SizedBox(width: Space.md),
                  Expanded(
                    child: i + j < tools.length
                        ? _PopularToolCard(tool: tools[i + j], colors: c)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ));
      }
      return Column(children: rows);
    });
  }
}

class _PopularToolCard extends StatelessWidget {
  final ToolEntry tool;
  final AppColors colors;

  const _PopularToolCard({required this.tool, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      child: Material(
        color: colors.surface,
        borderRadius: Radii.lgAll,
        child: InkWell(
          borderRadius: Radii.lgAll,
          onTap: () => tool.open(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              border: colors.cardBorder(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(Space.sm),
                  decoration: BoxDecoration(
                    color: colors.primaryWash,
                    borderRadius: Radii.smAll,
                  ),
                  child: Icon(tool.icon, color: colors.primary),
                ),
                const SizedBox(height: Space.sm),
                Text(
                  tool.title,
                  style: AppText.bodyStrong.copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
