import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Pulsing placeholder shape shown while content loads, so the layout
/// appears immediately and never jumps.
class SkeletonBox extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = Radii.sm,
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final base = colors.highContrast ? colors.trackMuted : colors.border;
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(widget.radius),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return ExcludeSemantics(child: box);
    }
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: Tween(begin: 0.45, end: 1.0)
            .animate(CurvedAnimation(parent: _c, curve: AppMotion.easeInOut)),
        child: box,
      ),
    );
  }
}

/// Home screen placeholder: continue card, section title and portal tiles.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tileRow() => const Padding(
          padding: EdgeInsets.only(bottom: Space.sm),
          child: Row(
            children: [
              Expanded(child: SkeletonBox(height: 72, radius: Radii.lg)),
              SizedBox(width: Space.sm),
              Expanded(child: SkeletonBox(height: 72, radius: Radii.lg)),
            ],
          ),
        );
    return Semantics(
      label: 'Loading home content',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: Space.xxl),
          const SkeletonBox(width: 170, height: 20, radius: Radii.sm),
          const SizedBox(height: Space.md),
          tileRow(),
          tileRow(),
          tileRow(),
          const SizedBox(height: Space.xl),
          const SkeletonBox(width: 120, height: 20, radius: Radii.sm),
          const SizedBox(height: Space.md),
          const SkeletonBox(height: 48, radius: Radii.pill),
        ],
      ),
    );
  }
}

/// Search results placeholder.
class ListSkeleton extends StatelessWidget {
  final int rows;

  const ListSkeleton({super.key, this.rows = 6});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding:
          const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxl),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows,
      separatorBuilder: (_, __) => const SizedBox(height: Space.sm),
      itemBuilder: (_, __) => const SkeletonBox(height: 64, radius: Radii.md),
    );
  }
}
