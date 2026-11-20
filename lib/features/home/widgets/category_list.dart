import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../models/portal_group.dart';
import 'package:flutter/material.dart';

class CategoryList extends StatelessWidget {
  final List<PortalGroup> groups;
  final void Function(String category) onOpen;

  const CategoryList({super.key, required this.groups, required this.onOpen});

  static const _icons = {
    'Exams': Icons.school_outlined,
    'Banking': Icons.account_balance_outlined,
    'University': Icons.apartment_outlined,
    'Govt_ID': Icons.badge_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final counts = <String, int>{};
    for (final g in groups) {
      counts[g.category] = (counts[g.category] ?? 0) + 1;
    }
    final cats = _icons.keys.where(counts.containsKey).toList();
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      child: Column(
        children: [
          for (int i = 0; i < cats.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: c.border),
            ListTile(
              minTileHeight: 56,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? Radii.rLg : Radius.zero,
                  bottom: i == cats.length - 1 ? Radii.rLg : Radius.zero,
                ),
              ),
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.categoryTint(cats[i]).wash,
                  borderRadius: Radii.smAll,
                ),
                child: Icon(_icons[cats[i]],
                    size: 20, color: c.categoryTint(cats[i]).ink),
              ),
              title: Text(
                PortalNaming.categoryLabel(cats[i]),
                style: AppText.bodyStrong.copyWith(color: c.ink),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${counts[cats[i]]}',
                    style: AppText.caption.copyWith(
                      color: c.mutedInk,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Icon(Icons.chevron_right, color: c.mutedInk),
                ],
              ),
              onTap: () => onOpen(cats[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// Non-affiliation disclaimer + policy links (Google Play government-info
/// policy).
