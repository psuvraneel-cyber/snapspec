# 002 — Gate `Pressable` and repeating `AnimationController` tickers behind `disableAnimationsOf`

- **Status**: DONE
- **Commit**: `bb734ff`
- **Severity**: HIGH
- **Category**: Accessibility / Performance
- **Estimated scope**: 4 files, small edits

## Problem

1. `lib/core/widgets/pressable.dart:37-42` runs `AnimatedScale` even when `MediaQuery.disableAnimationsOf(context)` is true:
```dart
// lib/core/widgets/pressable.dart:37-42 — current
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
```
2. `lib/core/widgets/skeleton.dart:26-29` and `lib/features/pro/processing_screen.dart:355-357` start `.repeat(reverse: true)` unconditionally in field initializers, scheduling ticker frames on reduced-motion devices even when returning a non-animated child:
```dart
// lib/core/widgets/skeleton.dart:26-29 — current
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
```
3. `lib/features/gate/internet_gate.dart:171-180` drops opacity fading completely (`Duration.zero`) when reduced motion is enabled instead of preserving subtle opacity feedback while removing `Transform.translate`.

## Target

- In `Pressable`, check `MediaQuery.disableAnimationsOf(context)`: when true, swap position/scale shift for a subtle `AnimatedOpacity(opacity: _down ? 0.88 : 1.0, duration: AppMotion.fast, curve: AppMotion.easeOut, child: widget.child)` so press feedback remains accessible without motion.
- In `SkeletonBox` and `_Pulse`, drive `_c.repeat(reverse: true)` / `_c.stop()` inside `didChangeDependencies()` based on `MediaQuery.disableAnimationsOf(context)` so zero background ticker frames run under reduced motion.
- In `BootScreen`, drop `Transform.translate` (`0` offset) under `disableAnimationsOf(context)` while keeping a quick `150ms` opacity fade.

## Repo conventions to follow

- `lib/features/home/widgets/continue_section.dart:137` already reads `final reduceMotion = MediaQuery.disableAnimationsOf(context);`.

## Steps

1. Update `lib/core/widgets/pressable.dart` to branch on `MediaQuery.disableAnimationsOf(context)`.
2. Update `lib/core/widgets/skeleton.dart` (`_SkeletonBoxState`) and `lib/features/pro/processing_screen.dart` (`_PulseState`) to manage `.repeat(reverse: true)` / `.stop()` in `didChangeDependencies()`.
3. Update `lib/features/gate/internet_gate.dart:169-181` to drop translation under `disableAnimationsOf(context)` while retaining opacity transition.

## Boundaries

- Do NOT dispose or skip initializing `_c` in `dispose()`.
- Do NOT break `BootScreen` smoke test (`test/ui/polish_adapt_test.dart`: `BootScreen honors disableAnimations`).

## Verification

- **Mechanical**: `flutter analyze --fatal-infos` passes; `flutter test test/ui/polish_adapt_test.dart` passes with 0 pending timers or active ticker leaks.
- **Feel check**: Enable `Remove animations` in Android Developer/Accessibility settings (or `disableAnimations: true` in widget test) and tap `PortalTile` cards and inspect `HomeSkeleton`: cards dim gently (`0.88` opacity) without zooming, and skeleton boxes remain static.
- **Done when**: Zero repeating animation controllers tick when `disableAnimationsOf` is true.
