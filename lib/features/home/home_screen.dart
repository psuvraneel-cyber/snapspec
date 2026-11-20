import '../../core/ads/ad_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/document_repository.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';
import '../../models/portal_group.dart';
import '../home_search/home_search_screen.dart';
import '../portal/portal_screen.dart';
import 'widgets/home_header.dart';
import 'widgets/continue_section.dart';
import 'widgets/popular_grid.dart';
import 'widgets/quick_tools_rail.dart';
import 'widgets/category_list.dart';
import 'widgets/legal_footer.dart';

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
              SliverToBoxAdapter(child: HomeHeader(onSearch: _openSearch)),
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
                      ContinueSection(
                        repo: repo,
                        byName: byName,
                        onOpen: _openPortal,
                      ),
                      HomeSectionTitle(
                        l10n?.popularThisSeason ?? 'Popular portals',
                        trailing: TextButton(
                          onPressed: () => _openSearch(category: 'All'),
                          child: Text(l10n?.viewAll ?? 'View all'),
                        ),
                      ),
                      PopularGrid(groups: popular, onOpen: _openPortal),
                      const AdBannerSlot(placement: BannerPlacement.inline),
                      HomeSectionTitle(l10n?.quickTools ?? 'Quick tools'),
                      const QuickToolsRail(),
                      HomeSectionTitle(
                          l10n?.browseByCategory ?? 'Browse by category'),
                      CategoryList(
                        groups: groups,
                        onOpen: (c) => _openSearch(category: c),
                      ),
                      const LegalFooter(),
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
