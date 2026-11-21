import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/ad_service.dart';
import '../../core/ads/reward_gate.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/page_header.dart';
import 'widgets/tool_common.dart';

/// Shows what a tool made, with Save and Share. One rewarded ad unlocks
/// both for everything on this screen (same rule as the Result screen).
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
  bool _unlocked = false;
  bool _exported = false;

  List<ToolOutput> get _outs => widget.outputs;
  bool get _allImages => _outs.every((o) => o.isImage);

  Future<bool> _ensureUnlocked(String action) async {
    if (_unlocked) return true;
    final ok = await RewardGate.run(context, ref, action: action);
    if (ok && mounted) setState(() => _unlocked = true);
    return ok;
  }

  String get _noun => _outs.length == 1
      ? (_outs.first.isPdf ? 'this PDF' : 'this image')
      : 'these ${_outs.length} files';

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await _ensureUnlocked('save $_noun')) return;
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
        _exported = true;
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
      if (!await _ensureUnlocked('share $_noun')) return;
      final files = await TempFiles.writeManyForShare(
          [for (final o in _outs) (o.name, o.bytes)]);
      await Share.shareXFiles([
        for (var i = 0; i < files.length; i++)
          XFile(files[i].path, mimeType: _outs[i].mime),
      ]);
      _exported = true;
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
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _exported) {
          ref.read(adServiceProvider).onExportCompleted();
        }
      },
      child: Scaffold(
        backgroundColor: c.canvas,
        appBar: SnapAppBar(title: widget.title),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(
                Space.xl, Space.md, Space.xl, Space.md),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(
                  top: BorderSide(color: c.border, width: c.borderWidth)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.primary,
                      foregroundColor: c.onPrimary,
                      disabledBackgroundColor: c.primaryWash,
                      disabledForegroundColor: c.mutedInk,
                      minimumSize: const Size.fromHeight(52),
                      shape: const RoundedRectangleBorder(
                          borderRadius: Radii.mdAll),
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
                      shape: const RoundedRectangleBorder(
                          borderRadius: Radii.mdAll),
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
          padding: const EdgeInsets.fromLTRB(
              Space.xl, Space.xs, Space.xl, Space.xxl),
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
            for (final o in _outs) _OutputTile(output: o),
            const AdBannerSlot(placement: BannerPlacement.inline),
          ],
        ),
      ),
    );
  }
}

class _OutputTile extends StatelessWidget {
  final ToolOutput output;
  const _OutputTile({required this.output});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Space.sm),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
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
                Text(formatBytes(output.bytes.length),
                    style: AppText.caption.copyWith(
                        color: c.mutedInk,
                        fontFeatures: AppType.numbers.fontFeatures)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
