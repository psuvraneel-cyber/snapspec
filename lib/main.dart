import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/ads/ad_service.dart';
import 'core/billing/billing_service.dart';
import 'core/billing/pro_controller.dart';
import 'core/billing/revenuecat_billing_service.dart';
import 'core/monetization/allowance.dart';
import 'core/monetization/entitlement.dart';
import 'core/providers.dart';
import 'core/settings_store.dart';
import 'core/theme/app_palette.dart';
import 'core/theme/tokens.dart';
import 'core/utils/temp_files.dart';
import 'core/pdf/pdf_tools.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxFlutterInitialize;
import 'features/gate/internet_gate.dart';
import 'features/home/home_shell.dart';
import 'l10n/app_localizations.dart';

export 'core/providers.dart'
    show documentRepositoryProvider, highContrastProvider, themeModeProvider;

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
  unawaited(TempFiles.purgeShareDir());
  // PDF tools run on PDFium; initialised lazily on first use.
  PdfTools.initializer = pdfrxFlutterInitialize;
  registerFontLicenses();
  // Draw behind the status and navigation bars; screens pick icon colours.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));
  runApp(ProviderScope(
    overrides: [
      // Real Google Play Billing only in the app itself (tests use the
      // no-op default). RevenueCat when its key is built in, else Play
      // Billing directly.
      billingServiceProvider.overrideWith((ref) {
        final BillingService s = kDemoPlans
            ? DemoBillingService()
            : (kRevenueCatAndroidKey.isNotEmpty &&
                    defaultTargetPlatform == TargetPlatform.android)
                ? RevenueCatBillingService(kRevenueCatAndroidKey)
                : PlayBillingService();
        ref.onDispose(s.dispose);
        return s;
      }),
    ],
    child: const DocumentShrinkingApp(),
  ));
}

ThemeData buildAppTheme({
  required bool highContrast,
  Brightness brightness = Brightness.light,
}) {
  final isDark = !highContrast && brightness == Brightness.dark;
  final c = highContrast
      ? AppColors.highContrastLight
      : (isDark ? AppColors.dark : AppColors.standard);
  final scheme = highContrast
      ? const ColorScheme.highContrastLight(
          primary: Color(0xFF0B2A8A),
          surface: Colors.white,
        )
      : ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: isDark ? Brightness.dark : Brightness.light,
          primary: c.primary,
          onPrimary: c.onPrimary,
          surface: c.surface,
          onSurface: c.ink,
          error: c.danger,
          onError: c.onPrimary,
        );
  return ThemeData(
    brightness: isDark ? Brightness.dark : Brightness.light,
    fontFamily: AppText.family,
    textTheme: AppText.textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.canvas,
    cardColor: c.surface,
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? c.surface : null,
      contentTextStyle: isDark ? AppText.body.copyWith(color: c.ink) : null,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.canvas,
      foregroundColor: c.ink,
      scrolledUnderElevation: Elevations.none,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      ),
      titleTextStyle: AppText.title.copyWith(color: c.ink),
    ),
    // One calm, consistent transition for every page.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    dividerColor: c.border,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.highContrast ? Colors.white : c.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.highContrast ? const Color(0xFFD6DEFF) : c.primaryWash,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color:
                states.contains(WidgetState.selected) ? c.primary : c.mutedInk,
          )),
      labelTextStyle:
          WidgetStateProperty.resolveWith((states) => AppText.caption.copyWith(
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w700
                    : FontWeight.w500,
                color:
                    states.contains(WidgetState.selected) ? c.ink : c.mutedInk,
              )),
    ),
    extensions: [c],
    useMaterial3: true,
  );
}

String _encodeThemeMode(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };

ThemeMode _decodeThemeMode(Object? raw) => switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

class DocumentShrinkingApp extends ConsumerStatefulWidget {
  /// Injectable for tests; defaults to the on-device settings file.
  final SettingsStoreBase? settingsStore;

  const DocumentShrinkingApp({super.key, this.settingsStore});

  @override
  ConsumerState<DocumentShrinkingApp> createState() =>
      _DocumentShrinkingAppState();
}

class _DocumentShrinkingAppState extends ConsumerState<DocumentShrinkingApp> {
  late final SettingsStoreBase _settings =
      widget.settingsStore ?? SettingsStore();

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
    if (saved['theme_mode'] != null) {
      ref.read(themeModeProvider.notifier).state =
          _decodeThemeMode(saved['theme_mode']);
    }
    ref.read(allowanceProvider.notifier).restore(saved);
    ref.read(entitlementProvider.notifier).restore(saved);
    ref.read(settingsRestoredProvider.notifier).state = true;
    // Listens for purchases and asks Google Play for the current status.
    ref.read(proControllerProvider).start();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(highContrastProvider, (prev, next) {
      if (prev != next) _settings.save({'high_contrast': next});
    });
    ref.listen<ThemeMode>(themeModeProvider, (prev, next) {
      if (prev != next) {
        _settings.save({'theme_mode': _encodeThemeMode(next)});
      }
    });
    ref.listen<AllowanceState>(allowanceProvider, (prev, next) {
      if (ref.read(settingsRestoredProvider)) {
        _settings.save(AllowanceNotifier.toJson(next));
      }
    });
    ref.listen<ProStatus>(entitlementProvider, (prev, next) {
      if (ref.read(settingsRestoredProvider)) {
        _settings.save(EntitlementNotifier.toJson(next));
      }
    });
    ref.listen<bool>(isProProvider, (prev, isPro) {
      // SnapSpec Pro stops ads at once; if Pro ends, ads may start again.
      if (prev != isPro) ref.read(adServiceProvider).setEnabled(!isPro);
    });
    final highContrast = ref.watch(highContrastProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'SnapSpec: Photo & PDF Tools',
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildAppTheme(
        highContrast: highContrast,
        brightness: Brightness.light,
      ),
      darkTheme: buildAppTheme(
        highContrast: highContrast,
        brightness: Brightness.dark,
      ),
      themeMode: highContrast ? ThemeMode.light : themeMode,
      // The internet gate wraps the navigator so it also covers pushed screens.
      builder: (context, child) => InternetGate(child: child!),
      home: const HomeShell(),
    );
  }
}
