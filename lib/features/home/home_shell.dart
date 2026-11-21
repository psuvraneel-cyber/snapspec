import 'package:flutter/material.dart';

import '../../core/share_intake.dart';
import '../../models/input_file.dart';
import '../home_search/home_search_screen.dart';
import '../studio_editor/studio_editor_screen.dart';

import '../../l10n/app_localizations.dart';
import '../settings/settings_screen.dart';
import '../tools/tools_screen.dart';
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

  /// A file arrived from another app: ask which document it is for, then
  /// open the Studio with it loaded.
  void _onShared(List<InputFile> files) {
    if (!mounted) return;
    final what =
        files.length == 1 ? '"${files.first.name}"' : '${files.length} files';
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(
      builder: (_) => HomeSearchScreen(
        pickTitle: 'Which document is this?',
        pickMessage:
            'You shared $what. Pick the portal document it should be fitted for.',
        onPick: (preset) => nav.pushReplacement(MaterialPageRoute(
          builder: (_) =>
              StudioEditorScreen(preset: preset, initialFiles: files),
        )),
      ),
    ));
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
          const ToolsScreen(),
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
