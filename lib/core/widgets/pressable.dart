import 'package:flutter/material.dart';

/// Gives a card a subtle "press in" scale while a finger is down. Taps are
/// still handled by the child (e.g. an InkWell), so ripples keep working.
class Pressable extends StatefulWidget {
  final Widget child;
  final double pressedScale;

  const Pressable({super.key, required this.child, this.pressedScale = 0.97});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  Offset _downPos = Offset.zero;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        _downPos = e.position;
        _set(true);
      },
      onPointerMove: (e) {
        if (_down && (e.position - _downPos).distanceSquared > 100) {
          _set(false);
        }
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
