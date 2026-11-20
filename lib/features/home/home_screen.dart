import '../../core/ads/ad_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/document_repository.dart';
import '../../core/legal.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';
import '../../models/document_models.dart';
import '../../models/portal_group.dart';
import '../home_search/home_search_screen.dart';
import '../portal/portal_screen.dart';
import '../quick_tools/quick_tool_screen.dart';

/// Portal-first home ("Bold & Warm" direction).
class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenVault;

  const HomeScreen({super.key, this.onOpenVault});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final repo = ref.read(documentRepositoryProvider);
    if (!repo.isSeeded) await repo.seedPresetsFromAsset();
    // Vault failures never block the catalogue; they are reported once.
    await repo.loadVault();
    if (mounted) setState(() => _loaded = true);
    _reportVaultError(repo);
  }

  void _reportVaultError(DocumentRepository repo) {
    if (repo.vaultLoadError == null || repo.vaultErrorShown || !mounted) return;
    repo.vaultErrorShown = true;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text("Couldn't open your Vault. Saved files may be missing."),
      behavior: SnackBarBehavior.floating,
    ));
  }

  void _openSearch({String? category}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => HomeSearchScreen(
        initialCategory: category ?? 'All',
        autofocus: category == null,
      ),
    ));
  }

  void _openPortal(PortalGroup group) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PortalScreen(portalName: group.portalName),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final repo = ref.watch(documentRepositoryProvider);
    final l10n = AppLocalizations.of(context);

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final groups = _loaded
            ? PortalGroup.fromPresets(repo.allPresets)
            : <PortalGroup>[];
        final byName = {for (final g in groups) g.portalName: g};
        final popular = [
          for (final n in PortalNaming.popular)
            if (byName[n] != null) byName[n]!,
        ];

        return ColoredBox(
          color: c.canvas,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _Header(onSearch: _openSearch)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                    Space.xl, Space.md, Space.xl, Space.xxl),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lock_outline, size: 16, color: c.verified),
                        const SizedBox(width: Space.sm),
                        Flexible(
                          child: Text(
                            l10n?.privacyLine ??
                                'Your documents are processed on your phone, never uploaded.',
                            style: AppText.caption.copyWith(color: c.mutedInk),
                          ),
                        ),
                      ],
                    ),
                    if (!_loaded)
                      const HomeSkeleton()
                    else ...[
                      _ContinueSection(
                        repo: repo,
                        byName: byName,
                        onOpen: _openPortal,
                      ),
                      _SectionTitle(
                        l10n?.popularThisSeason ?? 'Popular portals',
                        trailing: TextButton(
                          onPressed: () => _openSearch(category: 'All'),
                          child: Text(l10n?.viewAll ?? 'View all'),
                        ),
                      ),
                      _PopularGrid(groups: popular, onOpen: _openPortal),
                      const AdBannerSlot(placement: BannerPlacement.inline),
                      _SectionTitle(l10n?.quickTools ?? 'Quick tools'),
                      const _QuickToolsRail(),
                      _SectionTitle(
                          l10n?.browseByCategory ?? 'Browse by category'),
                      _CategoryList(
                        groups: groups,
                        onOpen: (c) => _openSearch(category: c),
                      ),
                      const _LegalFooter(),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final void Function({String? category}) onSearch;

  const _Header({required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    // Light status-bar icons over the navy header.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: c.headerGradient,
          borderRadius: const BorderRadius.vertical(bottom: Radii.rPill),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                Space.xl, Space.md, Space.xl, Space.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: c.onHeader.withValues(alpha: 0.18),
                        borderRadius: Radii.smAll,
                      ),
                      child: Icon(Icons.crop_free, color: c.onHeader, size: 20),
                    ),
                    const SizedBox(width: Space.md),
                    Text(
                      'SnapSpec',
                      style: AppText.section.copyWith(color: c.onHeader),
                    ),
                  ],
                ),
                const SizedBox(height: Space.xl),
                Text(
                  l10n?.homeHeadline ?? 'What are you applying for?',
                  style: AppText.display.copyWith(color: c.onHeader),
                ),
                const SizedBox(height: Space.xl),
                Semantics(
                  button: true,
                  label: l10n?.searchExamOrId ?? 'Search exam or ID',
                  excludeSemantics: true,
                  child: Material(
                    color: c.surface,
                    elevation: c.isDark ? Elevations.none : Elevations.floating,
                    shadowColor: const Color(0x401E293B),
                    shape: RoundedRectangleBorder(
                      borderRadius: Radii.pillAll,
                      side: c.isDark || c.highContrast
                          ? BorderSide(color: c.border, width: c.borderWidth)
                          : BorderSide.none,
                    ),
                    child: InkWell(
                      borderRadius: Radii.pillAll,
                      onTap: () => onSearch(),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: Space.xl, vertical: Space.md),
                          child: Row(
                            children: [
                              Icon(Icons.search, color: c.primary),
                              const SizedBox(width: Space.md),
                              Flexible(
                                child: Text(
                                  l10n?.searchExamOrId ?? 'Search exam or ID',
                                  style:
                                      AppText.body.copyWith(color: c.mutedInk),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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

class _SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const _SectionTitle(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxl, bottom: Space.md),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: AppText.section.copyWith(color: c.ink),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _Monogram extends StatelessWidget {
  final PortalGroup group;

  const _Monogram(this.group);

  static const double size = 44;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = c.tint(group.tintKey);
    return Hero(
      tag: 'portal-badge-${group.portalName}',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.wash,
          borderRadius: Radii.smAll,
          border: Border.all(color: t.ink.withValues(alpha: 0.18)),
        ),
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: Text(
              group.monogram,
              style: AppText.caption.copyWith(
                color: t.ink,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContinueSection extends StatelessWidget {
  final DocumentRepository repo;
  final Map<String, PortalGroup> byName;
  final void Function(PortalGroup) onOpen;

  const _ContinueSection({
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
        _SectionTitle(l10n?.continueWhereLeft ?? 'Continue where you left off'),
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
                  _VersionThumb(repo: repo, version: latest),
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
                          l10n?.nextDocument(_shortSlot(next.slotName)) ??
                              'Next: ${_shortSlot(next.slotName)}',
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.md),
                        FilledButton(
                          onPressed: () => onOpen(g),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: c.onPrimary,
                            minimumSize: const Size(96, 48),
                            shape: const RoundedRectangleBorder(
                              borderRadius: Radii.mdAll,
                            ),
                          ),
                          child: Text(l10n?.resume ?? 'Resume'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  _ProgressRing(done: done, total: total),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _shortSlot(String slotName) {
  final paren = slotName.indexOf(' (');
  return paren > 0 ? slotName.substring(0, paren) : slotName;
}

class _ProgressRing extends StatelessWidget {
  final int done;
  final int total;

  const _ProgressRing({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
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
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CircularProgressIndicator(
                  value: v,
                  strokeWidth: 5,
                  backgroundColor:
                      c.highContrast ? const Color(0xFFD1D5DB) : c.primaryWash,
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

class _VersionThumb extends StatelessWidget {
  final DocumentRepository repo;
  final DocumentVersion version;

  const _VersionThumb({required this.repo, required this.version});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isPdf = version.outputMimeType == 'application/pdf';
    Widget fallback() => Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: c.primaryWash,
            borderRadius: Radii.mdAll,
          ),
          child: Icon(
            isPdf ? Icons.picture_as_pdf_outlined : Icons.portrait_outlined,
            color: c.primary,
          ),
        );
    if (isPdf) return fallback();
    return FutureBuilder<Uint8List?>(
      future: repo.readOutput(version),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return fallback();
        return ClipRRect(
          borderRadius: Radii.mdAll,
          child: Image.memory(
            bytes,
            width: 52,
            height: 52,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback(),
          ),
        );
      },
    );
  }
}

class _PopularGrid extends StatelessWidget {
  final List<PortalGroup> groups;
  final void Function(PortalGroup) onOpen;

  const _PopularGrid({required this.groups, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (int i = 0; i < groups.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _PortalTile(groups[i], onOpen: onOpen)),
              const SizedBox(width: Space.sm),
              Expanded(
                child: i + 1 < groups.length
                    ? _PortalTile(groups[i + 1], onOpen: onOpen)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ));
    }
    return Column(children: rows);
  }
}

class _PortalTile extends StatelessWidget {
  final PortalGroup group;
  final void Function(PortalGroup) onOpen;

  const _PortalTile(this.group, {required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final count = group.slots.length;
    return Semantics(
      button: true,
      label: '${group.shortName}, $count documents',
      excludeSemantics: true,
      child: Pressable(
        child: Material(
          color: c.surface,
          borderRadius: Radii.lgAll,
          child: InkWell(
            borderRadius: Radii.lgAll,
            onTap: () {
              HapticFeedback.selectionClick();
              onOpen(group);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                borderRadius: Radii.lgAll,
                border: c.cardBorder(),
              ),
              child: Row(
                children: [
                  _Monogram(group),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.shortName,
                          style: AppText.bodyStrong.copyWith(
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n?.documentsCount(count) ?? '$count documents',
                          style: AppText.caption.copyWith(color: c.mutedInk),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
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

class _QuickToolsRail extends StatelessWidget {
  const _QuickToolsRail();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final tools = [
      (
        QuickToolMode.photo,
        Icons.photo_size_select_large,
        c.tint(TintKey.blue)
      ),
      (QuickToolMode.pdf, Icons.picture_as_pdf_outlined, c.tint(TintKey.rose)),
      (QuickToolMode.signature, Icons.draw_outlined, c.tint(TintKey.teal)),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (mode, icon, tint) in tools)
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: Material(
                color: tint.wash,
                borderRadius: Radii.pillAll,
                child: InkWell(
                  borderRadius: Radii.pillAll,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => QuickToolScreen(mode: mode),
                  )),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: Space.lg, vertical: Space.sm),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 18, color: tint.ink),
                          const SizedBox(width: Space.sm),
                          Text(
                            mode.label,
                            style: AppText.bodyStrong.copyWith(color: tint.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryList extends StatelessWidget {
  final List<PortalGroup> groups;
  final void Function(String category) onOpen;

  const _CategoryList({required this.groups, required this.onOpen});

  static const _icons = {
    'Exams': Icons.school_outlined,
    'Banking': Icons.account_balance_outlined,
    'University': Icons.apartment_outlined,
    'Govt_ID': Icons.badge_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final counts = <String, int>{};
    for (final g in groups) {
      counts[g.category] = (counts[g.category] ?? 0) + 1;
    }
    final cats = _icons.keys.where(counts.containsKey).toList();
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: Radii.lgAll,
        border: c.cardBorder(),
      ),
      child: Column(
        children: [
          for (int i = 0; i < cats.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: c.border),
            ListTile(
              minTileHeight: 56,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? Radii.rLg : Radius.zero,
                  bottom: i == cats.length - 1 ? Radii.rLg : Radius.zero,
                ),
              ),
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.categoryTint(cats[i]).wash,
                  borderRadius: Radii.smAll,
                ),
                child: Icon(_icons[cats[i]],
                    size: 20, color: c.categoryTint(cats[i]).ink),
              ),
              title: Text(
                PortalNaming.categoryLabel(cats[i]),
                style: AppText.bodyStrong.copyWith(color: c.ink),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${counts[cats[i]]}',
                    style: AppText.caption.copyWith(
                      color: c.mutedInk,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Icon(Icons.chevron_right, color: c.mutedInk),
                ],
              ),
              onTap: () => onOpen(cats[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// Non-affiliation disclaimer + policy links (Google Play government-info
/// policy).
class _LegalFooter extends StatelessWidget {
  const _LegalFooter();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final linkStyle = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      foregroundColor: c.primary,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxl),
      child: Column(
        children: [
          Text(
            Legal.shortDisclaimer,
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: c.mutedInk),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.privacyUrl),
                child: const Text('Privacy policy'),
              ),
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.termsUrl),
                child: const Text('Terms'),
              ),
              TextButton(
                style: linkStyle,
                onPressed: () => Legal.open(context, Legal.disclaimerUrl),
                child: const Text('Official sources'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
