import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/ads/ad_service.dart';
import '../../core/ads/native_ad_card.dart';
import '../../core/ads/rewarded_interstitial_prompt.dart';
import '../../core/legal.dart';
import '../../core/providers.dart';
import '../gate/internet_gate.dart';
import '../portal/spec_card_share.dart';
import '../studio_editor/studio_editor_screen.dart';
import '../tools/widgets/next_step_strip.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/binary_kb_compressor.dart';
import '../../core/utils/compliance_checker.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/fullscreen_preview.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../models/document_models.dart';
import '../../models/portal_preset.dart';
import '../tools/widgets/tool_common.dart';

/// Result: what the fitted file really measures, plus save / share.
class VerificationReportScreen extends ConsumerStatefulWidget {
  final PortalPreset preset;
  final ShrinkResult result;
  final int? sourceSizeBytes;
  final String? sourceFileName;
  final String? slateText;
  final bool whiteBgFilterApplied;
  final Uint8List? sourcePreviewBytes;

  /// The uploaded PDF already fitted and was kept byte-for-byte.
  final bool keptOriginal;

  const VerificationReportScreen({
    super.key,
    required this.preset,
    required this.result,
    this.sourceSizeBytes,
    this.sourceFileName,
    this.slateText,
    this.whiteBgFilterApplied = false,
    this.sourcePreviewBytes,
    this.keptOriginal = false,
  });

  @override
  ConsumerState<VerificationReportScreen> createState() =>
      _VerificationReportScreenState();
}

class _VerificationReportScreenState
    extends ConsumerState<VerificationReportScreen> {
  /// File checks plus the engine's visible-quality warnings: a file that
  /// fits the rules but looks bad (or lost a page) is not a clean pass.
  late final ComplianceReport _report = ComplianceReport([
    ...ComplianceChecker.check(widget.preset, widget.result.outputBytes).checks,
    for (final w in widget.result.qualityWarnings)
      ComplianceCheck('Quality', w, false),
  ]);

  bool _busy = false;
  bool _inVault = false;

  PortalPreset get preset => widget.preset;
  ShrinkResult get result => widget.result;
  bool get _isPdf => preset.docFormat.toUpperCase() == 'PDF';

  String get _fileName {
    final ext = _isPdf ? 'pdf' : 'jpg';
    final safe = preset.presetId.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    return '${safe}_snapspec.$ext';
  }

  void _snack(String text, {bool error = false}) {
    if (!mounted) return;
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        text,
        style: error ? TextStyle(color: c.onPrimary) : null,
      ),
      backgroundColor: error ? c.danger : null,
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Keeps the result in the Vault (once). Exporting counts as finishing the
  /// slot, so the portal checklist and "Continue" card stay accurate.
  Future<bool> _keepInVault() async {
    if (_inVault) return true;
    const uuid = Uuid();
    final docId = uuid.v4();
    final verId = uuid.v4();
    final mime = _isPdf ? 'application/pdf' : 'image/jpeg';
    try {
      await ref.read(documentRepositoryProvider).saveDocumentVersion(
            DocumentRecord(
              documentId: docId,
              title: '${preset.portalName} - ${preset.slotName}',
              sourceMimeType: mime,
              originalLocalUri: widget.sourceFileName ?? 'not_retained',
              originalSizeBytes:
                  widget.sourceSizeBytes ?? result.outputBytes.lengthInBytes,
              sha256Checksum: sha256.convert(result.outputBytes).toString(),
              createdAt: DateTime.now(),
            ),
            DocumentVersion(
              versionId: verId,
              documentId: docId,
              presetId: preset.presetId,
              versionNumber: 1,
              outputLocalUri: 'pending',
              outputMimeType: mime,
              outputSizeBytes: result.outputBytes.lengthInBytes,
              targetMinKb: preset.minSizeKb,
              targetMaxKb: preset.maxSizeKb,
              outputWidthPx: result.width,
              outputHeightPx: result.height,
              outputDpi: result.dpi,
              jpegQualityApplied: result.appliedQuality,
              paddingBytesAdded: result.paddedBytesCount,
              slateTextApplied: widget.slateText,
              whiteBgFilterApplied: widget.whiteBgFilterApplied,
              complianceStatus:
                  _report.allPassed ? 'PASSED' : 'FALLBACK_WARNING',
              processingDurationMs: result.durationMs,
              createdAt: DateTime.now(),
              exportUnlocked: true,
            ),
            outputBytes: result.outputBytes,
          );
      if (mounted) setState(() => _inVault = true);
      return true;
    } catch (e) {
      _snack('Could not keep a copy in your Vault: $e', error: true);
      return false;
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      ref.read(adServiceProvider).suppressNextAppOpen();
      if (_isPdf) {
        final path = await FilePicker.saveFile(
          dialogTitle: 'Save PDF',
          fileName: _fileName,
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: result.outputBytes,
        );
        if (path == null) return; // cancelled
        await _keepInVault();
        HapticFeedback.mediumImpact();
        _snack('PDF saved. A copy is also in your Vault.');
      } else {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        await Gal.putImageBytes(result.outputBytes,
            name: _fileName.replaceAll('.jpg', ''));
        await _keepInVault();
        HapticFeedback.mediumImpact();
        _snack('Saved to your Gallery. A copy is also in your Vault.');
      }
    } catch (e) {
      _snack(
          _isPdf
              ? 'Could not save the PDF: $e'
              : 'Could not save to Gallery (permission denied?). Try Share instead.',
          error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      ref.read(adServiceProvider).suppressNextAppOpen();
      final file = await TempFiles.writeForShare(_fileName, result.outputBytes);
      await _keepInVault();
      await Share.shareXFiles(
        [XFile(file.path, mimeType: _isPdf ? 'application/pdf' : 'image/jpeg')],
        text: '${preset.portalName} - ${preset.slotName}',
      );
    } catch (e) {
      _snack('Could not share: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : '${(bytes / 1024).toStringAsFixed(1)} KB';

  /// "2.4 MB → 22.0 KB · 413 × 531 px", measured from the real files.
  String _statsLine() {
    final out = result.outputBytes;
    final parts = <String>[
      widget.sourceSizeBytes != null && !widget.keptOriginal
          ? '${_size(widget.sourceSizeBytes!)} → ${_size(out.lengthInBytes)}'
          : _size(out.lengthInBytes),
    ];
    if (_isPdf) {
      final pages = ComplianceChecker.pdfStructure(out).pageCount;
      if (pages != null) parts.add('$pages page${pages == 1 ? '' : 's'}');
    } else {
      final dims = ComplianceChecker.jpegDimensions(out);
      if (dims != null) parts.add('${dims.$1} × ${dims.$2} px');
    }
    return parts.join('  ·  ');
  }

  Future<void> _vaultOnly() async {
    if (await _keepInVault()) _snack('Kept in your Vault.');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ok = _report.allPassed;

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: const SnapAppBar(title: 'Result'),
      bottomNavigationBar: AdaptiveBottomBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.primary,
                      foregroundColor: c.onPrimary,
                      minimumSize: const Size.fromHeight(52),
                      shape: const RoundedRectangleBorder(
                          borderRadius: Radii.mdAll),
                    ),
                    icon: Icon(_isPdf
                        ? Icons.download_outlined
                        : Icons.add_photo_alternate_outlined),
                    label: Text(
                      _isPdf ? 'Save PDF' : 'Save photo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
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
            TextButton(
              onPressed: (_busy || _inVault) ? null : _vaultOnly,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(_inVault ? 'In your Vault' : 'Keep in Vault only'),
            ),
          ],
        ),
      ),
      body: AdaptiveTwoPane(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
        left: [
          _ResultHero(
            ok: ok,
            title: !ok
                ? 'Some checks need your attention'
                : _isPdf
                    ? 'Size, format and pages match the portal rules'
                    : 'Size, pixels and format match the portal rules',
            stats: _statsLine(),
            savedPercent: (!widget.keptOriginal &&
                    widget.sourceSizeBytes != null &&
                    widget.sourceSizeBytes! > 0 &&
                    result.outputBytes.lengthInBytes < widget.sourceSizeBytes!)
                ? (((widget.sourceSizeBytes! -
                                result.outputBytes.lengthInBytes) *
                            100) /
                        widget.sourceSizeBytes!)
                    .round()
                : null,
          ),
          const SizedBox(height: Space.lg),
          Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: Radii.xlAll,
              border: c.cardBorder(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(preset.portalName,
                    style: AppText.caption.copyWith(color: c.mutedInk)),
                Text(
                  preset.slotName,
                  style: AppText.bodyStrong
                      .copyWith(fontWeight: FontWeight.w700, color: c.ink),
                ),
                const SizedBox(height: Space.md),
                Center(
                  child: _InteractivePreview(
                    isPdf: _isPdf,
                    title: preset.slotName,
                    result: result,
                    sourcePreviewBytes: widget.sourcePreviewBytes,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
        ],
        right: [
          Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: Radii.xlAll,
              border: c.cardBorder(),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final check in _report.checks) _CheckRow(check: check),
              ],
            ),
          ),
          if (!ok) ...[
            const SizedBox(height: Space.md),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.tune),
              label: const Text('Adjust in Studio'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: c.ink,
                side: BorderSide(color: c.border, width: c.borderWidth),
                shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
              ),
            ),
          ],
          const SizedBox(height: Space.md),
          if (widget.keptOriginal)
            const _Note(
                text:
                    'Your PDF already fitted, so it was kept exactly as you uploaded it.'),
          _Note(
            text: _isPdf
                ? 'We check the file itself. Please open it once to make sure every page is readable.'
                : 'We check the file itself. We can\'t judge your face, background or signature — have a look before you upload.',
          ),
          if (!preset.isVerified)
            const _Note(
                text:
                    'These portal sizes are from our catalogue. Confirm them in the official notice.'),
          if (ok &&
              ref.watch(settingsRestoredProvider) &&
              !ref.watch(ratingPromptDoneProvider)) ...[
            const SizedBox(height: Space.md),
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: Radii.lgAll,
                border: c.cardBorder(c.primary),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All checks passed! Finding SnapSpec helpful?',
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    'A quick Play Store review helps other students find offline privacy-first tools.',
                    style: AppText.caption.copyWith(color: c.mutedInk),
                  ),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.xs,
                    children: [
                      FilledButton.icon(
                        onPressed: () {
                          ref.read(ratingPromptDoneProvider.notifier).state =
                              true;
                          Legal.open(context, SpecCardShare.playStoreUrl);
                        },
                        icon: const Icon(Icons.star_outline, size: 18),
                        label: const Text('Rate on Play Store'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.read(adServiceProvider).suppressNextAppOpen();
                          Share.share(
                            'SnapSpec resizes exam photos, signatures & PDFs on your phone with zero uploads: ${SpecCardShare.playStoreUrl}',
                          );
                        },
                        icon: const Icon(Icons.share_outlined, size: 18),
                        label: const Text('Share app'),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(ratingPromptDoneProvider.notifier)
                            .state = true,
                        child: const Text('Not now'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          _PortalUpNextCard(preset: preset),
          NextStepStrip(
            currentTitle: _isPdf ? 'Compress PDF' : 'Resize photo',
            outputs: [
              ToolOutput(
                _fileName,
                result.outputBytes,
                _isPdf ? 'application/pdf' : 'image/jpeg',
              ),
            ],
          ),
          const BonusUseCard(),
          const NativeAdCard(size: NativeCardSize.small),
        ],
      ),
    );
  }
}

class _InteractivePreview extends StatefulWidget {
  final bool isPdf;
  final String title;
  final ShrinkResult result;
  final Uint8List? sourcePreviewBytes;

  const _InteractivePreview({
    required this.isPdf,
    required this.title,
    required this.result,
    this.sourcePreviewBytes,
  });

  @override
  State<_InteractivePreview> createState() => _InteractivePreviewState();
}

class _InteractivePreviewState extends State<_InteractivePreview> {
  int _page = 0;

  void _openPdfModal(BuildContext context, int totalPages) {
    FullscreenPreviewDialog.show(
      context,
      title: widget.title,
      bytes: widget.result.outputBytes,
      isPdf: true,
      initialPage: _page,
      totalPdfPages: totalPages,
    );
  }

  void _openImageModal(BuildContext context) {
    FullscreenPreviewDialog.show(
      context,
      title: widget.sourcePreviewBytes != null
          ? 'Before / After inspection'
          : 'Fitted preview',
      bytes: widget.result.outputBytes,
      beforeBytes: widget.sourcePreviewBytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    if (widget.isPdf) {
      final totalPages = (widget.result.pageCount ?? 1).clamp(1, 9999);
      final currentPage = _page.clamp(0, totalPages - 1);
      return Column(
        children: [
          Semantics(
            button: true,
            label: 'Inspect PDF page ${currentPage + 1}',
            child: InkWell(
              onTap: () => _openPdfModal(context, totalPages),
              borderRadius: Radii.mdAll,
              child: Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: c.primaryWash,
                  borderRadius: Radii.mdAll,
                  border: Border.all(color: c.border, width: c.borderWidth),
                ),
                clipBehavior: Clip.antiAlias,
                child: PdfPageThumb(
                  key: ValueKey('report_pdf_$currentPage'),
                  pdf: widget.result.outputBytes,
                  page: currentPage,
                  maxSide: 420,
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (totalPages > 1)
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: currentPage > 0
                      ? () => setState(() => _page = currentPage - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
              Flexible(
                child: Text(
                  widget.result.pageCount == null
                      ? 'PDF ready • Tap to inspect'
                      : 'Page ${currentPage + 1} of $totalPages • Tap to inspect',
                  textAlign: TextAlign.center,
                  style: AppText.caption.copyWith(color: c.mutedInk),
                ),
              ),
              if (totalPages > 1)
                IconButton(
                  tooltip: 'Next page',
                  onPressed: currentPage + 1 < totalPages
                      ? () => setState(() => _page = currentPage + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
            ],
          ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: 'Inspect fitted image',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _openImageModal(context),
        borderRadius: Radii.mdAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Column(
            children: [
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  borderRadius: Radii.mdAll,
                  border: c.cardBorder(),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.memory(
                  widget.result.outputBytes,
                  fit: BoxFit.contain,
                  cacheHeight: 660,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => Icon(
                      Icons.broken_image_outlined,
                      size: 48,
                      color: c.mutedInk),
                ),
              ),
              const SizedBox(height: Space.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.zoom_in, size: 15, color: c.mutedInk),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(
                      widget.sourcePreviewBytes != null
                          ? 'Tap preview to zoom & compare Before / After'
                          : 'Tap preview to zoom',
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(color: c.mutedInk),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  final ComplianceCheck check;

  const _CheckRow({required this.check});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final passed = check.passed;
    final icon = passed == null
        ? Icons.info_outline
        : (passed ? Icons.check_circle : Icons.error_outline);
    final color =
        passed == null ? c.mutedInk : (passed ? c.verified : c.warning);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon,
              color: color,
              semanticLabel: passed == null
                  ? 'Information'
                  : (passed ? 'Passed' : 'Needs attention')),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(check.label,
                    style: AppText.bodyStrong.copyWith(color: c.ink)),
                Text(
                  check.value,
                  style: AppText.caption.copyWith(
                    color: c.mutedInk,
                    fontFeatures: AppType.numbers.fontFeatures,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note({required this.text});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: c.mutedInk),
          const SizedBox(width: Space.sm),
          Expanded(
            child:
                Text(text, style: AppText.caption.copyWith(color: c.mutedInk)),
          ),
        ],
      ),
    );
  }
}

/// The "it worked" moment: animated badge, verdict and before/after stats.
class _PortalUpNextCard extends ConsumerWidget {
  final PortalPreset preset;
  const _PortalUpNextCard({required this.preset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(documentRepositoryProvider);
    final siblings = repo.allPresets
        .where((p) =>
            p.portalName == preset.portalName && p.presetId != preset.presetId)
        .toList();
    if (siblings.isEmpty) return const SizedBox.shrink();
    final nextSlot =
        siblings.where((p) => !repo.isSlotDone(p.presetId)).firstOrNull ??
            siblings.first;
    final c = AppColors.of(context);
    final t = c.categoryTint(nextSlot.category);
    return Padding(
      padding: const EdgeInsets.only(top: Space.lg),
      child: Material(
        color: c.surface,
        borderRadius: Radii.lgAll,
        child: InkWell(
          borderRadius: Radii.lgAll,
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => StudioEditorScreen(preset: nextSlot),
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              borderRadius: Radii.lgAll,
              border: c.highContrast
                  ? c.cardBorder(t.ink)
                  : Border.all(
                      color: t.ink.withValues(alpha: 0.25),
                      width: c.borderWidth,
                    ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: t.wash,
                    borderRadius: Radii.smAll,
                  ),
                  child: Icon(Icons.playlist_add_check_rounded,
                      color: t.ink, size: 22),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Up next for ${preset.portalName}',
                        style: AppText.caption.copyWith(
                          color: t.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${nextSlot.slotName} · ${nextSlot.minSizeKb}–${nextSlot.maxSizeKb} KB',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(color: c.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.xs),
                Icon(Icons.arrow_forward_rounded, color: t.ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultHero extends StatelessWidget {
  final bool ok;
  final String title;
  final String stats;
  final int? savedPercent;

  const _ResultHero({
    required this.ok,
    required this.title,
    required this.stats,
    this.savedPercent,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = ok ? c.verified : c.warning;
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xl),
      decoration: BoxDecoration(
        color: ok ? c.verifiedWash : c.warningWash,
        borderRadius: Radii.xlAll,
        border: c.cardBorder(color),
      ),
      child: Row(
        children: [
          AnimatedCheckBadge(
            ok: ok,
            color: color,
            iconColor: c.onPrimary,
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
                    color: color,
                  ),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  stats,
                  style: AppText.numbers.copyWith(color: c.ink),
                ),
                if (savedPercent != null && savedPercent! > 0) ...[
                  const SizedBox(height: Space.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: Space.sm, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: c.highContrast ? 1 : 0.16),
                      borderRadius: Radii.pillAll,
                    ),
                    child: AnimatedPercentText(
                      percent: savedPercent!,
                      style: AppText.caption.copyWith(
                        color: c.highContrast ? c.onPrimary : color,
                        fontWeight: FontWeight.w800,
                        fontFeatures: AppType.numbers.fontFeatures,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
