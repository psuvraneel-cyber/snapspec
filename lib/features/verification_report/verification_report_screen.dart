import 'dart:io';

import '../../core/ads/ad_banner.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/ads/ad_service.dart';
import '../../core/ads/reward_gate.dart';
import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/binary_kb_compressor.dart';
import '../../core/utils/compliance_checker.dart';
import '../../core/widgets/page_header.dart';
import '../../models/document_models.dart';
import '../../models/portal_preset.dart';

/// Result: what the fitted file really measures, plus save / share.
class VerificationReportScreen extends ConsumerStatefulWidget {
  final PortalPreset preset;
  final ShrinkResult result;
  final int? sourceSizeBytes;
  final String? sourceFileName;
  final String? slateText;
  final bool whiteBgFilterApplied;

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
  String? _versionId;

  /// One rewarded ad unlocks both Save and Share for this file.
  bool _unlocked = false;

  /// An export finished; leaving the screen may show a capped interstitial.
  bool _exported = false;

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
    if (_inVault) {
      if (_unlocked && _versionId != null) {
        await ref.read(documentRepositoryProvider).markUnlocked(_versionId!);
      }
      return true;
    }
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
              exportUnlocked: _unlocked,
            ),
            outputBytes: result.outputBytes,
          );
      _versionId = verId;
      if (mounted) setState(() => _inVault = true);
      return true;
    } catch (e) {
      _snack('Could not keep a copy in your Vault: $e', error: true);
      return false;
    }
  }

  /// Runs the rewarded-ad step once per file.
  Future<bool> _ensureUnlocked(String action) async {
    if (_unlocked) return true;
    final ok = await RewardGate.run(context, ref, action: action);
    if (ok && mounted) setState(() => _unlocked = true);
    return ok;
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    if (!await _ensureUnlocked(_isPdf ? 'save this PDF' : 'save this photo')) {
      if (mounted) setState(() => _busy = false);
      return;
    }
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
        _exported = true;
        HapticFeedback.mediumImpact();
        _snack('PDF saved. A copy is also in your Vault.');
      } else {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        await Gal.putImageBytes(result.outputBytes,
            name: _fileName.replaceAll('.jpg', ''));
        await _keepInVault();
        _exported = true;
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
    if (!await _ensureUnlocked('share this file')) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$_fileName');
      await file.writeAsBytes(result.outputBytes);
      await _keepInVault();
      await Share.shareXFiles(
        [XFile(file.path, mimeType: _isPdf ? 'application/pdf' : 'image/jpeg')],
        text: '${preset.portalName} - ${preset.slotName}',
      );
      _exported = true;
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

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        // Natural break after finishing: maybe show a (capped) interstitial.
        if (didPop && _exported) {
          ref.read(adServiceProvider).onExportCompleted();
        }
      },
      child: Scaffold(
        backgroundColor: c.canvas,
        appBar: const SnapAppBar(title: 'Result'),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(
                Space.xl, Space.md, Space.xl, Space.md),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(
                  top: BorderSide(color: c.border, width: c.borderWidth)),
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
                          side: BorderSide(
                              color: c.primary, width: c.borderWidth),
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
                  child:
                      Text(_inVault ? 'In your Vault' : 'Keep in Vault only'),
                ),
              ],
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
              Space.xl, Space.xs, Space.xl, Space.xxl),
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
                  Center(child: _Preview(isPdf: _isPdf, result: result)),
                  const SizedBox(height: Space.sm),
                  for (final check in _report.checks) _CheckRow(check: check),
                ],
              ),
            ),
            const AdBannerSlot(placement: BannerPlacement.inline),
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
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final bool isPdf;
  final ShrinkResult result;

  const _Preview({required this.isPdf, required this.result});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    if (isPdf) {
      final pages = result.pageCount;
      return Container(
        height: 96,
        width: double.infinity,
        decoration: BoxDecoration(
          color: c.primaryWash,
          borderRadius: Radii.mdAll,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.picture_as_pdf_outlined, size: 36, color: c.danger),
            const SizedBox(width: Space.sm),
            Text(
              pages == null
                  ? 'PDF ready'
                  : 'PDF ready • $pages page${pages == 1 ? '' : 's'}',
              style: AppText.bodyStrong
                  .copyWith(fontWeight: FontWeight.w700, color: c.ink),
            ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: ClipRRect(
        borderRadius: Radii.mdAll,
        child: Image.memory(
          result.outputBytes,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) =>
              Icon(Icons.broken_image_outlined, size: 48, color: c.mutedInk),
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
