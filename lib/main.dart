import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/providers.dart';
import 'core/settings_store.dart';
import 'core/theme/app_palette.dart';
import 'features/gate/internet_gate.dart';
import 'features/home/home_shell.dart';
import 'l10n/app_localizations.dart';

export 'core/providers.dart'
    show documentRepositoryProvider, highContrastProvider;

bool _fontLicenseRegistered = false;

/// Registers the bundled Plus Jakarta Sans SIL OFL licence with Flutter's
/// licence page. Safe to call multiple times (idempotent).
void registerFontLicenses() {
  if (_fontLicenseRegistered) return;
  _fontLicenseRegistered = true;
  LicenseRegistry.addLicense(() async* {
    final text =
        await rootBundle.loadString('assets/fonts/PlusJakartaSans/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Plus Jakarta Sans'], text);
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  // Draw behind the status and navigation bars; screens pick icon colours.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));
  runApp(const ProviderScope(child: DocumentShrinkingApp()));
}

ThemeData buildAppTheme({required bool highContrast}) {
  final c = highContrast ? AppColors.highContrastLight : AppColors.standard;
  final scheme = highContrast
      ? const ColorScheme.highContrastLight(
          primary: Color(0xFF0B2A8A),
          surface: Colors.white,
        )
      : ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          primary: c.primary,
          surface: c.surface,
        );
  const family = AppType.fontFamily;
  const textTheme = TextTheme(
    headlineSmall: TextStyle(
      fontFamily: family,
      fontSize: 28,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      height: 1.15,
    ),
    titleLarge: TextStyle(
      fontFamily: family,
      fontSize: 20,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
    ),
    titleMedium: TextStyle(
      fontFamily: family,
      fontSize: 18,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
    ),
    bodyLarge: TextStyle(
      fontFamily: family,
      fontSize: 15,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      fontFamily: family,
      fontSize: 15,
      fontWeight: FontWeight.w400,
    ),
    labelLarge: TextStyle(
      fontFamily: family,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
    bodySmall: TextStyle(
      fontFamily: family,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    ),
  );
  return ThemeData(
    fontFamily: family,
    textTheme: textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: c.canvas,
      foregroundColor: c.ink,
      scrolledUnderElevation: 0,
      // Dark status-bar icons on light pages.
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      titleTextStyle: TextStyle(
        fontFamily: family,
        color: c.ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
    ),
    // One calm, consistent transition for every page.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    dividerColor: c.border,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.highContrast ? Colors.white : null,
      indicatorColor: c.highContrast ? const Color(0xFFD6DEFF) : c.primaryWash,
    ),
    extensions: [c],
    useMaterial3: true,
  );
}

class DocumentShrinkingApp extends ConsumerStatefulWidget {
  /// Injectable for tests; defaults to the on-device settings file.
  final SettingsStore? settingsStore;

  const DocumentShrinkingApp({super.key, this.settingsStore});

  @override
  ConsumerState<DocumentShrinkingApp> createState() =>
      _DocumentShrinkingAppState();
}

class _DocumentShrinkingAppState extends ConsumerState<DocumentShrinkingApp> {
  late final SettingsStore _settings = widget.settingsStore ?? SettingsStore();

  @override
  void initState() {
    super.initState();
    _restoreSettings();
  }

  Future<void> _restoreSettings() async {
    final saved = await _settings.load();
    if (!mounted) return;
    if (saved['high_contrast'] == true) {
      ref.read(highContrastProvider.notifier).state = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(highContrastProvider, (prev, next) {
      if (prev != next) _settings.save({'high_contrast': next});
    });
    final highContrast = ref.watch(highContrastProvider);

    return MaterialApp(
      title: 'SnapSpec: Photo & PDF Tools',
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildAppTheme(highContrast: highContrast),
      // The internet gate wraps the navigator so it also covers pushed screens.
      builder: (context, child) => InternetGate(child: child!),
      home: const HomeShell(),
    );
  }
}
