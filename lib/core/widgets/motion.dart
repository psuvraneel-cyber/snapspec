import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Studio-calibrated stagger wrapper: fades + lifts a child cleanly into view
/// without blocking interaction or violating reduced-motion preferences.
class StaggerReveal extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration step;
  final Duration duration;
  final double offsetY;

  const StaggerReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.step = const Duration(milliseconds: 35),
    this.duration = const Duration(milliseconds: 260),
    this.offsetY = 10,
  });

  @override
  State<StaggerReveal> createState() => _StaggerRevealState();
}

class _StaggerRevealState extends State<StaggerReveal>
    with SingleTickerProviderStateMixin {
  late final int _delayMs =
      (widget.step.inMilliseconds * widget.index.clamp(0, 8));
  late final int _totalMs = _delayMs + widget.duration.inMilliseconds;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMs == 0 ? 1 : _totalMs),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final start = _totalMs == 0 ? 0.0 : _delayMs / _totalMs;
    final curved = CurvedAnimation(
      parent: _c,
      curve: Interval(start, 1.0, curve: AppMotion.easeOut),
    );
    return FadeTransition(
      opacity: curved,
      child: AnimatedBuilder(
        animation: curved,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, widget.offsetY * (1 - curved.value)),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Self-drawing verification checkmark (or warning mark) with a subtle
/// single-shot expanding confirmation ring. Respects reduced motion.
class AnimatedCheckBadge extends StatefulWidget {
  final bool ok;
  final Color color;
  final Color iconColor;
  final double size;

  const AnimatedCheckBadge({
    super.key,
    required this.ok,
    required this.color,
    required this.iconColor,
    this.size = 48,
  });

  @override
  State<AnimatedCheckBadge> createState() => _AnimatedCheckBadgeState();
}

class _AnimatedCheckBadgeState extends State<AnimatedCheckBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (_c.status == AnimationStatus.dismissed) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final popT = Curves.easeOutBack.transform(
            (_c.value / 0.55).clamp(0.0, 1.0),
          );
          final strokeT = AppMotion.easeOut.transform(
            ((_c.value - 0.25) / 0.55).clamp(0.0, 1.0),
          );
          final ringT = AppMotion.easeOut.transform(
            ((_c.value - 0.1) / 0.8).clamp(0.0, 1.0),
          );
          return Stack(
            alignment: Alignment.center,
            children: [
              if (ringT > 0 && ringT < 1)
                Transform.scale(
                  scale: 1.0 + 0.42 * ringT,
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.color.withValues(
                          alpha: 0.45 * (1 - ringT),
                        ),
                        width: 2,
                      ),
                    ),
                  ),
                ),
              Transform.scale(
                scale: 0.55 + 0.45 * popT.clamp(0.0, 1.12),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: widget.color,
                    shape: BoxShape.circle,
                  ),
                  child: CustomPaint(
                    painter: _DrawnMarkPainter(
                      ok: widget.ok,
                      progress: strokeT,
                      color: widget.iconColor,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DrawnMarkPainter extends CustomPainter {
  final bool ok;
  final double progress;
  final Color color;

  const _DrawnMarkPainter({
    required this.ok,
    required this.progress,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.095
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (ok) {
      final path = Path()
        ..moveTo(size.width * 0.28, size.height * 0.52)
        ..lineTo(size.width * 0.43, size.height * 0.67)
        ..lineTo(size.width * 0.73, size.height * 0.35);
      final metrics = path.computeMetrics().toList();
      if (metrics.isEmpty) return;
      final m = metrics.first;
      canvas.drawPath(m.extractPath(0, m.length * progress), paint);
    } else {
      final top = Offset(size.width * 0.5, size.height * 0.26);
      final mid = Offset(size.width * 0.5, size.height * 0.56);
      final p1 = (progress / 0.7).clamp(0.0, 1.0);
      canvas.drawLine(top, Offset.lerp(top, mid, p1)!, paint);
      if (progress > 0.7) {
        final dotPaint = Paint()
          ..color =
              color.withValues(alpha: ((progress - 0.7) / 0.3).clamp(0, 1))
          ..style = PaintingStyle.fill;
        canvas.drawCircle(
          Offset(size.width * 0.5, size.height * 0.72),
          size.width * 0.06,
          dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DrawnMarkPainter old) =>
      old.progress != progress || old.ok != ok || old.color != color;
}

/// Counts smoothly from 0% up to [percent] in tabular numerals.
class AnimatedPercentText extends StatelessWidget {
  final int percent;
  final String suffix;
  final TextStyle style;

  const AnimatedPercentText({
    super.key,
    required this.percent,
    this.suffix = '% smaller',
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) return Text('$percent$suffix', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: percent.toDouble()),
      duration: const Duration(milliseconds: 560),
      curve: AppMotion.easeOut,
      builder: (_, v, __) => Text('${v.round()}$suffix', style: style),
    );
  }
}

/// Subtle periodic metallic light sweep across a primary CTA (like "Start
/// 7-day free trial"). Very restrained — one soft highlight every ~4 s.
class SubtleButtonSheen extends StatefulWidget {
  final Widget child;
  final BorderRadius borderRadius;

  const SubtleButtonSheen({
    super.key,
    required this.child,
    this.borderRadius = Radii.mdAll,
  });

  @override
  State<SubtleButtonSheen> createState() => _SubtleButtonSheenState();
}

class _SubtleButtonSheenState extends State<SubtleButtonSheen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  bool _played = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_played) {
      _played = true;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, __) {
                  if (_c.value <= 0.12 || _c.value >= 0.96) {
                    return const SizedBox.shrink();
                  }
                  final t = AppMotion.easeInOut
                      .transform((_c.value - 0.12) / (0.96 - 0.12));
                  return FractionallySizedBox(
                    widthFactor: 0.36,
                    alignment: Alignment(-1.8 + 3.6 * t, 0),
                    child: Transform(
                      transform: Matrix4.skewX(-0.35),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.24),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Precision viewfinder frame with an animated vertical scan line — echoes
/// SnapSpec's camera-cropper brand on both the Splash and Processing screens.
class ViewfinderScanFrame extends StatefulWidget {
  final Widget child;
  final double size;
  final Color accent;
  final Duration duration;
  final bool repeat;

  const ViewfinderScanFrame({
    super.key,
    required this.child,
    this.size = 64,
    required this.accent,
    this.duration = const Duration(milliseconds: 1400),
    this.repeat = true,
  });

  @override
  State<ViewfinderScanFrame> createState() => _ViewfinderScanFrameState();
}

class _ViewfinderScanFrameState extends State<ViewfinderScanFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
      _c.value = 0.5;
    } else if (!_c.isAnimating) {
      if (widget.repeat) {
        _c.repeat(reverse: true);
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: widget.size + 12,
      height: widget.size + 12,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final scanY = AppMotion.easeInOut.transform(_c.value);
          return CustomPaint(
            foregroundPainter: _ViewfinderOverlayPainter(
              accent: widget.accent,
              scanProgress: reduceMotion ? null : scanY,
            ),
            child: Center(child: child),
          );
        },
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: widget.child,
        ),
      ),
    );
  }
}

class _ViewfinderOverlayPainter extends CustomPainter {
  final Color accent;
  final double? scanProgress;

  const _ViewfinderOverlayPainter({
    required this.accent,
    required this.scanProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bracketPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    const arm = 12.0;
    const pad = 1.5;
    final l = pad;
    final t = pad;
    final r = size.width - pad;
    final b = size.height - pad;
    canvas.drawPath(
      Path()
        ..moveTo(l, t + arm)
        ..lineTo(l, t)
        ..lineTo(l + arm, t)
        ..moveTo(r - arm, t)
        ..lineTo(r, t)
        ..lineTo(r, t + arm)
        ..moveTo(l, b - arm)
        ..lineTo(l, b)
        ..lineTo(l + arm, b)
        ..moveTo(r - arm, b)
        ..lineTo(r, b)
        ..lineTo(r, b - arm),
      bracketPaint,
    );

    final sp = scanProgress;
    if (sp != null) {
      final y = t + 6 + (b - t - 12) * sp;
      final linePaint = Paint()
        ..shader = LinearGradient(
          colors: [
            accent.withValues(alpha: 0),
            accent.withValues(alpha: 0.9),
            accent.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(l + 4, y - 1, r - l - 8, 2))
        ..strokeWidth = 2;
      canvas.drawLine(Offset(l + 6, y), Offset(r - 6, y), linePaint);

      final glowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0),
            accent.withValues(alpha: 0.18),
          ],
        ).createShader(
            Rect.fromLTWH(l + 6, math.max(t + 6, y - 16), r - l - 12, 16));
      canvas.drawRect(
        Rect.fromLTRB(l + 6, math.max(t + 6, y - 16), r - 6, y),
        glowPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ViewfinderOverlayPainter old) =>
      old.scanProgress != scanProgress || old.accent != accent;
}

/// Diagonal shimmer sweep for skeleton placeholders (static in high contrast
/// or reduced motion).
class ShimmerContainer extends StatefulWidget {
  final double? width;
  final double height;
  final double radius;

  const ShimmerContainer({
    super.key,
    this.width,
    required this.height,
    this.radius = Radii.sm,
  });

  @override
  State<ShimmerContainer> createState() => _ShimmerContainerState();
}

class _ShimmerContainerState extends State<ShimmerContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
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
    if (MediaQuery.disableAnimationsOf(context) || colors.highContrast) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      );
    }
    final highlight = colors.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.65);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final s = -1.2 + 2.4 * _c.value;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(s - 0.6, -0.3),
              end: Alignment(s + 0.6, 0.3),
              colors: [base, highlight, base],
            ),
          ),
        );
      },
    );
  }
}
