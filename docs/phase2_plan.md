# Phase 2 Polish – Implementation Plan

## 1. File Checklist by Task

### Task 1 – Bundled Typeface (`PlusJakartaSans`)
- **Create** `assets/fonts/PlusJakartaSans/` (static TTFs 400/500/600/700/800 or variable TTF + `OFL.txt`)
- **Modify** `pubspec.yaml` – register `PlusJakartaSans` font family & include `OFL.txt` asset
- **Modify** `lib/main.dart` – set `fontFamily: 'PlusJakartaSans'`, register OFL via `LicenseRegistry.addLicense`
- **Modify** `lib/core/theme/app_palette.dart` – update `AppType.numbers` to reference `PlusJakartaSans` with `tabularFigures`
- **Modify** `lib/features/settings/settings_screen.dart` – add "Open-source licences" tile in About & legal (`showLicensePage`)
- **Modify** `lib/features/gate/internet_gate.dart` – ensure `BootScreen` inherits/uses `PlusJakartaSans` (do not touch `slate_renderer.dart`)

### Task 2 – Design Tokens
- **Create** `lib/core/theme/tokens.dart` – `Space`, `Radii`, `AppText`, `Elevations`
- **Modify** `lib/main.dart` – map `AppText` into `ThemeData.textTheme`
- **Modify** feature screens (`home_screen.dart`, `home_search_screen.dart`, `portal_screen.dart`, `studio_editor_screen.dart`, `verification_report_screen.dart`, `vault_history_screen.dart`, `settings_screen.dart`, `quick_tool_screen.dart`, `internet_gate.dart`) and `core/widgets/skeleton.dart`, `core/ads/reward_gate.dart`, `core/ads/ad_banner.dart` to use tokens

### Task 3 – Consistent Page Headers
- **Create** `lib/core/widgets/page_header.dart` – `SnapAppBar` (`PreferredSizeWidget`)
- **Modify** `home_search_screen.dart`, `portal_screen.dart`, `vault_history_screen.dart`, `settings_screen.dart`, `studio_editor_screen.dart`, `verification_report_screen.dart`, `quick_tool_screen.dart` to use `SnapAppBar`

### Task 4 – Empty States
- **Create** `lib/core/widgets/empty_state.dart` – `EmptyState` widget
- **Modify** `lib/features/home/home_shell.dart` – pass `onGoHome` to `VaultHistoryScreen`
- **Modify** `lib/features/vault_history/vault_history_screen.dart` – Vault empty state + optional `onGoHome` CTA
- **Modify** `lib/features/home_search/home_search_screen.dart` – Search empty state + `TextEditingController` + "Clear search" CTA
- **Modify** `lib/features/portal/portal_screen.dart` – defensive empty state when a portal has no slots
- **Modify** `test/ui/screens_smoke_test.dart` – update search empty-state expectation to `No match for “SSC CGL”`

### Task 5 – Full Dark Mode
- **Modify** `lib/core/theme/app_palette.dart` – add `AppColors.dark`, `onPrimary`, `onStatus`, dark tints
- **Modify** `lib/core/providers.dart` – add `themeModeProvider` (`StateProvider<ThemeMode>`)
- **Modify** `lib/main.dart` – update `buildAppTheme` for light/dark/highContrast, wire `theme`/`darkTheme`/`themeMode`, persist `theme_mode` in `SettingsStore`
- **Modify** `lib/features/settings/settings_screen.dart` – add Appearance `RadioGroup<ThemeMode>` (System default / Light / Dark) above High contrast switch
- **Audit & Modify** all feature screens + `skeleton.dart`, `ad_banner.dart`, `reward_gate.dart`, `page_header.dart` to eliminate leftover white surfaces/icons in dark mode

### Task 6 – Verification & Docs
- **Create** `test/ui/phase2_test.dart` – unit & widget tests for Tasks 1–5
- **Modify** `HANDOFF.md` – record Phase 2 deliverables, new files, settings keys, test count

---

## 2. Design Tokens (`lib/core/theme/tokens.dart`)

- **`Space`:** `xs = 4`, `sm = 8`, `md = 12`, `lg = 16`, `xl = 20`, `xxl = 24`, `xxxl = 32`
- **`Radii`:** `sm = 10`, `md = 14`, `lg = 16`, `xl = 18`, `pill = 28` + `BorderRadius` getters (`smAll`, `mdAll`, `lgAll`, `xlAll`, `pillAll`)
- **`Elevations`:** `none = 0`, `card = 3`, `floating = 6`
- **`AppText`** (`fontFamily: 'PlusJakartaSans'`):
  - `display`: 28 / w800 / letterSpacing `-0.6` / height `1.15`
  - `title`: 20 / w700 / letterSpacing `-0.2`
  - `section`: 18 / w700 / letterSpacing `-0.2`
  - `body`: 15 / w400
  - `bodyStrong`: 15 / w600
  - `caption`: 12 / w500
  - `numbers`: 16 / w800 / `[FontFeature.tabularFigures()]`
- **`ThemeData.textTheme` mapping:** `headlineSmall=display`, `titleLarge=title`, `titleMedium=section`, `bodyLarge=body`, `bodyMedium=body`, `labelLarge=bodyStrong`, `bodySmall=caption`
- **Dark palette (`AppColors.dark`):** `canvas #0B1220`, `surface #121B2E`, `ink #E6ECFF`, `mutedInk #A5B4CF`, `border #24324F`, `primary #8FB0FF`, `onPrimary #0B1220`, `primaryWash #1C2A4D`, `verified #5EE0A8`, `verifiedWash #0F2E25`, `warning #F6B26B`, `warningWash #33240F`, `danger #FF8A8A`, `headerGradient #1B2F7A → #2A2475`, `onHeader white`, `borderWidth 1`, dark tints per spec.

---

## 3. New Test Cases (`test/ui/phase2_test.dart`)

1. **Font family default:** `Theme.of(context).textTheme.bodyMedium!.fontFamily == 'PlusJakartaSans'`; `AppType.numbers` preserves tabular figures.
2. **Licences:** tapping "Open-source licences" in Settings opens `LicensePage` and `LicenseRegistry.licenses` includes `Plus Jakarta Sans`.
3. **Consistent headers:** `SnapAppBar` rendered across Search, Portal, Vault (with live file count subtitle), Settings, Studio (slot title + portal short name subtitle), Result, QuickTool.
4. **Vault empty CTA:** shows "Nothing saved yet" and "Fit your first document"; tapping switches `HomeShell` tab back to Home.
5. **Search empty clear:** searching a non-matching term shows `No match for “…”` + "Clear search"; tapping clears input, resets category to `All`, and restores results.
6. **Portal empty (defensive):** unknown portal with 0 slots renders "No documents listed" with no CTA button.
7. **WCAG contrast math (unit):** verifies contrast ≥ 4.5:1 for `ink`/`mutedInk` on `canvas`/`surface`, `onPrimary` on `primary`, and every `TintKey` `ink` on `wash` in `standard`, `dark`, and `highContrastLight`.
8. **Dark mode screens & guideline:** pumps `HomeShell`, `PortalScreen`, `SettingsScreen`, `VerificationReportScreen` in `ThemeMode.dark` → `AppColors.of(context).canvas == AppColors.dark.canvas`; `textContrastGuideline` passes on Home in dark mode.
9. **ThemeMode persistence:** selecting Dark in Settings persists `"theme_mode":"dark"` to `settings.json` and restores after restart; High contrast overrides dark mode.

---

## 4. Risks & Mitigations

- **Light text on light primary in dark mode:** `AppColors.dark.primary` (`#8FB0FF`) fails WCAG contrast with white text. **Mitigation:** add `onPrimary` (`#0B1220` in dark, `Colors.white` in light/HC) and configure `filledButtonTheme` + ChoiceChip/Hero badge icons to use it.
- **Hard-coded white surfaces in light UI:** Home search pill (`Colors.white`), `ChoiceChip` selected text, `_ResultHero` icon, `SkeletonBox` in HC. **Mitigation:** audit all `Colors.white` occurrences in `lib/features/` and `lib/core/`.
- **200% text scaling overflow (`TC-3.2`):** `SnapAppBar` with subtitle or `RadioGroup` labels could clip at 2× scale. **Mitigation:** `maxLines: 1, overflow: TextOverflow.ellipsis` on header title/subtitle and re-run `TC-3.2`.
- **Flutter 3.41 `RadioGroup` API:** avoid deprecated `groupValue`/`onChanged` on `RadioListTile` so `--fatal-infos` stays clean.
- **Font asset size:** bundle only the 5 needed weights (or single variable TTF) to keep APK delta well under 1 MB.
