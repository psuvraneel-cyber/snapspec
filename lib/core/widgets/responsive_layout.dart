import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Material 3 window size classes driven by viewport width, never device model.
enum WindowWidthClass { compact, medium, expanded }

WindowWidthClass windowWidthClassOf(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w >= AppBreakpoints.expandedMin) return WindowWidthClass.expanded;
  if (w >= AppBreakpoints.mediumMin) return WindowWidthClass.medium;
  return WindowWidthClass.compact;
}

bool isCompactHeight(BuildContext context) =>
    MediaQuery.sizeOf(context).height < AppBreakpoints.compactHeightMax;

/// Centers child content within [maxWidth] on tablets/desktops/wide landscape
/// screens while remaining edge-to-edge on compact phones.
class AdaptiveCenter extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const AdaptiveCenter({
    super.key,
    this.maxWidth = AppBreakpoints.maxContentWidth,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Pinned bottom action bar that adapts padding for compact landscape height
/// and constrains button width on wide screens.
class AdaptiveBottomBar extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const AdaptiveBottomBar({
    super.key,
    required this.child,
    this.maxWidth = AppBreakpoints.maxBarWidth,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final short = isCompactHeight(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border, width: c.borderWidth)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Space.xl,
                short ? Space.sm : Space.md,
                Space.xl,
                short ? Space.sm : Space.md,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Responsive two-column split on expanded widths (>= 840 dp) with a clean
/// single-column scroll fallback on compact and medium screens.
class AdaptiveTwoPane extends StatelessWidget {
  final List<Widget> left;
  final List<Widget> right;
  final List<Widget>? footer;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  const AdaptiveTwoPane({
    super.key,
    required this.left,
    required this.right,
    this.footer,
    this.padding =
        const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xxl),
    this.maxWidth = AppBreakpoints.maxWideLayoutWidth,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < AppBreakpoints.expandedMin) {
      return SingleChildScrollView(
        padding: padding,
        child: Center(
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: AppBreakpoints.maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...left,
                ...right,
                if (footer != null) ...footer!,
              ],
            ),
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: padding,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 11,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                  const SizedBox(width: Space.xl),
                  Expanded(
                    flex: 9,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right,
                    ),
                  ),
                ],
              ),
              if (footer != null && footer!.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                ...footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Returns adaptive grid column count for card grids based on available width
/// and current text scale so cards neither crush on 320 dp / 200% scale nor
/// stretch awkwardly on tablets.
int adaptiveGridColumns(
  double availableWidth, {
  required double textScale,
  int minCompact = 2,
}) {
  if (availableWidth >= 960) return 4;
  if (availableWidth >= 700) return 3;
  if (minCompact == 1 &&
      (availableWidth < 330 || textScale >= 1.8 && availableWidth < 370)) {
    return 1;
  }
  return minCompact;
}
