# Phase 2 – Planning & Implementation Prompt (Antigravity · Gemini 3.8 Flash, High)

Copy everything below the line into Antigravity as one task.

---

## ROLE
You are a senior Flutter engineer finishing "Phase 2 polish" of **SnapSpec: Photo & PDF Tools**, a production Android app in `C:\Document Shrink\document_shrinking_starter`. Work carefully, in small verified steps. Plan first, then implement, then verify. Never claim something works unless you ran the check.

## STEP 0 – READ BEFORE ANY CHANGE (mandatory)
1. Read `HANDOFF.md` fully (architecture map, done items, gotchas).
2. Read these files completely: `lib/main.dart`, `lib/core/theme/app_palette.dart`, `lib/features/home/home_screen.dart`, `lib/features/home/home_shell.dart`, `lib/features/vault_history/vault_history_screen.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/home_search/home_search_screen.dart`, `lib/features/portal/portal_screen.dart`, `lib/features/studio_editor/studio_editor_screen.dart`, `lib/features/verification_report/verification_report_screen.dart`, `lib/features/quick_tools/quick_tool_screen.dart`, `lib/features/gate/internet_gate.dart`, `lib/core/widgets/skeleton.dart`, `test/ui/screens_smoke_test.dart`.
3. Run the baseline and record results (they must all pass before you start):
   ```
   flutter pub get
   flutter analyze --fatal-infos
   dart format --output=none --set-exit-if-changed lib test tool
   flutter test
   ```
   Expected: analyzer clean, formatter clean, **62 tests passing**. If not, STOP and report.
4. The app is not in git. `website/` is already a SEPARATE git repo (GitHub Pages) – first append `website/` to the root `.gitignore` so it is not embedded. Then, before editing anything, run: `git init`, `git add -A`, `git commit -m "Baseline before Phase 2"` (confirm `android/key.properties`, `*.jks` are ignored by `android/.gitignore` – they must NOT be committed; check with `git status --ignored`). Commit after every step below with a clear message.

## HARD CONSTRAINTS (do not violate)
- **Colours:** every colour in widgets must come from `AppColors.of(context)` (ThemeExtension in `app_palette.dart`). No new hard-coded hex in feature files. High contrast must keep working.
- **Ads policy (AdMob):** do not add ads to the Studio screen or next to Save/Share buttons; rewarded ads stay opt-in via `RewardGate`; keep interstitial cap (`AdMobController`). Do not touch `config/admob.prod.json`, `android/key.properties`, `android/upload-keystore.jks`, `android/app/build.gradle.kts` signing/AdMob logic, `scripts/build_release.ps1`.
- **Do not change:** package name `com.suvraneel.snapspec`, Dart package name `document_shrinking`, engine files in `lib/core/utils/`, `compliance_checker.dart`, vault storage format, MethodChannel `snapspec/share`, legal URLs in `lib/core/legal.dart`.
- **English only.** Do not re-add Hindi/Bengali.
- **No runtime network fonts.** Do NOT use the `google_fonts` package. Fonts must be bundled as asset files.
- Keep all existing tests passing. Do not delete or weaken existing assertions; if a test must change because UI text changed, update it to the new correct text and explain why in the commit message.
- Touch targets ≥ 48×48 dp; text contrast ≥ WCAG AA (the existing guideline test `TC-3.2` must keep passing); layout must not overflow at 200 % text scale (`TC-3.2` text-scaling test).
- Test harness rules: override `adServiceProvider` with `NoAdService()` and `connectivityCheckProvider` with `() async => true` in every widget test; never leave an indeterminate/repeating animation on screen when calling `pumpAndSettle`.

## PLANNING DELIVERABLE (write before coding)
Create `docs/phase2_plan.md` containing: (a) a checklist of every file you will create/modify per task below, (b) new design tokens with values, (c) the test cases you will add, (d) risks. Keep it under 150 lines. Then implement tasks in this exact order.

---

## TASK 1 – Bundled typeface: Plus Jakarta Sans
Goal: premium, consistent typography across the whole app.
1. Download the **Plus Jakarta Sans** static TTFs (SIL Open Font License) from the official Google Fonts GitHub repository (`github.com/google/fonts`, path `ofl/plusjakartasans/`) or the font's official repo. Needed weights: 400 Regular, 500 Medium, 600 SemiBold, 700 Bold, 800 ExtraBold. If only the variable font is available, use it via a single `fonts:` entry (Flutter supports variable TTF; still declare weights). Save to `assets/fonts/PlusJakartaSans/` and also save `OFL.txt` there.
2. Register in `pubspec.yaml` under `flutter: fonts:` as family `PlusJakartaSans` with the weight mapping.
3. In `buildAppTheme` (`lib/main.dart`) set `fontFamily: 'PlusJakartaSans'` and define a full `TextTheme` (see TASK 3 type scale). Keep `AppType.numbers` (tabular figures) working with the new family – add `fontFeatures: [FontFeature.tabularFigures()]` and verify digits align.
4. `BootScreen` and the name-strip renderer: the boot screen should use the new family; **do not** change `slate_renderer.dart` (it must keep the system font so Devanagari/Bengali names render).
5. Add `assets/fonts/PlusJakartaSans/OFL.txt` notice to Settings → About & legal as a "Open-source licences" tile that calls Flutter's `showLicensePage` (register the OFL text with `LicenseRegistry.addLicense` in `main()`).
Acceptance: every `Text` uses the family by default (verify in a widget test: `DefaultTextStyle`/`Theme.of(context).textTheme.bodyMedium!.fontFamily == 'PlusJakartaSans'`); licence page lists Plus Jakarta Sans; APK size increase < 1 MB.

## TASK 2 – Design tokens: spacing, radius, type scale, elevation
Goal: one consistent visual system.
1. Create `lib/core/theme/tokens.dart` with:
   - `Space`: `xs=4, sm=8, md=12, lg=16, xl=20, xxl=24, xxxl=32`.
   - `Radii`: `sm=10, md=14, lg=16, xl=18, pill=28` (+ `BorderRadius` getters).
   - `AppText` type scale (all PlusJakartaSans): `display 28/800/-0.6`, `title 20/700/-0.2`, `section 18/700/-0.2`, `body 15/400`, `bodyStrong 15/600`, `caption 12/500`, `numbers 16/800 tabular`.
2. Replace ad-hoc paddings/radii/font sizes in all feature screens with these tokens (mechanical, no layout changes beyond aligning to the nearest token). Do not change colours.
3. Map the type scale into `ThemeData.textTheme` (`headlineSmall=display`, `titleLarge=title`, `titleMedium=section`, `bodyLarge=body`, `bodyMedium=body`, `labelLarge=bodyStrong`, `bodySmall=caption`).
Acceptance: `grep -rn "fontSize:" lib/features` returns only token usages or justified exceptions listed in the plan; analyzer clean.

## TASK 3 – Consistent page headers
Goal: Search, Portal, Vault, Settings, Studio, Result, Quick tools share one header style.
1. Create `lib/core/widgets/page_header.dart` – `SnapAppBar` (a `PreferredSizeWidget` wrapping `AppBar`): canvas background, no elevation, title `AppText.title`, optional `subtitle` line (`caption`, mutedInk), back button 48×48, `systemOverlayStyle` dark icons (light icons when `AppColors.highContrast` is false and the screen requests a dark header — default dark icons).
2. Use it on: `HomeSearchScreen`, `PortalScreen`, `VaultHistoryScreen` (title "Your Vault", subtitle "N files on this phone"), `SettingsScreen`, `StudioEditorScreen` (title = short slot name, subtitle = portal short name), `VerificationReportScreen` ("Result"), `QuickToolScreen`.
3. Large-title behaviour is NOT required; keep it simple and consistent.
Acceptance: all those screens render `SnapAppBar`; existing tests that look for titles still pass (update expected text only where the title text intentionally changed, e.g. Vault).

## TASK 4 – Empty states with a next step
Create `lib/core/widgets/empty_state.dart` – `EmptyState({icon, title, message, actionLabel, onAction})`: centred, icon in a `primaryWash` circle (64 dp icon area), title `section`, message `body` mutedInk, optional `FilledButton` (min 48 dp). Use it for:
1. **Vault empty:** icon `folder_special_outlined`, title "Nothing saved yet", message "Files you save or share are kept here so you can share them again.", action "Fit your first document" → switches HomeShell to the Home tab (add an `onGoHome` callback through `HomeShell`; `VaultHistoryScreen` gets an optional `VoidCallback? onGoHome`; when null, hide the button).
2. **Search no results:** title "No match for “query”", message "Try the exam name (e.g. SSC CGL) or the document (photo, signature).", action "Clear search" (clears the field and resets the category to All). The existing test expects the text `No portal specifications found for "SSC CGL"` – update that test to the new text.
3. **Portal with no slots** (defensive): title "No documents listed", no action.
Acceptance: new widget tests for Vault empty CTA (tapping switches tab to Home) and Search clear action.

## TASK 5 – Full dark mode
Goal: proper dark theme that follows the system setting, alongside the existing light and high-contrast themes.
1. In `app_palette.dart` add `static const AppColors dark = AppColors(highContrast: false, ...)` with values:
   canvas `#0B1220`, surface `#121B2E`, ink `#E6ECFF`, mutedInk `#A5B4CF`, border `#24324F`, primary `#8FB0FF`, primaryWash `#1C2A4D`, verified `#5EE0A8`, verifiedWash `#0F2E25`, warning `#F6B26B`, warningWash `#33240F`, danger `#FF8A8A`, headerGradient `#1B2F7A → #2A2475`, onHeader white, borderWidth 1, tints with light inks on dark washes (blue `#9DB8FF/#1C2A4D`, indigo `#B7B3FF/#252257`, teal `#6EE3D3/#0E2E2B`, rose `#FF9DB3/#3A1622`, amber `#FFC27A/#33240F`, emerald `#73E2B0/#0F2E25`, slate `#C7D0E0/#1E2738`). Verify every text/background pair ≥ 4.5:1 (write a small unit test that computes WCAG contrast for ink/mutedInk on canvas/surface and each tint ink on its wash).
2. `buildAppTheme({required bool highContrast, required Brightness brightness})`: high contrast always uses `highContrastLight`; otherwise light → `standard`, dark → `dark`. Use `ColorScheme.fromSeed(..., brightness: Brightness.dark)` for dark and set `scaffoldBackgroundColor`, `appBarTheme` (light status-bar icons in dark), `navigationBarTheme` from tokens.
3. `MaterialApp`: pass `theme:` (light), `darkTheme:` (dark), `themeMode:` from a new persisted setting.
4. Settings → Display: replace the single switch area with "Appearance" choice: **System default / Light / Dark** (`RadioGroup` like the old language picker) + the existing High contrast switch (high contrast overrides). Persist as `theme_mode` in `SettingsStore` (`'system'|'light'|'dark'`), restored in `_DocumentShrinkingAppState._restoreSettings`, saved via `ref.listen` (follow the high-contrast pattern exactly). Add `themeModeProvider` in `core/providers.dart`.
5. Audit every screen in dark mode: no white surfaces left, Home header gradient uses `c.headerGradient`, `SkeletonBox` uses `c.border`, ad banner container uses `c.surface`, BootScreen/splash stay navy (unchanged), images/preview backgrounds readable, `_ResultHero`, chips, bottom sheets (`showModalBottomSheet` backgroundColor `c.surface`), dialogs, snackbars.
6. Android: add `values-night/colors.xml` only if needed; splash stays navy in both modes (already).
Acceptance: widget test pumps HomeShell, PortalScreen, Settings, Result with `ThemeMode.dark` → `AppColors.of(context).canvas == AppColors.dark.canvas` and the `textContrastGuideline` passes on Home in dark mode; persistence test like the existing high-contrast restart test.

## TASK 6 – Final verification & docs
1. Run: `flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib test tool`, `flutter test` (all green; report the count, expected ≥ 72).
2. Build check only (do NOT build the release bundle, do NOT run `scripts/build_release.ps1`): `flutter build apk --debug --target-platform android-x64`.
3. Optional visual check (only if RAM allows): build APK first, then start emulator `emulator -avd Antigravity_Test -gpu swiftshader_indirect -memory 2048`, install, and capture Home/Portal/Studio/Result/Vault/Settings in light, dark and high contrast. Save screenshots to `docs/phase2_screens/` (never to `/sdcard`, which pollutes the Gallery; use `/data/local/tmp`). Stop the emulator afterwards.
4. Update `HANDOFF.md`: add Phase 2 to "Done", new files, new settings keys, test count, any leftovers.
5. Final commit: "Phase 2 polish: typeface, tokens, headers, empty states, dark mode".

## REPORT FORMAT (end of task)
- Table: task → files changed → status (done / partial / skipped + reason).
- Exact command outputs for analyze / format / test (last lines) and the debug build line.
- Anything you could not verify, stated plainly.
- Do not paste secrets; never print the contents of `android/key.properties`.
