import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/motion.dart';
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

const Map<String, String> _popularSubtitles = {
  'Scan document': 'Auto-crop to clean PDF',
  'Passport & visa photo': 'US, UK, Canada, India',
  'Merge PDFs': 'Keep text selectable',
  'Fill & sign': 'Draw signature & date',
  'Compress PDF': 'Hit exact KB/MB limits',
  'Convert & resize images': 'HEIC → JPG & shrink',
};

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
                        ? StaggerReveal(
                            index: i + j,
                            child: _PopularToolCard(
                              tool: tools[i + j],
                              colors: c,
                              featured: i == 0 && count >= 2,
                            ),
                          )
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
  final bool featured;

  const _PopularToolCard({
    required this.tool,
    required this.colors,
    required this.featured,
  });

  @override
  Widget build(BuildContext context) {
    final t = colors.tint(tool.tint);
    final subtitle = _popularSubtitles[tool.title] ?? tool.subtitle;
    return Pressable(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: Radii.lgAll,
          boxShadow: (colors.isDark || colors.highContrast)
              ? null
              : [
                  BoxShadow(
                    color: (featured ? t.ink : colors.ink)
                        .withValues(alpha: featured ? 0.08 : 0.04),
                    blurRadius: featured ? 16 : 10,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: Material(
          color: featured && !colors.highContrast
              ? Color.alphaBlend(t.wash.withValues(alpha: 0.42), colors.surface)
              : colors.surface,
          borderRadius: Radii.lgAll,
          child: InkWell(
            borderRadius: Radii.lgAll,
            onTap: () {
              HapticFeedback.selectionClick();
              tool.open(context);
            },
            child: Container(
              constraints: BoxConstraints(minHeight: featured ? 108 : 96),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                borderRadius: Radii.lgAll,
                border: featured && !colors.highContrast
                    ? Border.all(
                        color: t.ink.withValues(alpha: 0.22),
                        width: colors.borderWidth,
                      )
                    : colors.cardBorder(),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(Space.sm),
                        decoration: BoxDecoration(
                          color: t.wash,
                          borderRadius: Radii.smAll,
                          border: colors.highContrast
                              ? colors.cardBorder(t.ink)
                              : Border.all(
                                  color: t.ink.withValues(alpha: 0.14),
                                ),
                        ),
                        child: Icon(tool.icon, color: t.ink, size: 22),
                      ),
                      const Spacer(),
                      if (tool.isPremium)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.warningWash,
                            borderRadius: Radii.pillAll,
                            border: colors.highContrast
                                ? colors.cardBorder(colors.warning)
                                : null,
                          ),
                          child: Text(
                            'PRO',
                            style: AppText.caption.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: colors.warning,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    tool.title,
                    style: AppText.bodyStrong.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: colors.mutedInk),
                  ),
                ],
              ),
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
