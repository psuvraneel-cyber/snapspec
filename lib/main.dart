import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/ads/ad_service.dart';
import 'core/billing/billing_service.dart';
import 'core/billing/pro_controller.dart';
import 'core/billing/revenuecat_billing_service.dart';
import 'core/database/document_repository.dart';
import 'core/monetization/allowance.dart';
import 'core/monetization/entitlement.dart';
import 'core/providers.dart';
import 'core/settings_store.dart';
import 'core/theme/app_palette.dart';
import 'core/theme/tokens.dart';
import 'core/update/app_update_service.dart';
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

/// Root scaffold messenger key so long-lived flows (such as Play flexible
/// update completion) can show snackbars even if the triggering screen exits.
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppUpdateCoordinator.defaultMessengerKey = appScaffoldMessengerKey;
  unawaited(TempFiles.purgeShareDir());
  unawaited(TempFiles.purgeInboundShareDir());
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
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.primary,
      selectionColor: c.primaryWash,
      selectionHandleColor: c.primary,
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: Radii.rSm,
      thickness: const WidgetStatePropertyAll(6),
      thumbColor: WidgetStatePropertyAll(c.mutedInk.withValues(alpha: 0.35)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      labelStyle: AppText.body.copyWith(color: c.mutedInk),
      hintStyle: AppText.body.copyWith(color: c.mutedInk),
      border: OutlineInputBorder(
        borderRadius: Radii.mdAll,
        borderSide: BorderSide(color: c.border, width: c.borderWidth),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: Radii.mdAll,
        borderSide: BorderSide(color: c.border, width: c.borderWidth),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: Radii.mdAll,
        borderSide: BorderSide(color: c.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: Radii.mdAll,
        borderSide: BorderSide(color: c.danger, width: c.borderWidth),
      ),
    ),
    chipTheme: ChipThemeData(
      brightness: isDark ? Brightness.dark : Brightness.light,
      backgroundColor: c.surface,
      selectedColor: c.primaryWash,
      secondarySelectedColor: c.primaryWash,
      checkmarkColor: c.primary,
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 6),
      shape: const RoundedRectangleBorder(borderRadius: Radii.pillAll),
      side: BorderSide(color: c.border, width: c.borderWidth),
      labelStyle: AppText.caption.copyWith(
        fontWeight: FontWeight.w600,
        color: c.ink,
      ),
      secondaryLabelStyle: AppText.caption.copyWith(
        fontWeight: FontWeight.w600,
        color: c.primary,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.primary,
        side: BorderSide(color: c.border, width: c.borderWidth),
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.primary,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.primary,
      inactiveTrackColor: c.trackMuted,
      thumbColor: c.primary,
      overlayColor: c.primary.withValues(alpha: 0.14),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.highContrast ? Colors.white : c.surface,
      indicatorColor: c.highContrast ? const Color(0xFFD6DEFF) : c.primaryWash,
      selectedIconTheme: IconThemeData(color: c.primary),
      unselectedIconTheme: IconThemeData(color: c.mutedInk),
      selectedLabelTextStyle: AppText.caption.copyWith(
        fontWeight: FontWeight.w700,
        color: c.ink,
      ),
      unselectedLabelTextStyle: AppText.caption.copyWith(
        fontWeight: FontWeight.w500,
        color: c.mutedInk,
      ),
    ),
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

String _encodeUserGoal(UserGoal goal) => switch (goal) {
      UserGoal.exams => 'exams',
      UserGoal.govtId => 'govt_id',
      UserGoal.tools => 'tools',
      UserGoal.unset => 'unset',
    };

UserGoal _decodeUserGoal(Object? raw) => switch (raw) {
      'exams' => UserGoal.exams,
      'govt_id' => UserGoal.govtId,
      'tools' => UserGoal.tools,
      _ => UserGoal.unset,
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
  late final DocumentRepository _repo;
  String? _lastCustomPresetsJson;

  @override
  void initState() {
    super.initState();
    AppUpdateCoordinator.defaultMessengerKey = appScaffoldMessengerKey;
    _repo = ref.read(documentRepositoryProvider)
      ..addListener(_saveCustomPresets);
    _restoreSettings();
  }

  @override
  void dispose() {
    _repo.removeListener(_saveCustomPresets);
    super.dispose();
  }

  void _saveCustomPresets() {
    if (!mounted || !ref.read(settingsRestoredProvider)) return;
    final list = _repo.exportCustomPresetsJson();
    final encoded = jsonEncode(list);
    if (encoded == _lastCustomPresetsJson) return;
    _lastCustomPresetsJson = encoded;
    _settings.save({'custom_presets': list});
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
    if (saved['user_goal'] != null) {
      ref.read(userGoalProvider.notifier).state =
          _decodeUserGoal(saved['user_goal']);
    }
    ref.read(onboardingDoneProvider.notifier).state =
        saved['onboarding_done'] == true;
    if (saved['rating_prompt_done'] == true) {
      ref.read(ratingPromptDoneProvider.notifier).state = true;
    }
    // Hindi ARB covers only starter keys; keep English active until all
    // user-facing screens are translated so users never get a mixed-language UI.
    if (saved['app_locale'] == 'en') {
      ref.read(appLocaleCodeProvider.notifier).state = 'en';
    }
    final dismissedVer = saved['dismissed_update_version'];
    if (dismissedVer is num) {
      ref.read(dismissedUpdateVersionProvider.notifier).state =
          dismissedVer.toInt();
    }
    ref
        .read(documentRepositoryProvider)
        .loadCustomPresetsFromJson(saved['custom_presets']);
    _lastCustomPresetsJson = jsonEncode(
        ref.read(documentRepositoryProvider).exportCustomPresetsJson());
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
    ref.listen<UserGoal>(userGoalProvider, (prev, next) {
      if (prev != next && ref.read(settingsRestoredProvider)) {
        _settings.save({'user_goal': _encodeUserGoal(next)});
      }
    });
    ref.listen<bool>(onboardingDoneProvider, (prev, next) {
      if (prev != next && ref.read(settingsRestoredProvider)) {
        _settings.save({'onboarding_done': next});
      }
    });
    ref.listen<bool>(ratingPromptDoneProvider, (prev, next) {
      if (prev != next && ref.read(settingsRestoredProvider)) {
        _settings.save({'rating_prompt_done': next});
      }
    });
    ref.listen<String>(appLocaleCodeProvider, (prev, next) {
      if (prev != next && ref.read(settingsRestoredProvider)) {
        _settings.save({'app_locale': next});
      }
    });
    ref.listen<int?>(dismissedUpdateVersionProvider, (prev, next) {
      if (prev != next && ref.read(settingsRestoredProvider)) {
        _settings.save({'dismissed_update_version': next});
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
    final localeCode = ref.watch(appLocaleCodeProvider);

    return MaterialApp(
      scaffoldMessengerKey: appScaffoldMessengerKey,
      title: 'SnapSpec: Photo & PDF Tools',
      debugShowCheckedModeBanner: false,
      locale: Locale(localeCode),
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
