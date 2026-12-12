import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/pdf/pdf_tools.dart';
import '../../core/providers.dart';
import '../../core/security/file_validator.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/page_header.dart';
import '../../models/document_models.dart';
import 'widgets/tool_common.dart';

/// Shows what a tool made, with Save and Share. Any ad was shown before the
/// file was made, so saving and sharing are free.
class ToolOutputScreen extends ConsumerStatefulWidget {
  final String title;
  final String summary;
  final List<ToolOutput> outputs;
  final List<String> warnings;

  const ToolOutputScreen({
    super.key,
    required this.title,
    required this.summary,
    required this.outputs,
    this.warnings = const [],
  });

  @override
  ConsumerState<ToolOutputScreen> createState() => _ToolOutputScreenState();
}

class _ToolOutputScreenState extends ConsumerState<ToolOutputScreen> {
  bool _busy = false;
  bool _savedToVault = false;
  late final List<ToolOutput> _outs = [...widget.outputs];

  bool get _hasVaultable => _outs.any((o) => o.isPdf || o.isImage);

  Future<void> _renameAt(int index) async {
    final current = _outs[index];
    final dot = current.name.lastIndexOf('.');
    final stem = dot > 0 ? current.name.substring(0, dot) : current.name;
    final ext = dot > 0 ? current.name.substring(dot) : '';
    final nextStem = await showDialog<String>(
      context: context,
      builder: (_) => _RenameFileDialog(initialStem: stem, ext: ext),
    );
    if (nextStem == null || nextStem.isEmpty || !mounted) return;
    final safeName = FileInputValidator.sanitizeExportFilename('$nextStem$ext');
    setState(() {
      _outs[index] = ToolOutput(safeName, current.bytes, current.mime);
    });
  }

  Future<void> _preview(ToolOutput output) async {
    int pdfPages = 1;
    if (output.isPdf) {
      try {
        pdfPages = await PdfTools.pageCount(output.bytes, name: output.name);
      } catch (_) {
        pdfPages = 1;
      }
    }
    if (!mounted) return;
    var page = 0;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final c = AppColors.of(ctx);
          return Dialog.fullscreen(
            backgroundColor: c.canvas,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: Space.md, vertical: Space.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            output.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.section.copyWith(color: c.ink),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close preview',
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close, color: c.ink),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: output.isImage
                        ? InteractiveViewer(
                            minScale: 1.0,
                            maxScale: 6.0,
                            child: Center(
                              child: Image.memory(
                                output.bytes,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                              ),
                            ),
                          )
                        : output.isPdf
                            ? InteractiveViewer(
                                minScale: 1.0,
                                maxScale: 5.0,
                                child: Center(
                                  child: PdfPageThumb(
                                    key: ValueKey('out_prev_$page'),
                                    pdf: output.bytes,
                                    page: page,
                                    maxSide: 900,
                                  ),
                                ),
                              )
                            : SingleChildScrollView(
                                padding: const EdgeInsets.all(Space.lg),
                                child: SelectableText(
                                  utf8.decode(output.bytes,
                                      allowMalformed: true),
                                  style: AppText.body.copyWith(color: c.ink),
                                ),
                              ),
                  ),
                  if (output.isPdf && pdfPages > 1)
                    Padding(
                      padding: const EdgeInsets.all(Space.md),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed:
                                page > 0 ? () => setModal(() => page--) : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Space.md),
                            child: Text(
                              '${page + 1} / $pdfPages',
                              style: AppText.numbers.copyWith(color: c.ink),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: page + 1 < pdfPages
                                ? () => setModal(() => page++)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveToVault() async {
    if (_busy || _savedToVault) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(documentRepositoryProvider);
      const uuid = Uuid();
      var saved = 0;
      for (final o in _outs) {
        if (!o.isPdf && !o.isImage) continue;
        final docId = uuid.v4();
        final verId = uuid.v4();
        await repo.saveDocumentVersion(
          DocumentRecord(
            documentId: docId,
            title: o.name,
            sourceMimeType: o.mime,
            originalLocalUri: o.name,
            originalSizeBytes: o.bytes.lengthInBytes,
            sha256Checksum: sha256.convert(o.bytes).toString(),
            createdAt: DateTime.now(),
          ),
          DocumentVersion(
            versionId: verId,
            documentId: docId,
            presetId: 'tool_output',
            versionNumber: 1,
            outputLocalUri: 'pending',
            outputMimeType: o.mime,
            outputSizeBytes: o.bytes.lengthInBytes,
            targetMinKb: 0,
            targetMaxKb: (o.bytes.lengthInBytes / 1024).ceil(),
            outputWidthPx: 0,
            outputHeightPx: 0,
            outputDpi: 0,
            jpegQualityApplied: 90,
            paddingBytesAdded: 0,
            whiteBgFilterApplied: false,
            complianceStatus:
                widget.warnings.isEmpty ? 'PASSED' : 'FALLBACK_WARNING',
            processingDurationMs: 0,
            createdAt: DateTime.now(),
            exportUnlocked: true,
          ),
          outputBytes: o.bytes,
        );
        saved++;
      }
      if (mounted) {
        setState(() => _savedToVault = true);
        showToolSnack(
          context,
          saved == 1
              ? 'Saved to your Vault.'
              : '$saved files saved to your Vault.',
        );
      }
    } catch (e) {
      if (mounted) {
        showToolSnack(context, 'Could not save to Vault: $e', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _allImages => _outs.every((o) => o.isImage);

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      var saved = 0;
      if (_allImages) {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        for (final o in _outs) {
          final dot = o.name.lastIndexOf('.');
          await Gal.putImageBytes(o.bytes,
              name: dot > 0 ? o.name.substring(0, dot) : o.name);
          saved++;
        }
        if (mounted) {
          showToolSnack(
              context,
              saved == 1
                  ? 'Saved to your Gallery.'
                  : '$saved images saved to your Gallery.');
        }
      } else {
        for (final o in _outs) {
          final ext = o.name.contains('.') ? o.name.split('.').last : 'pdf';
          final path = await FilePicker.saveFile(
            dialogTitle: 'Save ${o.name}',
            fileName: o.name,
            type: FileType.custom,
            allowedExtensions: [ext],
            bytes: o.bytes,
          );
          if (path == null) break; // cancelled: stop asking for the rest
          saved++;
        }
        if (mounted && saved > 0) {
          showToolSnack(
              context, saved == 1 ? 'File saved.' : '$saved files saved.');
        }
      }
      if (saved > 0) {
        HapticFeedback.mediumImpact();
      }
    } catch (e) {
      if (mounted) {
        showToolSnack(context, 'Could not save: $e', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final files = await TempFiles.writeManyForShare(
          [for (final o in _outs) (o.name, o.bytes)]);
      await Share.shareXFiles([
        for (var i = 0; i < files.length; i++)
          XFile(files[i].path, mimeType: _outs[i].mime),
      ]);
    } catch (e) {
      if (mounted) showToolSnack(context, 'Could not share: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final total = _outs.fold<int>(0, (s, o) => s + o.bytes.length);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(title: widget.title),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding:
              const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.md),
          decoration: BoxDecoration(
            color: c.surface,
            border:
                Border(top: BorderSide(color: c.border, width: c.borderWidth)),
          ),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    disabledBackgroundColor: _busy ? c.primary : c.primaryWash,
                    disabledForegroundColor: _busy ? c.onPrimary : c.mutedInk,
                    minimumSize: const Size.fromHeight(52),
                    shape:
                        const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                  ),
                  icon: Icon(_allImages
                      ? Icons.add_photo_alternate_outlined
                      : Icons.download_outlined),
                  label: Text(_allImages ? 'Save to Gallery' : 'Save'),
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _share,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    side: BorderSide(color: c.primary, width: c.borderWidth),
                    shape:
                        const RoundedRectangleBorder(borderRadius: Radii.mdAll),
                  ),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
        children: [
          Container(
            padding: const EdgeInsets.all(Space.lg),
            decoration: BoxDecoration(
              color: widget.warnings.isEmpty ? c.verifiedWash : c.warningWash,
              borderRadius: Radii.xlAll,
            ),
            child: Row(
              children: [
                Icon(
                    widget.warnings.isEmpty
                        ? Icons.check_circle
                        : Icons.error_outline,
                    color: widget.warnings.isEmpty ? c.verified : c.warning,
                    size: 36),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.summary,
                          style: AppText.bodyStrong.copyWith(
                              color: c.ink, fontWeight: FontWeight.w700)),
                      Text(
                          '${_outs.length} file${_outs.length == 1 ? '' : 's'} · ${formatBytes(total)}',
                          style: AppText.caption.copyWith(color: c.mutedInk)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final w in widget.warnings)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 18, color: c.warning),
                  const SizedBox(width: Space.sm),
                  Expanded(
                      child: Text(w,
                          style: AppText.caption.copyWith(color: c.ink))),
                ],
              ),
            ),
          const SizedBox(height: Space.lg),
          for (var i = 0; i < _outs.length; i++)
            _OutputTile(
              output: _outs[i],
              onTap: () => _preview(_outs[i]),
              onRename: () => _renameAt(i),
            ),
          if (_hasVaultable) ...[
            const SizedBox(height: Space.sm),
            OutlinedButton.icon(
              onPressed: (_busy || _savedToVault) ? null : _saveToVault,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                side: BorderSide(color: c.border, width: c.borderWidth),
              ),
              icon: Icon(_savedToVault
                  ? Icons.check_circle_outline
                  : Icons.folder_special_outlined),
              label: Text(_savedToVault ? 'Saved in Vault' : 'Keep in Vault'),
            ),
          ],
        ],
      ),
    );
  }
}

class _OutputTile extends StatelessWidget {
  final ToolOutput output;
  final VoidCallback onTap;
  final VoidCallback onRename;

  const _OutputTile({
    required this.output,
    required this.onTap,
    required this.onRename,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Space.sm),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding:
              const EdgeInsets.fromLTRB(Space.md, Space.md, Space.xs, Space.md),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: Radii.smAll,
                child: SizedBox(
                  width: 56,
                  height: 72,
                  child: output.isImage
                      ? Image.memory(output.bytes,
                          fit: BoxFit.cover, cacheWidth: 168)
                      : output.isPdf
                          ? PdfPageThumb(pdf: output.bytes, page: 0)
                          : Container(
                              color: c.primaryWash,
                              child: Icon(Icons.description_outlined,
                                  color: c.primary),
                            ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(output.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(color: c.ink)),
                    Text('${formatBytes(output.bytes.length)} · Tap to preview',
                        style: AppText.caption.copyWith(
                            color: c.mutedInk,
                            fontFeatures: AppType.numbers.fontFeatures)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Rename ${output.name}',
                icon: Icon(Icons.edit_outlined, color: c.mutedInk),
                onPressed: onRename,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameFileDialog extends StatefulWidget {
  final String initialStem;
  final String ext;

  const _RenameFileDialog({required this.initialStem, required this.ext});

  @override
  State<_RenameFileDialog> createState() => _RenameFileDialogState();
}

class _RenameFileDialogState extends State<_RenameFileDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialStem);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename file'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'File name',
          suffixText: widget.ext,
          border: const OutlineInputBorder(),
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
