import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/reward_gate.dart';
import '../../core/database/document_repository.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_header.dart';
import '../../l10n/app_localizations.dart';
import '../../main.dart';
import '../../models/document_models.dart';

class VaultHistoryScreen extends ConsumerWidget {
  const VaultHistoryScreen({super.key});

  static String _formatDate(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _share(BuildContext context, WidgetRef ref,
      DocumentRepository repo, DocumentVersion v) async {
    // Files kept with "Keep in Vault only" were never unlocked: they need the
    // same rewarded ad as a fresh save/share.
    if (!v.exportUnlocked) {
      final ok = await RewardGate.run(context, ref, action: 'share this file');
      if (!ok) return;
      await repo.markUnlocked(v.versionId);
    }
    try {
      final ext = v.outputMimeType == 'application/pdf' ? 'pdf' : 'jpg';
      String path = v.outputLocalUri;
      if (!await File(path).exists()) {
        final bytes = await repo.readOutput(v);
        if (bytes == null) throw StateError('File is no longer on this device');
        final tmp = await getTemporaryDirectory();
        path = '${tmp.path}/${v.presetId}_fitted.$ext';
        await File(path).writeAsBytes(bytes);
      }
      final title = repo.documentFor(v)?.title ?? v.presetId;
      await Share.shareXFiles([XFile(path, mimeType: v.outputMimeType)],
          text: title);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not share: $e'),
            backgroundColor: AppColors.of(context).danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, DocumentRepository repo, DocumentVersion v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete from vault?'),
        content: const Text(
            'The fitted file will be removed from this device. This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.of(context).danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await repo.deleteVersion(v.versionId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final repo = ref.watch(documentRepositoryProvider);
    final c = AppColors.of(context);

    final containerBg = c.surface;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final versions = repo.allVersions;
        final count = versions.length;
        return Scaffold(
          backgroundColor: c.canvas,
          appBar: SnapAppBar(
            title: l10n?.verifiedVaultHistory ?? 'Your Vault',
            subtitle: '$count ${count == 1 ? 'file' : 'files'} on this phone',
          ),
          body: versions.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xxxl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(Space.xl),
                          decoration: BoxDecoration(
                            color: c.primaryWash,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.shield_outlined,
                              size: 48, color: c.primary),
                        ),
                        const SizedBox(height: Space.lg),
                        Text(
                          'No shrunk documents saved yet.',
                          style: AppText.section.copyWith(color: c.ink),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.sm),
                        Text(
                          'Select any exam preset on the home screen to shrink, verify, and save your documents.',
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(Space.md),
                  itemCount: versions.length + 1,
                  itemBuilder: (context, index) {
                    // Banner after the first item (or alone if the list is short),
                    // spaced away from the share / delete buttons.
                    if (index == (versions.isEmpty ? 0 : 1)) {
                      return const AdBannerSlot(
                          placement: BannerPlacement.inline);
                    }
                    final v = versions[index > 1 ? index - 1 : index];
                    final bool passed = v.complianceStatus == 'PASSED';
                    final title = repo.documentFor(v)?.title;

                    return Semantics(
                      label:
                          'Document version for preset ${v.presetId}, size ${v.outputSizeKb.toStringAsFixed(1)} kilobytes, ${v.outputWidthPx} by ${v.outputHeightPx} pixels, ${v.outputDpi} DPI',
                      child: Container(
                        margin: const EdgeInsets.only(bottom: Space.sm),
                        padding: const EdgeInsets.fromLTRB(
                            Space.md, Space.md, Space.xs, Space.md),
                        decoration: BoxDecoration(
                          color: containerBg,
                          borderRadius: Radii.smAll,
                          border: c.cardBorder(),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(Space.sm),
                              decoration: BoxDecoration(
                                color: passed ? c.verifiedWash : c.warningWash,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                passed
                                    ? Icons.verified
                                    : Icons.warning_amber_rounded,
                                color: passed ? c.verified : c.warning,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: Space.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (title != null)
                                    Text(
                                      title,
                                      style: AppText.bodyStrong.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  Text(
                                    'Preset: ${v.presetId}',
                                    style: (title == null
                                            ? AppText.bodyStrong
                                            : AppText.caption)
                                        .copyWith(
                                      color: title == null ? c.ink : c.mutedInk,
                                    ),
                                  ),
                                  const SizedBox(height: Space.xs),
                                  Text(
                                    '${v.outputSizeKb.toStringAsFixed(1)} KB • ${v.outputWidthPx}×${v.outputHeightPx} px • ${v.outputDpi} DPI\n${_formatDate(v.createdAt)} • ${passed ? 'Passed' : 'Check warnings'}',
                                    style: AppText.caption.copyWith(
                                      color: c.mutedInk,
                                      fontFeatures:
                                          AppType.numbers.fontFeatures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Share again',
                              icon: const Icon(Icons.share_outlined),
                              onPressed: () => _share(context, ref, repo, v),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _confirmDelete(context, repo, v),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
