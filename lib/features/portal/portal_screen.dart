import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/ad_service.dart';
import '../../core/database/document_repository.dart';
import '../../core/pdf/pdf_tools.dart';
import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/fullscreen_preview.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../models/document_models.dart';
import '../../models/portal_group.dart';
import '../../models/portal_preset.dart';
import '../studio_editor/studio_editor_screen.dart';
import 'spec_card_share.dart';

/// One portal as a checklist: every required document with its status.
class PortalScreen extends ConsumerWidget {
  final String portalName;

  const PortalScreen({super.key, required this.portalName});

  static void _suppressAppOpen(BuildContext context) {
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(adServiceProvider)
          .suppressNextAppOpen();
    } catch (_) {
      // Bare widget tests may omit ProviderScope.
    }
  }

  Future<void> _sharePortalPack(
    BuildContext context,
    DocumentRepository repo,
    List<PortalPreset> slots,
  ) async {
    final c = AppColors.of(context);
    final files = <(String, List<int>)>[];
    final mimes = <String>[];
    for (final s in slots) {
      final v = _latestForSlot(repo, s.presetId);
      if (v == null) continue;
      final bytes = await repo.readOutput(v);
      if (bytes == null) continue;
      final ext = v.outputMimeType == 'application/pdf' ? 'pdf' : 'jpg';
      final safe = s.presetId.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      files.add(('${safe}_snapspec.$ext', bytes));
      mimes.add(v.outputMimeType);
    }
    if (files.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No fitted files are available to share yet.'),
          behavior: SnackBarBehavior.floating,
        ));
      }
      return;
    }
    try {
      final written = await TempFiles.writeManyForShare(files);
      if (context.mounted) _suppressAppOpen(context);
      await Share.shareXFiles([
        for (var i = 0; i < written.length; i++)
          XFile(written[i].path, mimeType: mimes[i]),
      ], text: '$portalName documents');
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'Could not share pack: $e',
            style: TextStyle(color: c.onPrimary),
          ),
          backgroundColor: c.danger,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  static DocumentVersion? _latestForSlot(
      DocumentRepository repo, String presetId) {
    for (final v in repo.allVersions) {
      if (v.presetId == presetId) return v;
    }
    return null;
  }

  Future<void> _saveSlotToDevice(
    BuildContext context,
    DocumentRepository repo,
    PortalPreset slot,
    DocumentVersion version,
  ) async {
    final c = AppColors.of(context);
    try {
      final bytes = await repo.readOutput(version);
      if (bytes == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Saved file is no longer on this device.'),
            behavior: SnackBarBehavior.floating,
          ));
        }
        return;
      }
      final isPdf = version.outputMimeType == 'application/pdf';
      final safe = slot.presetId.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      if (isPdf) {
        if (context.mounted) _suppressAppOpen(context);
        final saved = await FilePicker.saveFile(
          dialogTitle: 'Save PDF',
          fileName: '${safe}_snapspec.pdf',
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (saved != null && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('PDF saved to device'),
            behavior: SnackBarBehavior.floating,
          ));
        }
      } else {
        if (context.mounted) _suppressAppOpen(context);
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        await Gal.putImageBytes(bytes, name: '${safe}_snapspec');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Saved to your Gallery'),
            behavior: SnackBarBehavior.floating,
          ));
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text('Could not save: $e', style: TextStyle(color: c.onPrimary)),
          backgroundColor: c.danger,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  Future<void> _openSlotActions(
    BuildContext context,
    DocumentRepository repo,
    PortalPreset slot,
    DocumentVersion version,
  ) async {
    final c = AppColors.of(context);
    final isPdf = version.outputMimeType == 'application/pdf';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.visibility_outlined, color: c.primary),
                title: const Text('View saved file'),
                subtitle: Text(
                    '${version.outputSizeKb.toStringAsFixed(1)} KB · ${version.complianceStatus == 'PASSED' ? 'Passed' : 'Needs check'}'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final bytes = await repo.readOutput(version);
                  if (!context.mounted) return;
                  if (bytes == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Saved file is no longer on this device.'),
                      behavior: SnackBarBehavior.floating,
                    ));
                    return;
                  }
                  int pages = 1;
                  if (isPdf) {
                    try {
                      pages = await PdfTools.pageCount(bytes);
                    } catch (_) {
                      pages = 1;
                    }
                  }
                  if (!context.mounted) return;
                  await FullscreenPreviewDialog.show(
                    context,
                    title: slot.slotName,
                    bytes: bytes,
                    isPdf: isPdf,
                    totalPdfPages: pages,
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.download_outlined, color: c.primary),
                title: Text(isPdf ? 'Save PDF' : 'Save to Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _saveSlotToDevice(context, repo, slot, version);
                },
              ),
              ListTile(
                leading: Icon(Icons.share_outlined, color: c.primary),
                title: const Text('Share saved file'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final bytes = await repo.readOutput(version);
                  if (bytes == null || !context.mounted) return;
                  final ext = isPdf ? 'pdf' : 'jpg';
                  final file = await TempFiles.writeForShare(
                      '${slot.presetId}.$ext', bytes);
                  if (context.mounted) _suppressAppOpen(context);
                  await Share.shareXFiles(
                    [XFile(file.path, mimeType: version.outputMimeType)],
                    text: '${slot.portalName} - ${slot.slotName}',
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.tune, color: c.primary),
                title: const Text('Redo in Studio'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => StudioEditorScreen(preset: slot),
                  ));
                },
              ),
              const SizedBox(height: Space.sm),
            ],
          ),
        ),
      ),
    );
  }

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
        final savedCount =
            slots.where((s) => _latestForSlot(repo, s.presetId) != null).length;
        final tint = c.tint(group.tintKey);
        final isSscLivePhoto =
            portalName.contains('SSC CGL') || portalName.contains('SSC CHSL');

        return Scaffold(
          backgroundColor: c.canvas,
          appBar: SnapAppBar(title: group.shortName),
          bottomNavigationBar: const AdBannerSlot(
            collapsible: true,
            placementKey: 'portal_bottom',
          ),
          body: slots.isEmpty
              ? const EmptyState(
                  icon: Icons.description_outlined,
                  title: 'No documents listed',
                  message:
                      'No document specifications are currently listed for this portal.',
                )
              : AdaptiveTwoPane(
                  padding: const EdgeInsets.fromLTRB(
                      Space.xl, Space.xs, Space.xl, Space.xxl),
                  left: [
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
                              borderRadius: Radii.mdAll,
                              border: c.highContrast
                                  ? c.cardBorder(tint.ink)
                                  : null,
                            ),
                            child: FittedBox(
                              child: Padding(
                                padding: const EdgeInsets.all(Space.xs),
                                child: Text(
                                  group.monogram,
                                  style: AppText.bodyStrong.copyWith(
                                    color: tint.ink,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Text(
                            portalName,
                            style: AppText.section.copyWith(color: c.ink),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.xl),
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
                            style: AppText.bodyStrong.copyWith(
                              color: done == slots.length && slots.isNotEmpty
                                  ? c.verified
                                  : c.mutedInk,
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          ClipRRect(
                            borderRadius: Radii.smAll,
                            child: LinearProgressIndicator(
                              value: slots.isEmpty ? 0 : done / slots.length,
                              minHeight: 8,
                              backgroundColor: c.trackMuted,
                              color: c.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    OutlinedButton.icon(
                      onPressed: () => SpecCardShare.shareChecklist(
                          context, portalName, slots),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        side: BorderSide(color: c.border, width: c.borderWidth),
                      ),
                      icon: const Icon(Icons.ios_share_outlined),
                      label: const Text('Share checklist card'),
                    ),
                    if (savedCount >= 2) ...[
                      const SizedBox(height: Space.md),
                      OutlinedButton.icon(
                        onPressed: () => _sharePortalPack(context, repo, slots),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          side: BorderSide(
                              color: c.primary, width: c.borderWidth),
                        ),
                        icon: const Icon(Icons.folder_zip_outlined),
                        label: Text('Share portal pack ($savedCount files)'),
                      ),
                    ],
                    const SizedBox(height: Space.xl),
                  ],
                  right: [
                    for (final slot in slots)
                      Builder(
                        builder: (context) {
                          final latest = _latestForSlot(repo, slot.presetId);
                          final isWarn = latest != null &&
                              latest.complianceStatus != 'PASSED';
                          return _SlotCard(
                            slot: slot,
                            done: repo.isSlotDone(slot.presetId),
                            hasWarning: isWarn,
                            onTap: latest == null
                                ? () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            StudioEditorScreen(preset: slot)))
                                : () => _openSlotActions(
                                    context, repo, slot, latest),
                          );
                        },
                      ),
                  ],
                  footer: [
                    if (isSscLivePhoto) ...[
                      const SizedBox(height: Space.xs),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.camera_front_outlined,
                              size: 16, color: c.mutedInk),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              'Note: Official SSC CGL & CHSL portals capture your photograph live on their website/app, so only your signature and documents need resizing.',
                              style:
                                  AppText.caption.copyWith(color: c.mutedInk),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: Space.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 16, color: c.mutedInk),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text(
                            'SnapSpec is not affiliated with ${group.shortName} or any government body. '
                            'Always check the latest official notification before submitting.',
                            style: AppText.caption.copyWith(color: c.mutedInk),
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
  final bool hasWarning;
  final VoidCallback onTap;

  const _SlotCard({
    required this.slot,
    required this.done,
    required this.hasWarning,
    required this.onTap,
  });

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
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Pressable(
        child: Material(
          color: c.surface,
          borderRadius: Radii.lgAll,
          child: InkWell(
            borderRadius: Radii.lgAll,
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                borderRadius: Radii.lgAll,
                border: c.cardBorder(
                  done ? c.verified : (hasWarning ? c.warning : null),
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
                          : (hasWarning
                              ? c.warningWash
                              : c.tint(TintKey.blue).wash),
                      borderRadius: Radii.mdAll,
                    ),
                    child: Icon(
                      done
                          ? Icons.check_rounded
                          : (hasWarning ? Icons.warning_amber_rounded : _icon),
                      color: done
                          ? c.tint(TintKey.emerald).ink
                          : (hasWarning ? c.warning : c.tint(TintKey.blue).ink),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          slot.slotName,
                          style: AppText.bodyStrong.copyWith(color: c.ink),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          spec,
                          style: AppText.caption.copyWith(
                            color: c.mutedInk,
                            fontFeatures: AppType.numbers.fontFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Text(
                    done ? 'Redo' : (hasWarning ? 'Check' : 'Start'),
                    style: AppText.bodyStrong.copyWith(
                      fontWeight: FontWeight.w700,
                      color: done
                          ? c.mutedInk
                          : (hasWarning ? c.warning : c.primary),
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
