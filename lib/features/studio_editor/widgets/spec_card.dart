import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/portal_preset.dart';
import 'package:flutter/material.dart';

class SpecCard extends StatelessWidget {
  final PortalPreset preset;

  const SpecCard({super.key, required this.preset});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final p = preset;
    final isPdf = p.docFormat.toUpperCase() == 'PDF';
    final chips = <String>[
      if (!isPdf)
        p.flexibleSize
            ? 'Keeps photo shape'
            : '${p.targetWidthPx}×${p.targetHeightPx} px',
      '${p.minSizeKb}–${p.maxSizeKb} KB',
      if (!isPdf) '${p.targetDpi} DPI',
      p.docFormat.toUpperCase(),
    ];
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.portalName,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          const SizedBox(height: Space.xs),
          Text(
            p.slotName,
            style: AppText.section.copyWith(color: c.ink),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final chip in chips)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: Space.md, vertical: Space.xs),
                  decoration: BoxDecoration(
                    color: c.primaryWash,
                    borderRadius: Radii.pillAll,
                    border: c.highContrast ? c.cardBorder(c.primary) : null,
                  ),
                  child: Text(
                    chip,
                    style: AppText.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.primary,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                p.isVerified ? Icons.verified_outlined : Icons.info_outline,
                size: 16,
                color: p.isVerified ? c.verified : c.warning,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  p.isVerified
                      ? 'Checked against the official notice on ${formatDdMmYyyy(p.lastVerified!)}.'
                      : 'Sizes are from our catalogue and not yet checked against this year\'s official notice. Please confirm them there.',
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
