# 003 — Polish `_ResultHero` scale-and-fade entrance and animate Slate card expand/collapse

- **Status**: DONE
- **Commit**: `bb734ff`
- **Severity**: MEDIUM
- **Category**: Physicality & origin / Missed opportunities
- **Estimated scope**: 2 files, small edits

## Problem

1. `_ResultHero` in `lib/features/verification_report/verification_report_screen.dart:623-641` scales the compliance badge from `0.72` (below `0.90` physicality floor in `AUDIT.md`) without an opacity ramp:
```dart
// lib/features/verification_report/verification_report_screen.dart:623-630 — current
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 420),
            curve: Curves.easeOutQuart,
            builder: (context, t, child) =>
                Transform.scale(scale: 0.72 + 0.28 * t, child: child),
```
2. In `lib/features/studio_editor/studio_editor_screen.dart:894-930`, toggling `"Add Candidate Name & Date of Photo Slate"` snaps the entire candidate name, date, and `_SlatePreview` container onto screen with zero transition:
```dart
// lib/features/studio_editor/studio_editor_screen.dart:894-897 — current
                  if (_addSlate)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          Space.lg, 0, Space.lg, Space.lg),
```

## Target

1. Update `_ResultHero` to animate from `scale: 0.90 + 0.10 * t` combined with `Opacity(opacity: t.clamp(0.0, 1.0))` using `AppMotion.modal` (`280ms`) and `AppMotion.easeOut` (or `Opacity` only with `AppMotion.fast` when `disableAnimationsOf(context)` is true).
2. Wrap the Studio Slate form child in `AnimatedSize(duration: reduceMotion ? Duration.zero : AppMotion.ui, curve: AppMotion.easeOut, alignment: Alignment.topCenter, child: _addSlate ? ... : const SizedBox.shrink())` so expanding/collapsing pushes controls smoothly without jarring jumps.

## Repo conventions to follow

- Tokens `AppMotion.ui`, `AppMotion.modal`, `AppMotion.fast`, `AppMotion.easeOut` in `lib/core/theme/tokens.dart`.

## Steps

1. Update `lib/features/verification_report/verification_report_screen.dart:623-641` to scale from `0.90` to `1.0` with opacity ramp under `AppMotion.modal` + `AppMotion.easeOut`.
2. Wrap `_addSlate` expanded fields in `lib/features/studio_editor/studio_editor_screen.dart:894-930` with `AnimatedSize` anchored at `Alignment.topCenter`.

## Boundaries

- Do NOT animate `AnimatedSize` inside high-frequency scroll items.
- Preserve `"Add Candidate Name & Date of Photo Slate"` widget text and hit target behavior (`screens_smoke_test.dart` TC-3.1).

## Verification

- **Mechanical**: `flutter analyze --fatal-infos` and `flutter test test/ui/screens_smoke_test.dart` pass.
- **Feel check**: Toggle `"Add Candidate Name & Date of Photo Slate"` rapidly in `StudioEditorScreen` (confirm `AnimatedSize` retargets smoothly without restarting from zero) and verify `VerificationReportScreen` badge settles crisply in `280ms` without overshoot.
- **Done when**: Both transitions use `AppMotion` tokens and handle rapid toggling smoothly.
