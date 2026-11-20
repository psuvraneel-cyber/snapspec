import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/portal_group.dart';
import 'home_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PopularGrid extends StatelessWidget {
  final List<PortalGroup> groups;
  final void Function(PortalGroup) onOpen;

  const PopularGrid({super.key, required this.groups, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (int i = 0; i < groups.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: PortalTile(groups[i], onOpen: onOpen)),
              const SizedBox(width: Space.sm),
              Expanded(
                child: i + 1 < groups.length
                    ? PortalTile(groups[i + 1], onOpen: onOpen)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ));
    }
    return Column(children: rows);
  }
}

class PortalTile extends StatelessWidget {
  final PortalGroup group;
  final void Function(PortalGroup) onOpen;

  const PortalTile(this.group, {super.key, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final count = group.slots.length;
    return Semantics(
      button: true,
      label: '${group.shortName}, $count documents',
      excludeSemantics: true,
      child: Pressable(
        child: Material(
          color: c.surface,
          borderRadius: Radii.lgAll,
          child: InkWell(
            borderRadius: Radii.lgAll,
            onTap: () {
              HapticFeedback.selectionClick();
              onOpen(group);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                borderRadius: Radii.lgAll,
                border: c.cardBorder(),
              ),
              child: Row(
                children: [
                  PortalMonogram(group),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.shortName,
                          style: AppText.bodyStrong.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n?.documentsCount(count) ?? '$count documents',
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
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
