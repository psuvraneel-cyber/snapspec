import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_service.dart';
import '../../core/ads/native_ad_card.dart';
import '../../core/database/document_repository.dart';
import '../../core/pdf/pdf_tools.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/fullscreen_preview.dart';
import '../../core/widgets/page_header.dart';
import '../../l10n/app_localizations.dart';
import '../../main.dart';
import '../../models/document_models.dart';
import '../../models/portal_preset.dart';
import '../studio_editor/studio_editor_screen.dart';
import '../tools/widgets/tool_common.dart';

enum _VaultFilter { all, photos, pdfs }

class VaultHistoryScreen extends ConsumerStatefulWidget {
  final VoidCallback? onGoHome;

  const VaultHistoryScreen({super.key, this.onGoHome});

  @override
  ConsumerState<VaultHistoryScreen> createState() => _VaultHistoryScreenState();
}

class _VaultHistoryScreenState extends ConsumerState<VaultHistoryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  _VaultFilter _filter = _VaultFilter.all;
  final Map<String, Future<Uint8List?>> _byteFutures = {};

  static String _formatDate(DateTime d) => formatDdMmYyyyHhMm(d);

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<Uint8List?> _bytesFor(DocumentRepository repo, DocumentVersion v) =>
      _byteFutures.putIfAbsent(v.versionId, () => repo.readOutput(v));

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: error ? TextStyle(color: c.onPrimary) : null,
        ),
        backgroundColor: error ? c.danger : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<Uint8List> _requireBytes(
      DocumentRepository repo, DocumentVersion v) async {
    final mem = await repo.readOutput(v);
    if (mem != null) return mem;
    final file = File(v.outputLocalUri);
    if (await file.exists()) return file.readAsBytes();
    throw StateError('File is no longer on this device');
  }

  Future<void> _share(DocumentRepository repo, DocumentVersion v) async {
    // Any ad was shown before the file was made, so sharing is free.
    try {
      final ext = v.outputMimeType == 'application/pdf' ? 'pdf' : 'jpg';
      String path = v.outputLocalUri;
      if (!await File(path).exists()) {
        final bytes = await _requireBytes(repo, v);
        path =
            (await TempFiles.writeForShare('${v.presetId}_fitted.$ext', bytes))
                .path;
      }
      final title = repo.documentFor(v)?.title ??
          repo.presetById(v.presetId)?.slotName ??
          'Fitted file';
      ref.read(adServiceProvider).suppressNextAppOpen();
      await Share.shareXFiles([XFile(path, mimeType: v.outputMimeType)],
          text: title);
    } catch (e) {
      _snack('Could not share: $e', error: true);
    }
  }

  Future<void> _saveToDevice(DocumentRepository repo, DocumentVersion v) async {
    try {
      final bytes = await _requireBytes(repo, v);
      final isPdf = v.outputMimeType == 'application/pdf';
      final safe = v.presetId.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      ref.read(adServiceProvider).suppressNextAppOpen();
      if (isPdf) {
        final saved = await FilePicker.saveFile(
          dialogTitle: 'Save PDF',
          fileName: '${safe}_snapspec.pdf',
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (saved != null) _snack('PDF saved to device');
      } else {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        await Gal.putImageBytes(bytes, name: '${safe}_snapspec');
        _snack('Saved to your Gallery');
      }
    } catch (e) {
      _snack('Could not save: $e', error: true);
    }
  }

  Future<void> _viewFile(
      DocumentRepository repo, DocumentVersion v, String title) async {
    try {
      final bytes = await _requireBytes(repo, v);
      if (!mounted) return;
      final isPdf = v.outputMimeType == 'application/pdf';
      int pages = 1;
      if (isPdf) {
        try {
          pages = await PdfTools.pageCount(bytes);
        } catch (_) {
          pages = 1;
        }
      }
      if (!mounted) return;
      await FullscreenPreviewDialog.show(
        context,
        title: title,
        bytes: bytes,
        isPdf: isPdf,
        totalPdfPages: pages,
      );
    } catch (e) {
      _snack('Could not open preview: $e', error: true);
    }
  }

  Future<void> _renameItem(DocumentRepository repo, DocumentRecord doc) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _RenameVaultDialog(initialTitle: doc.title),
    );
    if (next == null || next.isEmpty) return;
    await repo.renameDocument(doc.documentId, next);
  }

  Future<void> _confirmDelete(
      DocumentRepository repo, DocumentVersion v) async {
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
              backgroundColor: AppColors.of(context).danger,
              foregroundColor: AppColors.of(context).onPrimary,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      _byteFutures.remove(v.versionId);
      await repo.deleteVersion(v.versionId);
    }
  }

  Future<void> _openActions(
    DocumentRepository repo,
    DocumentVersion v,
    PortalPreset? preset,
    String title,
  ) async {
    final c = AppColors.of(context);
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
                title: const Text('View file'),
                onTap: () {
                  Navigator.pop(ctx);
                  _viewFile(repo, v, title);
                },
              ),
              ListTile(
                leading: Icon(Icons.download_outlined, color: c.primary),
                title: Text(v.outputMimeType == 'application/pdf'
                    ? 'Save PDF'
                    : 'Save to Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _saveToDevice(repo, v);
                },
              ),
              ListTile(
                leading: Icon(Icons.share_outlined, color: c.primary),
                title: const Text('Share'),
                onTap: () {
                  Navigator.pop(ctx);
                  _share(repo, v);
                },
              ),
              if (repo.documentFor(v) case final doc?)
                ListTile(
                  leading: Icon(Icons.edit_outlined, color: c.primary),
                  title: const Text('Rename'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _renameItem(repo, doc);
                  },
                ),
              if (preset != null)
                ListTile(
                  leading: Icon(Icons.tune, color: c.primary),
                  title: const Text('Redo in Studio'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => StudioEditorScreen(preset: preset),
                    ));
                  },
                ),
              ListTile(
                leading: Icon(Icons.delete_outline, color: c.danger),
                title: Text('Delete', style: TextStyle(color: c.danger)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDelete(repo, v);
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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final repo = ref.watch(documentRepositoryProvider);
    final c = AppColors.of(context);

    final containerBg = c.surface;

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final versions = repo.allVersions;
        final count = versions.length;
        final query = _searchCtrl.text.trim().toLowerCase();
        final filtered = versions.where((v) {
          final isPdf = v.outputMimeType == 'application/pdf';
          if (_filter == _VaultFilter.photos && isPdf) return false;
          if (_filter == _VaultFilter.pdfs && !isPdf) return false;
          if (query.isEmpty) return true;
          final preset = repo.presetById(v.presetId);
          final title = repo.documentFor(v)?.title ?? '';
          return title.toLowerCase().contains(query) ||
              (preset?.portalName.toLowerCase().contains(query) ?? false) ||
              (preset?.slotName.toLowerCase().contains(query) ?? false) ||
              v.presetId.toLowerCase().contains(query);
        }).toList();

        return Scaffold(
          backgroundColor: c.canvas,
          appBar: SnapAppBar(
            title: l10n?.verifiedVaultHistory ?? 'Your Vault',
            subtitle: '$count ${count == 1 ? 'file' : 'files'} on this phone',
          ),
          body: versions.isEmpty
              ? EmptyState(
                  icon: Icons.folder_special_outlined,
                  title: 'Nothing saved yet',
                  message:
                      'Files you save or share are kept here so you can share them again.',
                  actionLabel: widget.onGoHome != null
                      ? 'Fit your first document'
                      : null,
                  onAction: widget.onGoHome,
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final sidePad = math.max(
                      Space.md,
                      (constraints.maxWidth - AppBreakpoints.maxContentWidth) /
                          2,
                    );
                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                          sidePad, Space.md, sidePad, Space.xxl),
                      children: [
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Search saved files…',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _searchCtrl.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () =>
                                        setState(() => _searchCtrl.clear()),
                                    icon: const Icon(Icons.close),
                                  ),
                            filled: true,
                            fillColor: c.surface,
                            border: OutlineInputBorder(
                              borderRadius: Radii.mdAll,
                              borderSide: BorderSide(
                                  color: c.border, width: c.borderWidth),
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.sm),
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.xs,
                          children: [
                            for (final f in [
                              (filter: _VaultFilter.all, label: 'All'),
                              (filter: _VaultFilter.photos, label: 'Photos'),
                              (filter: _VaultFilter.pdfs, label: 'PDFs'),
                            ])
                              ChoiceChip(
                                label: Text(
                                  f.label,
                                  style: AppText.caption.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color:
                                        _filter == f.filter ? c.primary : c.ink,
                                  ),
                                ),
                                selected: _filter == f.filter,
                                selectedColor: c.primaryWash,
                                backgroundColor: c.surface,
                                side: BorderSide(
                                  color: _filter == f.filter
                                      ? c.primary
                                      : c.border,
                                  width: c.borderWidth,
                                ),
                                onSelected: (_) =>
                                    setState(() => _filter = f.filter),
                              ),
                          ],
                        ),
                        const SizedBox(height: Space.md),
                        if (filtered.isEmpty)
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(vertical: Space.xxl),
                            child: Column(
                              children: [
                                Text(
                                  'No matching files in your Vault',
                                  style:
                                      AppText.bodyStrong.copyWith(color: c.ink),
                                ),
                                const SizedBox(height: Space.xs),
                                TextButton(
                                  onPressed: () => setState(() {
                                    _searchCtrl.clear();
                                    _filter = _VaultFilter.all;
                                  }),
                                  child: const Text('Clear filters'),
                                ),
                              ],
                            ),
                          ),
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0 && i % 6 == 0)
                            const NativeAdCard(
                              size: NativeCardSize.small,
                              margin: EdgeInsets.symmetric(vertical: Space.md),
                            ),
                          Dismissible(
                            key: ValueKey('vault-${filtered[i].versionId}'),
                            direction: DismissDirection.endToStart,
                            confirmDismiss: (_) async {
                              await _confirmDelete(repo, filtered[i]);
                              return false;
                            },
                            background: Container(
                              margin: const EdgeInsets.only(bottom: Space.sm),
                              padding: const EdgeInsets.only(right: Space.xl),
                              alignment: Alignment.centerRight,
                              decoration: BoxDecoration(
                                color: c.danger,
                                borderRadius: Radii.smAll,
                              ),
                              child: Icon(Icons.delete_outline_rounded,
                                  color: c.onPrimary),
                            ),
                            child: _VaultItemCard(
                              version: filtered[i],
                              preset: repo.presetById(filtered[i].presetId),
                              title: repo.documentFor(filtered[i])?.title ??
                                  repo
                                      .presetById(filtered[i].presetId)
                                      ?.portalName ??
                                  'Saved file',
                              bytesFuture: _bytesFor(repo, filtered[i]),
                              dateLabel: _formatDate(filtered[i].createdAt),
                              containerBg: containerBg,
                              onTap: () => _openActions(
                                repo,
                                filtered[i],
                                repo.presetById(filtered[i].presetId),
                                repo.documentFor(filtered[i])?.title ??
                                    repo
                                        .presetById(filtered[i].presetId)
                                        ?.portalName ??
                                    'Saved file',
                              ),
                              onShare: () => _share(repo, filtered[i]),
                              onDelete: () => _confirmDelete(repo, filtered[i]),
                            ),
                          ),
                        ],
                        const NativeAdCard(size: NativeCardSize.small),
                      ],
                    );
                  },
                ),
        );
      },
    );
  }
}

class _VaultItemCard extends StatelessWidget {
  final DocumentVersion version;
  final PortalPreset? preset;
  final String title;
  final Future<Uint8List?> bytesFuture;
  final String dateLabel;
  final Color containerBg;
  final VoidCallback onTap;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  const _VaultItemCard({
    required this.version,
    required this.preset,
    required this.title,
    required this.bytesFuture,
    required this.dateLabel,
    required this.containerBg,
    required this.onTap,
    required this.onShare,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final passed = version.complianceStatus == 'PASSED';
    final isPdf = version.outputMimeType == 'application/pdf';
    final subtitle = preset?.slotName ?? 'Custom document';
    final dims = (version.outputWidthPx > 0 && version.outputHeightPx > 0)
        ? ' • ${version.outputWidthPx}×${version.outputHeightPx} px'
        : '';
    final dpi = version.outputDpi > 0 ? ' • ${version.outputDpi} DPI' : '';
    final specSummary = isPdf
        ? '${version.outputSizeKb.toStringAsFixed(1)} KB • PDF'
        : '${version.outputSizeKb.toStringAsFixed(1)} KB$dims$dpi';

    return Semantics(
      label:
          '$title, $subtitle, ${version.outputSizeKb.toStringAsFixed(1)} kilobytes',
      child: Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Material(
          color: containerBg,
          shape: RoundedRectangleBorder(
            borderRadius: Radii.smAll,
            side: BorderSide(color: c.border, width: c.borderWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.md, Space.md, Space.xs, Space.md),
              child: Row(
                children: [
                  FutureBuilder<Uint8List?>(
                    future: bytesFuture,
                    builder: (context, snap) {
                      final bytes = snap.data;
                      if (bytes != null) {
                        return Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            borderRadius: Radii.smAll,
                            border: Border.all(
                                color: c.border, width: c.borderWidth),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: isPdf
                              ? PdfPageThumb(pdf: bytes, page: 0, maxSide: 120)
                              : Image.memory(
                                  bytes,
                                  fit: BoxFit.cover,
                                  cacheWidth: 120,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.image_outlined,
                                    color: c.mutedInk,
                                  ),
                                ),
                        );
                      }
                      return Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: passed ? c.verifiedWash : c.warningWash,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          passed ? Icons.verified : Icons.warning_amber_rounded,
                          color: passed ? c.verified : c.warning,
                          size: 20,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                          subtitle,
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          '$specSummary\n$dateLabel • ${passed ? 'Passed' : 'Check warnings'}',
                          style: AppText.caption.copyWith(
                            color: passed ? c.mutedInk : c.warning,
                            fontFeatures: AppType.numbers.fontFeatures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Share again',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: onShare,
                  ),
                  if (!(MediaQuery.sizeOf(context).width < 340 &&
                      MediaQuery.textScalerOf(context).scale(1) >= 1.8))
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: onDelete,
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

class _RenameVaultDialog extends StatefulWidget {
  final String initialTitle;
  const _RenameVaultDialog({required this.initialTitle});

  @override
  State<_RenameVaultDialog> createState() => _RenameVaultDialogState();
}

class _RenameVaultDialogState extends State<_RenameVaultDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialTitle);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename saved file'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (val) => Navigator.pop(context, val.trim()),
        decoration: const InputDecoration(
          labelText: 'Title',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
            child: const Text('Save')),
      ],
    );
  }
}
