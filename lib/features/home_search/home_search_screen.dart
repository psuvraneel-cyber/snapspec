export '../../core/providers.dart';

import '../../core/ads/ad_banner.dart';
import '../../core/ads/native_ad_card.dart';
import 'package:flutter/material.dart';

import '../../core/database/document_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/page_header.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/skeleton.dart';
import '../../l10n/app_localizations.dart';
import '../../models/portal_group.dart';
import '../../models/portal_preset.dart';
import '../portal/portal_screen.dart';
import '../studio_editor/studio_editor_screen.dart';
import '../tools/tools_screen.dart';
import 'custom_preset_dialog.dart';

/// Search & browse every preset (opened from the home search bar or a
/// category row).
class HomeSearchScreen extends ConsumerStatefulWidget {
  final String initialCategory;
  final bool autofocus;

  /// Pick mode (used for files shared from other apps): tapping a document
  /// calls this instead of opening the Studio.
  final void Function(PortalPreset preset)? onPick;
  final String? pickTitle;
  final String? pickMessage;

  const HomeSearchScreen({
    super.key,
    this.initialCategory = 'All',
    this.autofocus = false,
    this.onPick,
    this.pickTitle,
    this.pickMessage,
  });

  @override
  ConsumerState<HomeSearchScreen> createState() => _HomeSearchScreenState();
}

class _HomeSearchScreenState extends ConsumerState<HomeSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  late String _selectedCategory = widget.initialCategory;
  bool _loaded = false;

  static const _categories = [
    'All',
    'Exams',
    'Banking',
    'University',
    'Govt_ID'
  ];

  @override
  void initState() {
    super.initState();
    _initCatalog();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _selectedCategory = 'All';
    });
  }

  Future<void> _createCustomPreset() async {
    final created = await CustomPresetDialog.show(context);
    if (created == null || !mounted) return;
    final repo = ref.read(documentRepositoryProvider);
    repo.upsertCustomPreset(created);
    setState(() {
      _selectedCategory = 'All';
      _searchCtrl.text = created.portalName;
      _searchQuery = created.portalName;
    });
  }

  Future<void> _initCatalog() async {
    final repo = ref.read(documentRepositoryProvider);
    if (!repo.isSeeded) {
      await repo.seedPresetsFromAsset();
    }
    // Vault failures never block the catalogue; they are reported once.
    await repo.loadVault();
    if (mounted) {
      setState(() => _loaded = true);
    }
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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final repo = ref.watch(documentRepositoryProvider);
    final l10n = AppLocalizations.of(context);

    final List<PortalPreset> presets = _loaded
        ? repo.searchPresets(query: _searchQuery, category: _selectedCategory)
        : [];
    // Tools match by name or description (not in "pick a form" mode).
    final q = _searchQuery.trim().toLowerCase();
    final tools =
        widget.onPick != null || q.isEmpty || _selectedCategory != 'All'
            ? const <ToolEntry>[]
            : [
                for (final t in [...pdfTools, ...photoTools])
                  if (t.matches(q)) t
              ];
    final slotCounts = <String, int>{};
    if (_loaded) {
      for (final p in repo.allPresets) {
        slotCounts[p.portalName] = (slotCounts[p.portalName] ?? 0) + 1;
      }
    }

    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: SnapAppBar(
        title: widget.pickTitle ?? l10n?.findYourPortal ?? 'Search',
        actions: [
          if (widget.onPick == null)
            IconButton(
              tooltip: 'Create custom spec',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: _createCustomPreset,
            ),
        ],
      ),
      bottomNavigationBar: (keyboardOpen || widget.onPick != null)
          ? null
          : const AdBannerSlot(
              collapsible: true,
              placementKey: 'search_bottom',
            ),
      body: AdaptiveCenter(
        child: Column(
          children: [
            if (widget.pickMessage != null)
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
                child: Text(
                  widget.pickMessage!,
                  style: AppText.body.copyWith(color: c.mutedInk),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.lg, Space.xs, Space.lg, Space.sm),
              child: TextField(
                controller: _searchCtrl,
                autofocus: widget.autofocus,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n?.searchExamOrId ?? 'Search exam or ID',
                  prefixIcon: Icon(Icons.search, color: c.primary),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: Icon(Icons.clear, color: c.mutedInk),
                          onPressed: _clearSearch,
                        )
                      : null,
                  filled: true,
                  fillColor: c.surface,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: Space.lg, vertical: Space.md),
                  border: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide:
                        BorderSide(color: c.border, width: c.borderWidth),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide:
                        BorderSide(color: c.border, width: c.borderWidth),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: Radii.pillAll,
                    borderSide: BorderSide(color: c.primary, width: 2),
                  ),
                ),
                onChanged: (value) => setState(() => _searchQuery = value),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Row(
                children: [
                  for (final cat in _categories)
                    Padding(
                      padding: const EdgeInsets.only(right: Space.sm),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: ChoiceChip(
                          label: Text(cat == 'All'
                              ? 'All'
                              : PortalNaming.categoryLabel(cat)),
                          selected: _selectedCategory == cat,
                          showCheckmark: false,
                          selectedColor: c.primary,
                          backgroundColor: c.surface,
                          labelStyle: AppText.bodyStrong.copyWith(
                            color: _selectedCategory == cat
                                ? c.onPrimary
                                : c.mutedInk,
                          ),
                          side: BorderSide(
                            color:
                                _selectedCategory == cat ? c.primary : c.border,
                            width: c.borderWidth,
                          ),
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_loaded && (tools.isNotEmpty || presets.isNotEmpty))
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Space.lg, Space.xs, Space.lg, Space.xs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${tools.length + presets.length} ${tools.length + presets.length == 1 ? 'result' : 'results'}',
                    style: AppText.caption.copyWith(
                      color: c.mutedInk,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: !_loaded
                  ? const ListSkeleton()
                  : presets.isEmpty && tools.isEmpty
                      ? SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EmptyState(
                                icon: Icons.search_off_rounded,
                                title: _searchQuery.trim().isEmpty
                                    ? 'Nothing matches'
                                    : 'No match for “${_searchQuery.trim()}”',
                                message:
                                    'Try a tool (merge, sign, passport) or a form name (e.g. SSC CGL).',
                                actionLabel: 'Clear search',
                                onAction: _clearSearch,
                              ),
                              if (widget.onPick == null) ...[
                                const SizedBox(height: Space.sm),
                                TextButton.icon(
                                  onPressed: _createCustomPreset,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Create custom spec'),
                                ),
                              ],
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                              Space.lg, Space.sm, Space.lg, Space.xxl),
                          itemCount: tools.length +
                              presets.length +
                              ((!keyboardOpen &&
                                      widget.onPick == null &&
                                      tools.length + presets.length >= 6)
                                  ? 1
                                  : 0),
                          itemBuilder: (context, rawIndex) {
                            final insertAd = !keyboardOpen &&
                                widget.onPick == null &&
                                tools.length + presets.length >= 6;
                            const adPos = 6;
                            if (insertAd && rawIndex == adPos) {
                              return const NativeAdCard(
                                size: NativeCardSize.small,
                                margin:
                                    EdgeInsets.symmetric(vertical: Space.sm),
                              );
                            }
                            final index = (insertAd && rawIndex > adPos)
                                ? rawIndex - 1
                                : rawIndex;
                            if (index < tools.length) {
                              final t = tools[index];
                              final tint = c.tint(t.tint);
                              return Padding(
                                padding:
                                    const EdgeInsets.only(bottom: Space.sm),
                                child: Material(
                                  color: c.surface,
                                  borderRadius: Radii.mdAll,
                                  child: InkWell(
                                    borderRadius: Radii.mdAll,
                                    onTap: () => t.open(context),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: Radii.mdAll,
                                        border: c.cardBorder(),
                                      ),
                                      child: ListTile(
                                        leading: Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: tint.wash,
                                            borderRadius: Radii.smAll,
                                          ),
                                          child: Icon(t.icon,
                                              color: tint.ink, size: 20),
                                        ),
                                        title: Text(t.title),
                                        subtitle: Text(t.subtitle),
                                        trailing:
                                            const Icon(Icons.chevron_right),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }
                            final p = presets[index - tools.length];
                            return _PresetRow(
                              preset: p,
                              onPick: widget.onPick,
                              portalSlotCount: slotCounts[p.portalName] ?? 1,
                              onDeleteCustom:
                                  DocumentRepository.isCustomPreset(p.presetId)
                                      ? () => ref
                                          .read(documentRepositoryProvider)
                                          .deleteCustomPreset(p.presetId)
                                      : null,
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetRow extends StatelessWidget {
  final PortalPreset preset;
  final int portalSlotCount;
  final void Function(PortalPreset preset)? onPick;
  final VoidCallback? onDeleteCustom;

  const _PresetRow({
    required this.preset,
    required this.portalSlotCount,
    this.onPick,
    this.onDeleteCustom,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final p = preset;
    final tint = c.tint(PortalNaming.tintKey(p.portalName, p.category));
    final spec = p.docFormat.toUpperCase() == 'PDF'
        ? '${p.minSizeKb}–${p.maxSizeKb} KB • PDF'
        : '${p.targetWidthPx}×${p.targetHeightPx} px • ${p.minSizeKb}–${p.maxSizeKb} KB';

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Material(
        color: c.surface,
        borderRadius: Radii.mdAll,
        child: InkWell(
          borderRadius: Radii.mdAll,
          onTap: () => onPick != null
              ? onPick!(p)
              : Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => StudioEditorScreen(preset: p),
                )),
          child: Container(
            padding: const EdgeInsets.fromLTRB(
                Space.md, Space.sm, Space.xs, Space.sm),
            decoration: BoxDecoration(
              borderRadius: Radii.mdAll,
              border: c.cardBorder(),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tint.wash,
                    borderRadius: Radii.smAll,
                  ),
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xs),
                      child: Text(
                        PortalNaming.monogram(p.portalName),
                        style: AppText.caption.copyWith(
                          color: tint.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${PortalNaming.shortName(p.portalName)} — ${p.slotName}',
                        style: AppText.bodyStrong.copyWith(color: c.ink),
                      ),
                      const SizedBox(height: Space.xs),
                      Row(
                        children: [
                          if (p.isVerified) ...[
                            Icon(Icons.verified_outlined,
                                size: 14, color: c.verified),
                            const SizedBox(width: Space.xs),
                          ],
                          Expanded(
                            child: Text(
                              spec,
                              style: AppText.caption.copyWith(
                                color: c.mutedInk,
                                fontFeatures: AppType.numbers.fontFeatures,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onDeleteCustom != null && onPick == null)
                  IconButton(
                    tooltip: 'Delete custom spec',
                    icon: Icon(Icons.delete_outline, color: c.danger),
                    onPressed: onDeleteCustom,
                  )
                else if (portalSlotCount > 1 && onPick == null)
                  IconButton(
                    tooltip: 'All $portalSlotCount documents for this portal',
                    icon: Icon(Icons.checklist_rounded, color: c.primary),
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => PortalScreen(portalName: p.portalName),
                    )),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(Space.md),
                    child: Icon(Icons.chevron_right, color: c.mutedInk),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
