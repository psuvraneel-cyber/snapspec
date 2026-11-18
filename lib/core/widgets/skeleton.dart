import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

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
    this.radius = 12,
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final base = colors.highContrast ? const Color(0xFFD1D5DB) : colors.border;
    return Semantics(
      label: 'Loading',
      child: FadeTransition(
        opacity: Tween(begin: 0.45, end: 1.0)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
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
          padding: EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(child: SkeletonBox(height: 72, radius: 16)),
              SizedBox(width: 10),
              Expanded(child: SkeletonBox(height: 72, radius: 16)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 26),
        const SkeletonBox(width: 170, height: 20, radius: 6),
        const SizedBox(height: 12),
        tileRow(),
        tileRow(),
        tileRow(),
        const SizedBox(height: 20),
        const SkeletonBox(width: 120, height: 20, radius: 6),
        const SizedBox(height: 12),
        const SkeletonBox(height: 48, radius: 24),
      ],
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, __) => const SkeletonBox(height: 64, radius: 14),
    );
  }
}
