import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/binary_kb_compressor.dart';
import '../../core/utils/compliance_checker.dart';
import '../../core/utils/temp_files.dart';
import '../../core/widgets/page_header.dart';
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
      bottomNavigationBar: SafeArea(
        child: Container(
          padding:
              const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.md),
          decoration: BoxDecoration(
            color: c.surface,
            border:
                Border(top: BorderSide(color: c.border, width: c.borderWidth)),
          ),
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
                      label: Text(_isPdf ? 'Save PDF' : 'Save to Gallery'),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _share,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        side:
                            BorderSide(color: c.primary, width: c.borderWidth),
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
      ),
      body: ListView(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
        children: [
          _ResultHero(
            ok: ok,
            title: !ok
                ? 'Some checks need your attention'
                : _isPdf
                    ? 'Size, format and pages match the portal rules'
                    : 'Size, pixels and format match the portal rules',
            stats: _statsLine(),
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
                    result: result,
                    sourcePreviewBytes: widget.sourcePreviewBytes,
                  ),
                ),
                const SizedBox(height: Space.sm),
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
        ],
      ),
    );
  }
}

class _InteractivePreview extends StatefulWidget {
  final bool isPdf;
  final ShrinkResult result;
  final Uint8List? sourcePreviewBytes;

  const _InteractivePreview({
    required this.isPdf,
    required this.result,
    this.sourcePreviewBytes,
  });

  @override
  State<_InteractivePreview> createState() => _InteractivePreviewState();
}

class _InteractivePreviewState extends State<_InteractivePreview> {
  int _page = 0;

  void _openPdfModal(BuildContext context, int totalPages) {
    var modalPage = _page;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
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
                            'Page ${modalPage + 1} of $totalPages',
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
                    child: InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 5.0,
                      child: Center(
                        child: PdfPageThumb(
                          key: ValueKey('modal_pdf_$modalPage'),
                          pdf: widget.result.outputBytes,
                          page: modalPage,
                          maxSide: 900,
                        ),
                      ),
                    ),
                  ),
                  if (totalPages > 1)
                    Padding(
                      padding: const EdgeInsets.all(Space.md),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: modalPage > 0
                                ? () => setModalState(() => modalPage--)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Space.md),
                            child: Text(
                              '${modalPage + 1} / $totalPages',
                              style: AppText.numbers.copyWith(color: c.ink),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: modalPage + 1 < totalPages
                                ? () => setModalState(() => modalPage++)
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

  void _openImageModal(BuildContext context) {
    final before = widget.sourcePreviewBytes;
    var showAfter = true;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final c = AppColors.of(ctx);
          final bytes = (showAfter || before == null)
              ? widget.result.outputBytes
              : before;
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
                            before != null
                                ? 'Before / After inspection'
                                : 'Fitted preview',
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
                  if (before != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Before')),
                          ButtonSegment(value: true, label: Text('After')),
                        ],
                        selected: {showAfter},
                        onSelectionChanged: (s) =>
                            setModalState(() => showAfter = s.first),
                      ),
                    ),
                  Expanded(
                    child: InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 6.0,
                      child: Center(
                        child: Image.memory(
                          bytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.broken_image_outlined,
                            size: 48,
                            color: c.mutedInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(Space.md),
                    child: Text(
                      'Pinch or drag to inspect details',
                      style: AppText.caption.copyWith(color: c.mutedInk),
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
              Text(
                widget.result.pageCount == null
                    ? 'PDF ready • Tap to inspect'
                    : 'Page ${currentPage + 1} of $totalPages • Tap to inspect',
                style: AppText.caption.copyWith(color: c.mutedInk),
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
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ClipRRect(
                  borderRadius: Radii.mdAll,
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
              ),
              const SizedBox(height: Space.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.zoom_in, size: 15, color: c.mutedInk),
                  const SizedBox(width: Space.xs),
                  Text(
                    widget.sourcePreviewBytes != null
                        ? 'Tap preview to zoom & compare Before / After'
                        : 'Tap preview to zoom',
                    style: AppText.caption.copyWith(color: c.mutedInk),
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
class _ResultHero extends StatelessWidget {
  final bool ok;
  final String title;
  final String stats;

  const _ResultHero({
    required this.ok,
    required this.title,
    required this.stats,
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
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 650),
            curve: Curves.elasticOut,
            builder: (context, t, child) =>
                Transform.scale(scale: 0.4 + 0.6 * t, child: child),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(
                ok ? Icons.check_rounded : Icons.priority_high_rounded,
                color: c.onPrimary,
                size: 30,
              ),
            ),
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
