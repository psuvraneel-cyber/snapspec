# 001 — Replace `Curves.easeIn`, unify `AppMotion` tokens, and calibrate press/entrance timing

- **Status**: DONE
- **Commit**: `bb734ff`
- **Severity**: HIGH
- **Category**: Easing & duration / Cohesion & tokens
- **Estimated scope**: 7 files, small-to-medium edits

## Problem

1. `lib/features/gate/internet_gate.dart:129-131` uses `switchOutCurve: Curves.easeIn` over `420ms` (> 300ms UI budget), which starts slowly right as the boot screen clears into Home:
```dart
// lib/features/gate/internet_gate.dart:126-132 — current
child: AnimatedSwitcher(
  duration: reduceMotion
      ? Duration.zero
      : const Duration(milliseconds: 420),
  switchInCurve: Curves.easeOut,
  switchOutCurve: Curves.easeIn,
```
2. `lib/core/widgets/pressable.dart:37-41` uses symmetric `110ms` bare `Curves.easeOut` instead of calibrated tokens (`Cubic(0.23, 1, 0.32, 1)`):
```dart
// lib/core/widgets/pressable.dart:37-41 — current
child: AnimatedScale(
  scale: _down ? widget.pressedScale : 1,
  duration: const Duration(milliseconds: 110),
  curve: Curves.easeOut,
```
3. `lib/features/home/widgets/continue_section.dart:150-154`, `lib/features/studio_editor/studio_editor_screen.dart:789-791`, and `lib/features/pro/processing_screen.dart:291-293` inline ad-hoc durations (`900ms`, `220ms`, `250ms`) and curves (`Curves.easeOutCubic`, `Curves.linear`) without shared tokens.

## Target

Define `AppMotion` in `lib/core/theme/tokens.dart`:
```dart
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
```
Use `AppMotion.ui` (`220ms`) and `AppMotion.easeOut` on `InternetGate`'s `AnimatedSwitcher` (`switchInCurve: AppMotion.easeOut`, `switchOutCurve: AppMotion.easeOut`), asymmetric `pressDown`/`pressUp` in `Pressable`, and `AppMotion.fast` / `AppMotion.easeOut` on status crossfades in Studio and Processing.

## Repo conventions to follow

- Visual tokens (`Space`, `Radii`, `Elevations`, `AppText`, `AppBreakpoints`) live in `lib/core/theme/tokens.dart` as `abstract final class` containers.

## Steps

1. Add `abstract final class AppMotion` to `lib/core/theme/tokens.dart`.
2. Update `lib/features/gate/internet_gate.dart` lines 126–135 to use `AppMotion.ui` (`220ms`) and `AppMotion.easeOut` for both `switchInCurve` and `switchOutCurve`.
3. Update `lib/core/widgets/pressable.dart` to use `_down ? AppMotion.pressDown : AppMotion.pressUp` and `AppMotion.easeOut`.
4. Update `lib/features/home/widgets/continue_section.dart:152-153` to `AppMotion.ring` and `AppMotion.easeOut`.
5. Update `lib/features/studio_editor/studio_editor_screen.dart:789-791` and `lib/features/pro/processing_screen.dart:291-293` to use `AppMotion.fast` and `AppMotion.easeOut` (or `Duration.zero` under `MediaQuery.disableAnimationsOf(context)`).

## Boundaries

- Do NOT modify `BootScreen` visual layout (`navy`, logo dimensions, progress track colors) required by `rebrand_test.dart`.
- Do NOT change any `Space` / `Radii` / `AppText` values.
- Do NOT add external animation packages.

## Verification

- **Mechanical**: `dart format lib test` and `flutter analyze --fatal-infos` pass with 0 issues; `flutter test test/ui/rebrand_test.dart test/ui/polish_adapt_test.dart` pass.
- **Feel check**: Launch app and toggle navigation/tabs; tap cards in Home/Tools/Portal and verify press-in is crisp (`120ms`) with a smooth `180ms` release and boot splash fades cleanly out without stalling.
- **Done when**: Zero `Curves.easeIn` occurrences remain in `lib/` UI transitions and `AppMotion` is the single source of motion tokens.
