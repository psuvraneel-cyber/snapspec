import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/monetization/allowance.dart';
import '../../../core/monetization/entitlement.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/portal_group.dart';
import '../../privacy/privacy_promise_screen.dart';
import '../../pro/pro_screen.dart';

class HomeHeader extends ConsumerWidget {
  final void Function({String? category}) onSearch;

  const HomeHeader({super.key, required this.onSearch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final short = isCompactHeight(context);
    final isPro = ref.watch(isProProvider);
    final freeLeft = ref.watch(freeUsesLeftProvider);
    final limit = AllowanceNotifier.monthlyFreeUses;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: c.headerGradient,
          borderRadius: const BorderRadius.vertical(bottom: Radii.rPill),
          boxShadow: (c.isDark || c.highContrast)
              ? null
              : [
                  BoxShadow(
                    color: c.primary.withValues(alpha: 0.24),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            if (!c.highContrast)
              const Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _ViewfinderBackdropPainter()),
                ),
              ),
            SafeArea(
              bottom: false,
              child: AdaptiveCenter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.xl,
                    short ? Space.sm : Space.lg,
                    Space.xl,
                    short ? Space.lg : Space.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: c.onHeader.withValues(alpha: 0.18),
                              borderRadius: Radii.smAll,
                              border: Border.all(
                                color: c.onHeader.withValues(alpha: 0.24),
                              ),
                            ),
                            child: Icon(Icons.crop_free_rounded,
                                color: c.onHeader, size: 20),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              'SnapSpec',
                              overflow: TextOverflow.ellipsis,
                              style: AppText.section.copyWith(
                                color: c.onHeader,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          _HeaderStatusPill(
                            isPro: isPro,
                            freeLeft: freeLeft,
                            limit: limit,
                            onHeader: c.onHeader,
                            onTap: () => ProScreen.open(context),
                          ),
                        ],
                      ),
                      SizedBox(height: short ? Space.sm : Space.lg),
                      Text(
                        l10n?.homeHeadline ?? 'Private PDF & photo tools',
                        style: AppText.display.copyWith(
                          color: c.onHeader,
                          fontSize: short ? 24 : 28,
                          letterSpacing: -0.7,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Semantics(
                        button: true,
                        label: 'Your files never leave your phone',
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: Radii.pillAll,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PrivacyPromiseScreen(),
                            ),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              widthFactor: 1,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Space.md,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: c.onHeader.withValues(alpha: 0.14),
                                  borderRadius: Radii.pillAll,
                                  border: Border.all(
                                    color: c.onHeader.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.verified_user_outlined,
                                        size: 14, color: c.onHeader),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Your files never leave your phone',
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.caption.copyWith(
                                          color: c.onHeader,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(Icons.chevron_right_rounded,
                                        size: 14,
                                        color:
                                            c.onHeader.withValues(alpha: 0.85)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: short ? Space.sm : Space.md),
                      Pressable(
                        pressedScale: 0.985,
                        child: Semantics(
                          button: true,
                          label: l10n?.searchExamOrId ??
                              'Search tools, forms or exams',
                          excludeSemantics: true,
                          child: Material(
                            color: c.surface,
                            elevation: c.isDark || c.highContrast
                                ? Elevations.none
                                : Elevations.floating,
                            shadowColor: c.shadow,
                            shape: RoundedRectangleBorder(
                              borderRadius: Radii.pillAll,
                              side: c.isDark || c.highContrast
                                  ? BorderSide(
                                      color: c.border, width: c.borderWidth)
                                  : BorderSide.none,
                            ),
                            child: InkWell(
                              borderRadius: Radii.pillAll,
                              onTap: () => onSearch(),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 56),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                      Space.xl, Space.md, Space.md, Space.md),
                                  child: Row(
                                    children: [
                                      Icon(Icons.search_rounded,
                                          color: c.primary),
                                      const SizedBox(width: Space.md),
                                      Expanded(
                                        child: Text(
                                          l10n?.searchExamOrId ??
                                              'Search tools or exams',
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.body
                                              .copyWith(color: c.mutedInk),
                                        ),
                                      ),
                                      const SizedBox(width: Space.sm),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: Space.sm, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: c.primaryWash,
                                          borderRadius: Radii.pillAll,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.tune_rounded,
                                                size: 14, color: c.primary),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Specs',
                                              style: AppText.caption.copyWith(
                                                color: c.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderStatusPill extends StatelessWidget {
  final bool isPro;
  final int freeLeft;
  final int limit;
  final Color onHeader;
  final VoidCallback onTap;

  const _HeaderStatusPill({
    required this.isPro,
    required this.freeLeft,
    required this.limit,
    required this.onHeader,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = isPro
        ? 'Pro'
        : freeLeft > 0
            ? '$freeLeft free'
            : 'Go Pro';
    return Semantics(
      button: true,
      label: isPro
          ? 'SnapSpec Pro active'
          : '$freeLeft of $limit free uses left. Tap for SnapSpec Pro.',
      child: InkWell(
        borderRadius: Radii.pillAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
              decoration: BoxDecoration(
                color: onHeader.withValues(alpha: isPro ? 0.24 : 0.16),
                borderRadius: Radii.pillAll,
                border: Border.all(color: onHeader.withValues(alpha: 0.28)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPro
                        ? Icons.workspace_premium_rounded
                        : Icons.auto_awesome_rounded,
                    size: 15,
                    color: onHeader,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: AppText.caption.copyWith(
                      color: onHeader,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppType.numbers.fontFeatures,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Subtle architectural crop-mark motif and radial sheen painted behind the
/// hero header, echoing SnapSpec's precision document-framing identity.
class _ViewfinderBackdropPainter extends CustomPainter {
  const _ViewfinderBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.85, -0.75),
        radius: 1.0,
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glowPaint);

    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;

    final r = Rect.fromLTWH(size.width - 132, 18, 108, 108);
    const arm = 20.0;
    // Four delicate viewfinder corner marks.
    canvas.drawPath(
      Path()
        ..moveTo(r.left, r.top + arm)
        ..lineTo(r.left, r.top)
        ..lineTo(r.left + arm, r.top)
        ..moveTo(r.right - arm, r.top)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right, r.top + arm)
        ..moveTo(r.left, r.bottom - arm)
        ..lineTo(r.left, r.bottom)
        ..lineTo(r.left + arm, r.bottom)
        ..moveTo(r.right - arm, r.bottom)
        ..lineTo(r.right, r.bottom)
        ..lineTo(r.right, r.bottom - arm),
      ringPaint,
    );

    final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.05);
    canvas.drawCircle(
        Offset(size.width * 0.12, size.height * 0.85), 64, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class HomeSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const HomeSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl, bottom: Space.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: AppText.section.copyWith(color: c.ink),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class PortalMonogram extends StatelessWidget {
  final PortalGroup group;

  const PortalMonogram(this.group, {super.key});

  static const double size = 44;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = c.tint(group.tintKey);
    return Hero(
      tag: 'portal-badge-${group.portalName}',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.wash,
          borderRadius: Radii.smAll,
          border: c.highContrast
              ? c.cardBorder(t.ink)
              : Border.all(color: t.ink.withValues(alpha: 0.18)),
        ),
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: Text(
              group.monogram,
              style: AppText.caption.copyWith(
                color: t.ink,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
