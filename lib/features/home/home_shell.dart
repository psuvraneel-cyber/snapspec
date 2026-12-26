import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/file_validator.dart';
import '../../core/share_intake.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/update/app_update_service.dart';
import '../../models/input_file.dart';
import '../home_search/home_search_screen.dart';
import '../quick_tools/quick_tool_screen.dart';
import '../studio_editor/studio_editor_screen.dart';

import '../../core/widgets/responsive_layout.dart';
import '../../l10n/app_localizations.dart';
import '../gate/internet_gate.dart';
import '../settings/settings_screen.dart';
import '../tools/images_to_pdf_screen.dart';
import '../tools/merge_pdf_screen.dart';
import '../tools/split_pdf_screen.dart';
import '../tools/straighten_screen.dart';
import '../tools/tools_screen.dart';
import '../tools/unlock_pdf_screen.dart';
import '../tools/widgets/tool_common.dart';
import '../vault_history/vault_history_screen.dart';
import 'home_screen.dart';

/// Root of the app: Home, Tools, Vault and Settings behind a bottom
/// navigation bar.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _index = 0;
  ProviderSubscription<bool>? _restoreSub;
  bool _initialUpdateChecked = false;
  late final AnimationController _tabAnim = AnimationController(
    vsync: this,
    duration: AppMotion.fast,
    value: 1.0,
  );

  void _selectTab(int next) {
    if (next == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = next);
    if (MediaQuery.disableAnimationsOf(context)) {
      _tabAnim.value = 1.0;
    } else {
      _tabAnim.forward(from: 0.0);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShareIntake.listen(_onShared, onDropped: _onShareDropped);
    ShareIntake.initial().then((files) async {
      if (files.isNotEmpty) _onShared(files);
      final dropped = await ShareIntake.takeDroppedCount();
      if (dropped > 0) _onShareDropped(dropped);
    });
    // Wait until saved settings (including dismissed_update_version) finish
    // loading so dismissed updates never re-prompt on cold start.
    _restoreSub = ref.listenManual<bool>(
      settingsRestoredProvider,
      (_, restored) {
        if (!restored || _initialUpdateChecked) return;
        _initialUpdateChecked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            AppUpdateCoordinator.checkAndPrompt(context, ref);
          }
        });
      },
      fireImmediately: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      AppUpdateCoordinator.checkAndPrompt(context, ref, onlyIfStale: true);
    }
  }

  @override
  void dispose() {
    _tabAnim.dispose();
    _restoreSub?.close();
    _restoreSub = null;
    WidgetsBinding.instance.removeObserver(this);
    AppUpdateCoordinator.disposeListener();
    super.dispose();
  }

  void _onShareDropped(int count) {
    if (!mounted || count <= 0) return;
    final c = AppColors.of(context);
    final label = count == 1
        ? '1 shared file was over 25 MB and was skipped. Open it inside SnapSpec instead.'
        : '$count shared files were over 25 MB and were skipped. Open them inside SnapSpec instead.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(label, style: TextStyle(color: c.onPrimary)),
      backgroundColor: c.danger,
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// A file arrived from another app: let the user choose between fitting for
  /// a portal spec, running Quick Compress / Resize, or opening the catalogue.
  Future<void> _onShared(List<InputFile> files) async {
    if (!mounted || files.isEmpty) return;
    final what =
        files.length == 1 ? '"${files.first.name}"' : '${files.length} files';
    final hasPdf = files.any((f) {
      try {
        return FileInputValidator.validateMagicBytes(f.bytes) ==
            SupportedDocMime.pdf;
      } catch (_) {
        return f.name.toLowerCase().endsWith('.pdf');
      }
    });
    final nav = Navigator.of(context);
    final c = AppColors.of(context);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Use $what', style: AppText.section.copyWith(color: c.ink)),
              const SizedBox(height: Space.xs),
              Text('Choose where to open your shared files on this device.',
                  style: AppText.caption.copyWith(color: c.mutedInk)),
              const SizedBox(height: Space.md),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.assignment_outlined, color: c.primary),
                title: const Text('Fit for an Exam or ID Portal'),
                subtitle:
                    const Text('SSC, UPSC, IBPS, PAN, Passport and 150+ specs'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(ctx);
                  nav.popUntil((r) => r.isFirst);
                  nav.push(MaterialPageRoute(
                    builder: (_) => HomeSearchScreen(
                      pickTitle: 'Which document is this?',
                      pickMessage:
                          'You shared $what. Pick the portal document it should be fitted for.',
                      onPick: (preset) => nav.pushReplacement(MaterialPageRoute(
                        builder: (_) => StudioEditorScreen(
                            preset: preset, initialFiles: files),
                      )),
                    ),
                  ));
                },
              ),
              Divider(height: 1, color: c.border),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                    hasPdf ? Icons.compress : Icons.photo_size_select_large,
                    color: c.primary),
                title: Text(hasPdf ? 'Compress PDF' : 'Resize photo to KB'),
                subtitle: Text(hasPdf
                    ? 'Shrink under a custom KB limit'
                    : 'Hit an exact KB limit or pixel size'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(ctx);
                  nav.popUntil((r) => r.isFirst);
                  nav.push(MaterialPageRoute(
                    builder: (_) => QuickToolScreen(
                      mode: hasPdf ? QuickToolMode.pdf : QuickToolMode.photo,
                      initialFiles: files,
                    ),
                  ));
                },
              ),
              if (!hasPdf) ...[
                Divider(height: 1, color: c.border),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.gesture, color: c.primary),
                  title: const Text('Signature cleaner'),
                  subtitle: const Text('White paper, crisp ink, cropped'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    nav.popUntil((r) => r.isFirst);
                    nav.push(MaterialPageRoute(
                      builder: (_) => QuickToolScreen(
                        mode: QuickToolMode.signature,
                        initialFiles: files,
                      ),
                    ));
                  },
                ),
                Divider(height: 1, color: c.border),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading:
                      Icon(Icons.picture_as_pdf_outlined, color: c.primary),
                  title: const Text('Images to PDF'),
                  subtitle: const Text('Combine shared photos into one PDF'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    nav.popUntil((r) => r.isFirst);
                    nav.push(MaterialPageRoute(
                      builder: (_) => ImagesToPdfScreen(
                        initialImages: [
                          for (final f in files) PickedFile(f.bytes, f.name)
                        ],
                      ),
                    ));
                  },
                ),
                if (files.length == 1) ...[
                  Divider(height: 1, color: c.border),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.crop_rotate, color: c.primary),
                    title: const Text('Straighten photo'),
                    subtitle: const Text('Flatten a tilted photo of a page'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      nav.popUntil((r) => r.isFirst);
                      nav.push(MaterialPageRoute(
                        builder: (_) => StraightenScreen(
                          initialPhoto:
                              PickedFile(files.first.bytes, files.first.name),
                        ),
                      ));
                    },
                  ),
                ],
              ] else ...[
                Divider(height: 1, color: c.border),
                if (files.length >= 2)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.merge_type, color: c.primary),
                    title: const Text('Merge PDFs'),
                    subtitle: const Text('Combine shared PDFs in order'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      nav.popUntil((r) => r.isFirst);
                      nav.push(MaterialPageRoute(
                        builder: (_) => MergePdfScreen(
                          initialFiles: [
                            for (final f in files) PickedFile(f.bytes, f.name)
                          ],
                        ),
                      ));
                    },
                  )
                else ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.call_split, color: c.primary),
                    title: const Text('Split & extract pages'),
                    subtitle: const Text('Pull selected pages into new PDFs'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      nav.popUntil((r) => r.isFirst);
                      nav.push(MaterialPageRoute(
                        builder: (_) => SplitPdfScreen(
                          initialFile:
                              PickedFile(files.first.bytes, files.first.name),
                        ),
                      ));
                    },
                  ),
                  Divider(height: 1, color: c.border),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lock_open_outlined, color: c.primary),
                    title: const Text('Unlock PDF'),
                    subtitle: const Text('Remove a known password'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      nav.popUntil((r) => r.isFirst);
                      nav.push(MaterialPageRoute(
                        builder: (_) => UnlockPdfScreen(
                          initialFile:
                              PickedFile(files.first.bytes, files.first.name),
                        ),
                      ));
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = AppColors.of(context);
    final widthClass = windowWidthClassOf(context);
    final useRail = widthClass != WindowWidthClass.compact;

    final homeLabel = l10n?.navHome ?? 'Home';
    final toolsLabel = l10n?.navTools ?? 'Tools';
    final vaultLabel = l10n?.navVault ?? 'Vault';
    final settingsLabel = l10n?.navSettings ?? 'Settings';

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final curvedTab =
        CurvedAnimation(parent: _tabAnim, curve: AppMotion.easeOut);
    final stack = IndexedStack(
      index: _index,
      children: [
        HomeScreen(
          onOpenVault: () => _selectTab(2),
          onOpenTools: () => _selectTab(1),
        ),
        ToolsScreen(isActive: _index == 1),
        VaultHistoryScreen(onGoHome: () => _selectTab(0)),
        const SettingsScreen(),
      ],
    );
    final body = reduceMotion
        ? stack
        : AnimatedBuilder(
            animation: curvedTab,
            builder: (_, child) => Opacity(
              opacity: 0.65 + 0.35 * curvedTab.value,
              child: Transform.translate(
                offset: Offset(0, 4 * (1 - curvedTab.value)),
                child: child,
              ),
            ),
            child: stack,
          );

    if (useRail) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _selectTab,
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(top: Space.md, bottom: Space.lg),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.primaryWash,
                    borderRadius: Radii.smAll,
                    border: c.highContrast ? c.cardBorder(c.primary) : null,
                  ),
                  child: Icon(Icons.crop_free, color: c.primary, size: 22),
                ),
              ),
              destinations: [
                NavigationRailDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home),
                  label: Text(homeLabel),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.handyman_outlined),
                  selectedIcon: const Icon(Icons.handyman),
                  label: Text(toolsLabel),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.folder_special_outlined),
                  selectedIcon: const Icon(Icons.folder_special),
                  label: Text(vaultLabel),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings),
                  label: Text(settingsLabel),
                ),
              ],
            ),
            VerticalDivider(
                width: 1, thickness: c.borderWidth, color: c.border),
            Expanded(child: body),
          ],
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: body,
      bottomNavigationBar: MediaQuery.withClampedTextScaling(
        maxScaleFactor: width < 360 ? 1.0 : 1.25,
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _selectTab,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: homeLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.handyman_outlined),
              selectedIcon: const Icon(Icons.handyman),
              label: toolsLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.folder_special_outlined),
              selectedIcon: const Icon(Icons.folder_special),
              label: vaultLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings),
              label: settingsLabel,
            ),
          ],
        ),
      ),
    );
  }
}
