import '../../../core/database/document_repository.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/document_models.dart';
import '../../../models/portal_group.dart';
import 'home_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ContinueSection extends StatelessWidget {
  final DocumentRepository repo;
  final Map<String, PortalGroup> byName;
  final void Function(PortalGroup) onOpen;

  const ContinueSection({
    super.key,
    required this.repo,
    required this.byName,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    PortalGroup? group;
    DocumentVersion? latest;
    final seen = <String>{};
    for (final v in repo.allVersions) {
      final preset = repo.presetById(v.presetId);
      if (preset == null || !seen.add(preset.portalName)) continue;
      final g = byName[preset.portalName];
      if (g == null) continue;
      if (g.slots.any((s) => !repo.isSlotDone(s.presetId))) {
        group = g;
        latest = v;
        break;
      }
    }
    if (group == null || latest == null) return const SizedBox.shrink();

    final done = group.slots.where((s) => repo.isSlotDone(s.presetId)).length;
    final total = group.slots.length;
    final next = group.slots.firstWhere((s) => !repo.isSlotDone(s.presetId));
    final g = group;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionTitle(
            l10n?.continueWhereLeft ?? 'Continue where you left off'),
        Material(
          color: c.surface,
          elevation:
              (c.highContrast || c.isDark) ? Elevations.none : Elevations.card,
          shadowColor: c.primary.withValues(alpha: 0.2),
          shape: RoundedRectangleBorder(
            borderRadius: Radii.xlAll,
            side: (c.highContrast || c.isDark)
                ? BorderSide(color: c.border, width: c.borderWidth)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: Radii.xlAll,
            onTap: () => onOpen(g),
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Row(
                children: [
                  VersionThumb(repo: repo, version: latest),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.shortName,
                          style: AppText.bodyStrong.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n?.nextDocument(shortSlotName(next.slotName)) ??
                              'Next: ${shortSlotName(next.slotName)}',
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.md),
                        Semantics(
                          label: 'Resume ${g.shortName}',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Space.lg, vertical: Space.sm),
                            decoration: BoxDecoration(
                              color: c.primary,
                              borderRadius: Radii.mdAll,
                            ),
                            child: Text(
                              l10n?.resume ?? 'Resume',
                              style: AppText.bodyStrong.copyWith(
                                color: c.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  PortalProgressRing(done: done, total: total),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PortalProgressRing extends StatelessWidget {
  final int done;
  final int total;

  const PortalProgressRing(
      {super.key, required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: '$done of $total documents ready',
      excludeSemantics: true,
      child: SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: total == 0 ? 0 : done / total),
                duration: reduceMotion ? Duration.zero : AppMotion.ring,
                curve: AppMotion.easeOut,
                builder: (context, v, _) => CircularProgressIndicator(
                  value: v,
                  strokeWidth: 5,
                  backgroundColor: c.trackMuted,
                  color: c.primary,
                  strokeCap: StrokeCap.round,
                ),
              ),
            ),
            Text(
              '$done/$total',
              style: AppText.caption.copyWith(
                fontWeight: FontWeight.w700,
                color: c.ink,
                fontFeatures: AppType.numbers.fontFeatures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VersionThumb extends StatefulWidget {
  final DocumentRepository repo;
  final DocumentVersion version;

  const VersionThumb({super.key, required this.repo, required this.version});

  @override
  State<VersionThumb> createState() => _VersionThumbState();
}

class _VersionThumbState extends State<VersionThumb> {
  Future<Uint8List?>? _future;

  bool get _isPdf => widget.version.outputMimeType == 'application/pdf';

  @override
  void initState() {
    super.initState();
    _syncFuture();
  }

  @override
  void didUpdateWidget(VersionThumb old) {
    super.didUpdateWidget(old);
    if (old.repo != widget.repo ||
        old.version.versionId != widget.version.versionId ||
        old.version.outputLocalUri != widget.version.outputLocalUri ||
        old.version.outputMimeType != widget.version.outputMimeType) {
      _syncFuture();
    }
  }

  void _syncFuture() {
    _future = _isPdf ? null : widget.repo.readOutput(widget.version);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    Widget fallback() => Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.primaryWash,
            borderRadius: Radii.mdAll,
          ),
          child: Icon(
            _isPdf ? Icons.picture_as_pdf_outlined : Icons.portrait_outlined,
            color: c.primary,
          ),
        );
    if (_isPdf) return fallback();
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return fallback();
        return ClipRRect(
          borderRadius: Radii.mdAll,
          child: Image.memory(
            bytes,
            width: 52,
            height: 52,
            cacheWidth: 156,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => fallback(),
          ),
        );
      },
    );
  }
}
