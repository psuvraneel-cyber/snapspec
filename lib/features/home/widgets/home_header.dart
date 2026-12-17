import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/portal_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HomeHeader extends StatelessWidget {
  final void Function({String? category}) onSearch;

  const HomeHeader({super.key, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final l10n = AppLocalizations.of(context);
    final short = isCompactHeight(context);
    // Light status-bar icons over the navy header.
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
        ),
        child: SafeArea(
          bottom: false,
          child: AdaptiveCenter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Space.xl,
                short ? Space.sm : Space.xl,
                Space.xl,
                short ? Space.lg : Space.xxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.onHeader.withValues(alpha: 0.18),
                          borderRadius: Radii.smAll,
                        ),
                        child:
                            Icon(Icons.crop_free, color: c.onHeader, size: 20),
                      ),
                      const SizedBox(width: Space.md),
                      Flexible(
                        child: Text(
                          'SnapSpec',
                          overflow: TextOverflow.ellipsis,
                          style: AppText.section.copyWith(color: c.onHeader),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: short ? Space.md : Space.xxl),
                  Text(
                    l10n?.homeHeadline ?? 'Private PDF & photo tools',
                    style: AppText.display.copyWith(color: c.onHeader),
                  ),
                  const SizedBox(height: Space.sm),
                  Row(
                    children: [
                      Icon(Icons.lock_outline,
                          size: 16, color: c.onHeader.withValues(alpha: 0.9)),
                      const SizedBox(width: Space.xs),
                      Flexible(
                        child: Text(
                          'Everything happens on your phone. Nothing is uploaded.',
                          style: AppText.body.copyWith(
                              color: c.onHeader.withValues(alpha: 0.9)),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: short ? Space.md : Space.xl),
                  Semantics(
                    button: true,
                    label:
                        l10n?.searchExamOrId ?? 'Search tools, forms or exams',
                    excludeSemantics: true,
                    child: Material(
                      color: c.surface,
                      elevation:
                          c.isDark ? Elevations.none : Elevations.floating,
                      shadowColor: c.shadow,
                      shape: RoundedRectangleBorder(
                        borderRadius: Radii.pillAll,
                        side: c.isDark || c.highContrast
                            ? BorderSide(color: c.border, width: c.borderWidth)
                            : BorderSide.none,
                      ),
                      child: InkWell(
                        borderRadius: Radii.pillAll,
                        onTap: () => onSearch(),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Space.xl, vertical: Space.md),
                            child: Row(
                              children: [
                                Icon(Icons.search, color: c.primary),
                                const SizedBox(width: Space.md),
                                Flexible(
                                  child: Text(
                                    l10n?.searchExamOrId ??
                                        'Search tools, forms or exams',
                                    style: AppText.body
                                        .copyWith(color: c.mutedInk),
                                  ),
                                ),
                              ],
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
      ),
    );
  }
}

class HomeSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const HomeSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxl, bottom: Space.md),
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
