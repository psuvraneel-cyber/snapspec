import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Responsive layout thresholds and container widths (dp).
abstract final class AppBreakpoints {
  static const double mediumMin = 600;
  static const double expandedMin = 840;
  static const double compactHeightMax = 500;
  static const double maxContentWidth = 840;
  static const double maxWideLayoutWidth = 1080;
  static const double maxFormWidth = 680;
  static const double maxBarWidth = 680;
}

/// Consistent spacing scale (dp).
abstract final class Space {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

/// Consistent corner-radius tokens (dp) and pre-built [BorderRadius] values.
abstract final class Radii {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 16;
  static const double xl = 18;
  static const double pill = 28;

  static const Radius rSm = Radius.circular(sm);
  static const Radius rMd = Radius.circular(md);
  static const Radius rLg = Radius.circular(lg);
  static const Radius rXl = Radius.circular(xl);
  static const Radius rPill = Radius.circular(pill);

  static const BorderRadius smAll = BorderRadius.all(rSm);
  static const BorderRadius mdAll = BorderRadius.all(rMd);
  static const BorderRadius lgAll = BorderRadius.all(rLg);
  static const BorderRadius xlAll = BorderRadius.all(rXl);
  static const BorderRadius pillAll = BorderRadius.all(rPill);
}

/// Elevation levels for raised surfaces.
abstract final class Elevations {
  static const double none = 0;
  static const double card = 3;
  static const double floating = 6;
}

/// SnapSpec type scale, all using the bundled Plus Jakarta Sans family.
abstract final class AppText {
  static const String family = AppType.fontFamily;

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.6,
    height: 1.15,
  );

  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  static const TextStyle section = TextStyle(
    fontFamily: family,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w400,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
  );

  static const TextStyle numbers = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w800,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextTheme textTheme = TextTheme(
    headlineSmall: display,
    titleLarge: title,
    titleMedium: section,
    bodyLarge: body,
    bodyMedium: body,
    labelLarge: bodyStrong,
    bodySmall: caption,
  );
}

/// Shared motion curves and duration tokens calibrated for crisp, interruptible
/// native Android transitions without ease-in lag or unbounded overshoot.
abstract final class AppMotion {
  static const Curve easeOut = Cubic(0.23, 1.0, 0.32, 1.0);
  static const Curve easeInOut = Cubic(0.77, 0.0, 0.175, 1.0);
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration ui = Duration(milliseconds: 220);
  static const Duration modal = Duration(milliseconds: 280);
  static const Duration pressDown = Duration(milliseconds: 120);
  static const Duration pressUp = Duration(milliseconds: 180);
  static const Duration ring = Duration(milliseconds: 650);
}
