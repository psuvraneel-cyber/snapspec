import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ads/native_ad_card.dart';
import '../../core/database/document_repository.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';
import '../../models/portal_group.dart';
import '../home_search/home_search_screen.dart';
import '../portal/portal_screen.dart';
import 'widgets/category_list.dart';
import 'widgets/continue_section.dart';
import 'widgets/goal_picker_banner.dart';
import 'widgets/home_header.dart';
import 'widgets/legal_footer.dart';
import 'widgets/popular_grid.dart';
import 'widgets/popular_tools.dart';

/// Portal-first home ("Bold & Warm" direction, flagship polish).
class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenVault;
  final VoidCallback? onOpenTools;

  const HomeScreen({super.key, this.onOpenVault, this.onOpenTools});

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
    await Future.wait([
      if (!repo.isSeeded) repo.seedPresetsFromAsset(),
      repo.loadVault(),
    ]);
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final groups = _loaded ? repo.groupedPortals : const <PortalGroup>[];
        final byName = {for (final g in groups) g.portalName: g};
        final popular = [
          for (final n in PortalNaming.popular)
            if (byName[n] != null) byName[n]!,
        ];

        return ColoredBox(
          color: c.canvas,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sidePad = math.max(
                Space.xl,
                (constraints.maxWidth - AppBreakpoints.maxContentWidth) / 2,
              );
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: HomeHeader(onSearch: _openSearch)),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        sidePad, Space.xs, sidePad, Space.xxl),
                    sliver: SliverList.list(
                      children: [
                        GoalPickerBanner(
                          onOpenCategory: (cat) => _openSearch(category: cat),
                          onOpenTools: widget.onOpenTools,
                        ),
                        if (!_loaded)
                          const HomeSkeleton()
                        else ...[
                          _HomeReveal(
                            reduceMotion: reduceMotion,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ContinueSection(
                                  repo: repo,
                                  byName: byName,
                                  onOpen: _openPortal,
                                ),
                                HomeSectionTitle(
                                  l10n?.quickTools ?? 'Popular tools',
                                  trailing: TextButton(
                                    onPressed: widget.onOpenTools,
                                    child: const Text('All tools'),
                                  ),
                                ),
                                const PopularToolsGrid(),
                              ],
                            ),
                          ),
                          const NativeAdCard(size: NativeCardSize.medium),
                          _HomeReveal(
                            reduceMotion: reduceMotion,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                HomeSectionTitle(
                                  l10n?.popularThisSeason ??
                                      'Forms with exact size rules',
                                  trailing: TextButton(
                                    onPressed: () =>
                                        _openSearch(category: 'All'),
                                    child: Text(l10n?.viewAll ?? 'View all'),
                                  ),
                                ),
                                Text(
                                  'Exams and ID portals with strict photo, signature and PDF rules.',
                                  style: AppText.caption
                                      .copyWith(color: c.mutedInk),
                                ),
                                const SizedBox(height: Space.sm),
                                PopularGrid(
                                    groups: popular, onOpen: _openPortal),
                                HomeSectionTitle(l10n?.browseByCategory ??
                                    'Browse by category'),
                                CategoryList(
                                  groups: groups,
                                  onOpen: (cat) => _openSearch(category: cat),
                                ),
                              ],
                            ),
                          ),
                          const NativeAdCard(size: NativeCardSize.small),
                          const LegalFooter(),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// Fades non-ad Home sections in once loaded without wrapping PlatformView
/// native ads in Opacity or Transform layers.
class _HomeReveal extends StatelessWidget {
  final bool reduceMotion;
  final Widget child;
  const _HomeReveal({required this.reduceMotion, required this.child});

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.ui,
      curve: AppMotion.easeOut,
      builder: (context, t, inner) {
        if (t >= 1.0) return inner!;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - t)),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }
}
