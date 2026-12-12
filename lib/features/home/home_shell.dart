import 'package:flutter/material.dart';

import '../../core/security/file_validator.dart';
import '../../core/share_intake.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../models/input_file.dart';
import '../home_search/home_search_screen.dart';
import '../quick_tools/quick_tool_screen.dart';
import '../studio_editor/studio_editor_screen.dart';

import '../../l10n/app_localizations.dart';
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
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    ShareIntake.listen(_onShared);
    ShareIntake.initial().then((files) {
      if (files.isNotEmpty) _onShared(files);
    });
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
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(
            onOpenVault: () => setState(() => _index = 2),
            onOpenTools: () => setState(() => _index = 1),
          ),
          ToolsScreen(isActive: _index == 1),
          VaultHistoryScreen(onGoHome: () => setState(() => _index = 0)),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: l10n?.navHome ?? 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.handyman_outlined),
            selectedIcon: Icon(Icons.handyman),
            label: 'Tools',
          ),
          NavigationDestination(
            icon: const Icon(Icons.folder_special_outlined),
            selectedIcon: const Icon(Icons.folder_special),
            label: l10n?.navVault ?? 'Vault',
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n?.navSettings ?? 'Settings',
          ),
        ],
      ),
    );
  }
}
