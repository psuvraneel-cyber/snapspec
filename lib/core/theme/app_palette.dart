import 'package:flutter/material.dart';

/// Badge tint: `ink` for text/icons, `wash` for the badge background.
class Tint {
  final Color ink;
  final Color wash;
  const Tint(this.ink, this.wash);
}

/// Navy of the Android splash and boot screen (kept identical on purpose so
/// the hand-over from the system splash is seamless; same in every theme).
const Color splashNavy = Color(0xFF001559);

/// Subtitle and progress-track tints used on [splashNavy].
const Color splashSubtitle = Color(0xFFB9C6F2);
const Color splashTrack = Color(0x33FFFFFF);

enum TintKey { blue, indigo, teal, rose, amber, emerald, slate }

/// SnapSpec colour tokens, delivered through the theme so the high-contrast
/// setting changes every screen. Read with `AppColors.of(context)`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final bool highContrast;
  final bool isDark;
  final Color canvas;
  final Color surface;
  final Color ink;
  final Color mutedInk;
  final Color border;
  final Color primary;
  final Color onPrimary;
  final Color primaryWash;
  final Color verified;
  final Color verifiedWash;
  final Color warning;
  final Color warningWash;
  final Color danger;

  /// Card drop shadow (transparent in high contrast, which uses borders).
  final Color shadow;

  /// Unfilled part of progress tracks and skeleton placeholders.
  final Color trackMuted;
  final Gradient headerGradient;
  final Color onHeader;
  final double borderWidth;
  final Map<TintKey, Tint> tints;

  const AppColors({
    required this.highContrast,
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.ink,
    required this.mutedInk,
    required this.border,
    required this.primary,
    required this.onPrimary,
    required this.primaryWash,
    required this.verified,
    required this.verifiedWash,
    required this.warning,
    required this.warningWash,
    required this.danger,
    required this.shadow,
    required this.trackMuted,
    required this.headerGradient,
    required this.onHeader,
    required this.borderWidth,
    required this.tints,
  });

  static const standard = AppColors(
    highContrast: false,
    isDark: false,
    canvas: Color(0xFFF8FAFC),
    surface: Colors.white,
    ink: Color(0xFF0F172A),
    mutedInk: Color(0xFF475569),
    border: Color(0xFFE2E8F0),
    primary: Color(0xFF1D4ED8),
    onPrimary: Colors.white,
    primaryWash: Color(0xFFE0E9FF),
    verified: Color(0xFF047857),
    verifiedWash: Color(0xFFD7F2E6),
    warning: Color(0xFF92400E),
    warningWash: Color(0xFFFDEBD3),
    danger: Color(0xFFB91C1C),
    shadow: Color(0x401E293B),
    trackMuted: Color(0xFFE0E9FF),
    headerGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1D4ED8), Color(0xFF2B4BD8), Color(0xFF3730A3)],
    ),
    onHeader: Colors.white,
    borderWidth: 1,
    tints: {
      TintKey.blue: Tint(Color(0xFF1D4ED8), Color(0xFFE0E9FF)),
      TintKey.indigo: Tint(Color(0xFF3730A3), Color(0xFFE4E4FB)),
      TintKey.teal: Tint(Color(0xFF0F766E), Color(0xFFD5F3EF)),
      TintKey.rose: Tint(Color(0xFFBE123C), Color(0xFFFDE2E7)),
      TintKey.amber: Tint(Color(0xFF92400E), Color(0xFFFDEBD3)),
      TintKey.emerald: Tint(Color(0xFF047857), Color(0xFFD7F2E6)),
      TintKey.slate: Tint(Color(0xFF334155), Color(0xFFE8EDF3)),
    },
  );

  /// Deep navy canvas and slate surfaces with light, WCAG-AA legible inks.
  static const dark = AppColors(
    highContrast: false,
    isDark: true,
    canvas: Color(0xFF0B1220),
    surface: Color(0xFF121B2E),
    ink: Color(0xFFE6ECFF),
    mutedInk: Color(0xFFA5B4CF),
    border: Color(0xFF24324F),
    primary: Color(0xFF8FB0FF),
    onPrimary: Color(0xFF0B1220),
    primaryWash: Color(0xFF1C2A4D),
    verified: Color(0xFF5EE0A8),
    verifiedWash: Color(0xFF0F2E25),
    warning: Color(0xFFF6B26B),
    warningWash: Color(0xFF33240F),
    danger: Color(0xFFFF8A8A),
    shadow: Color(0x66000000),
    trackMuted: Color(0xFF1C2A4D),
    headerGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1B2F7A), Color(0xFF2A2475)],
    ),
    onHeader: Colors.white,
    borderWidth: 1,
    tints: {
      TintKey.blue: Tint(Color(0xFF9DB8FF), Color(0xFF1C2A4D)),
      TintKey.indigo: Tint(Color(0xFFB7B3FF), Color(0xFF252257)),
      TintKey.teal: Tint(Color(0xFF6EE3D3), Color(0xFF0E2E2B)),
      TintKey.rose: Tint(Color(0xFFFF9DB3), Color(0xFF3A1622)),
      TintKey.amber: Tint(Color(0xFFFFC27A), Color(0xFF33240F)),
      TintKey.emerald: Tint(Color(0xFF73E2B0), Color(0xFF0F2E25)),
      TintKey.slate: Tint(Color(0xFFC7D0E0), Color(0xFF1E2738)),
    },
  );

  /// Pure white surfaces, near-black text, thick dark borders, no gradients.
  static const highContrastLight = AppColors(
    highContrast: true,
    isDark: false,
    canvas: Colors.white,
    surface: Colors.white,
    ink: Colors.black,
    mutedInk: Color(0xFF1F2937),
    border: Color(0xFF111827),
    primary: Color(0xFF0B2A8A),
    onPrimary: Colors.white,
    primaryWash: Colors.white,
    verified: Color(0xFF064E3B),
    verifiedWash: Colors.white,
    warning: Color(0xFF7C2D12),
    warningWash: Colors.white,
    danger: Color(0xFF7F1D1D),
    shadow: Color(0x00000000),
    trackMuted: Color(0xFFD1D5DB),
    headerGradient: LinearGradient(
      colors: [Color(0xFF0B1F5C), Color(0xFF0B1F5C)],
    ),
    onHeader: Colors.white,
    borderWidth: 2,
    tints: {
      TintKey.blue: Tint(Color(0xFF0B2A8A), Colors.white),
      TintKey.indigo: Tint(Color(0xFF1E1B4B), Colors.white),
      TintKey.teal: Tint(Color(0xFF042F2E), Colors.white),
      TintKey.rose: Tint(Color(0xFF4C0519), Colors.white),
      TintKey.amber: Tint(Color(0xFF451A03), Colors.white),
      TintKey.emerald: Tint(Color(0xFF022C22), Colors.white),
      TintKey.slate: Tint(Colors.black, Colors.white),
    },
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? standard;

  Tint tint(TintKey key) => tints[key]!;

  Tint categoryTint(String category) => tint(switch (category) {
        'Exams' => TintKey.blue,
        'Banking' => TintKey.teal,
        'University' => TintKey.rose,
        'Govt_ID' => TintKey.amber,
        _ => TintKey.slate,
      });

  /// Border for cards; uses the high-contrast width automatically.
  Border cardBorder([Color? color]) =>
      Border.all(color: color ?? border, width: borderWidth);

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(covariant AppColors? other, double t) =>
      (other == null || t < 0.5) ? this : other;
}

/// Typography helpers that do not depend on colour.
class AppType {
  static const String fontFamily = 'PlusJakartaSans';

  /// Numbers with units (KB, px, DPI): Plus Jakarta Sans with tabular figures.
  /// (Android's fallback monospace font renders wide, uneven gaps.)
  static const TextStyle numbers = TextStyle(
    fontFamily: fontFamily,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
