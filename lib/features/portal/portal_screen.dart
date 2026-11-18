import 'package:flutter/material.dart';
import '../../core/ads/ad_banner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../models/portal_group.dart';
import '../../models/portal_preset.dart';
import '../studio_editor/studio_editor_screen.dart';

/// One portal as a checklist: every required document with its status.
class PortalScreen extends ConsumerWidget {
  final String portalName;

  const PortalScreen({super.key, required this.portalName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final repo = ref.watch(documentRepositoryProvider);

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final slots =
            repo.allPresets.where((p) => p.portalName == portalName).toList();
        final group = PortalGroup(
          portalName: portalName,
          category: slots.isEmpty ? '' : slots.first.category,
          slots: slots,
        );
        final done = slots.where((s) => repo.isSlotDone(s.presetId)).length;
        final tint = c.tint(group.tintKey);

        return Scaffold(
          backgroundColor: c.canvas,
          appBar: AppBar(
            backgroundColor: c.canvas,
            scrolledUnderElevation: 0,
            title: Text(group.shortName),
          ),
          bottomNavigationBar: const AdBannerSlot(),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'portal-badge-$portalName',
                    child: Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tint.wash,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: FittedBox(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            group.monogram,
                            style: TextStyle(
                              color: tint.ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      portalName,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Semantics(
                label: '$done of ${slots.length} documents ready',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      done == slots.length && slots.isNotEmpty
                          ? 'All documents ready'
                          : '$done of ${slots.length} documents ready',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: done == slots.length && slots.isNotEmpty
                            ? c.verified
                            : c.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: slots.isEmpty ? 0 : done / slots.length,
                        minHeight: 8,
                        backgroundColor: c.primaryWash,
                        color: c.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              for (final slot in slots)
                _SlotCard(
                  slot: slot,
                  done: repo.isSlotDone(slot.presetId),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: c.mutedInk),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'SnapSpec is not affiliated with ${group.shortName} or any government body. '
                      'Always check the latest official notification before submitting.',
                      style: TextStyle(fontSize: 12, color: c.mutedInk),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SlotCard extends StatelessWidget {
  final PortalPreset slot;
  final bool done;

  const _SlotCard({required this.slot, required this.done});

  IconData get _icon {
    final n = slot.slotName.toLowerCase();
    if (slot.docFormat.toUpperCase() == 'PDF') {
      return Icons.picture_as_pdf_outlined;
    }
    if (n.contains('signature')) return Icons.draw_outlined;
    if (n.contains('thumb')) return Icons.fingerprint;
    if (n.contains('declaration')) return Icons.description_outlined;
    return Icons.portrait_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final spec = slot.docFormat.toUpperCase() == 'PDF'
        ? '${slot.minSizeKb}–${slot.maxSizeKb} KB • PDF'
        : '${slot.targetWidthPx}×${slot.targetHeightPx} px • ${slot.minSizeKb}–${slot.maxSizeKb} KB';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => StudioEditorScreen(preset: slot),
          )),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: done ? c.verified.withValues(alpha: 0.4) : c.border,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: done
                        ? c.tint(TintKey.emerald).wash
                        : c.tint(TintKey.blue).wash,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    done ? Icons.check_rounded : _icon,
                    color: done
                        ? c.tint(TintKey.emerald).ink
                        : c.tint(TintKey.blue).ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        slot.slotName,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        spec,
                        style: AppType.numbers.copyWith(
                          fontSize: 12,
                          color: c.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  done ? 'Redo' : 'Start',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: done ? c.mutedInk : c.primary,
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
