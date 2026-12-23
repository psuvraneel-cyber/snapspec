import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'motion.dart';

/// Shimmering placeholder shape shown while content loads, so the layout
/// appears immediately and never jumps. Static in high contrast / reduced motion.
class SkeletonBox extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ShimmerContainer(width: width, height: height, radius: radius),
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
