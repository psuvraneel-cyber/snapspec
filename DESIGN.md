# Design System: SnapSpec (as implemented)

Portal-first layout ("Bold & Warm", Stitch Variant B): the user starts from the
portal they are applying to, sees its checklist, and fits one document slot at a
time. Calm, clear and trustworthy; numbers are always measured, never claimed.

All colours come from `AppColors.of(context)` (`lib/core/theme/app_palette.dart`)
and all spacing, radii and type from `lib/core/theme/tokens.dart`. Never hard-code
hex values in widgets.

## 1. Palettes

| Token | Light (`standard`) | Dark (`dark`) | High contrast (`highContrastLight`) |
|---|---|---|---|
| canvas | `#F8FAFC` | `#0B1220` | white |
| surface | white | `#121B2E` | white |
| ink | `#0F172A` | `#E6ECFF` | black |
| mutedInk | `#475569` | `#A5B4CF` | `#1F2937` |
| primary | `#1D4ED8` | `#8FB0FF` | `#0B2A8A` |
| primaryWash | `#E0E9FF` | `#1C2A4D` | white |
| verified | `#047857` | `#5EE0A8` | `#064E3B` |
| warning | `#92400E` | `#F6B26B` | `#7C2D12` |
| danger | `#B91C1C` | `#FF8A8A` | `#7F1D1D` |
| shadow | `#1E293B` @ 25% | black @ 40% | none |
| trackMuted | `#E0E9FF` | `#1C2A4D` | `#D1D5DB` |

- Portal categories use `Tint`s (ink + wash) keyed by `TintKey`.
- High contrast: black text, 2 px borders, no gradients; overrides Appearance.
- Every ink/wash pair is tested for WCAG AA (≥ 4.5:1) in all palettes
  (`test/ui/phase2_test.dart`).
- Splash and boot screen use the fixed `splashNavy` (`#001559`) in every theme so
  the hand-over from the Android splash is seamless.

## 2. Tokens

- **Space:** xs 4 · sm 8 · md 12 · lg 16 · xl 20 · xxl 24 · xxxl 32
- **Radii:** sm 10 · md 14 · lg 16 · xl 18 · pill 28
- **Elevations:** none 0 · card 3 · floating 6
- **AppText:** display, title, section, body, bodyStrong, caption, numbers
- **Typeface:** Plus Jakarta Sans (bundled static TTFs 400–800, SIL OFL);
  `AppType.numbers` uses tabular figures for sizes, pixels and DPI. The name strip
  on photos uses the system font for full Unicode coverage.

## 3. Components

- `SnapAppBar` – shared header for secondary screens.
- `EmptyState` – Vault, Search and Portal empty views with one clear action.
- `SkeletonBox` / `HomeSkeleton` / `ListSkeleton` – loading placeholders.
- `Pressable` – press-scale feedback on tiles.
- `BootScreen` – continues the Android 12+ splash, then cross-fades into the app.
- Home: `HomeHeader` (search button), `PrivacyCard`, `ContinueSection` (progress ring),
  `PopularTools` (grid of top on-device tools), `AdBannerSlot`, `PopularGrid`
  (popular exam/ID portals), `CategoryList`, `LegalFooter`
  (`lib/features/home/widgets/`).
- Tools: `ToolsScreen` (`pdfTools`, `photoTools` on-device tools list,
  `lib/features/tools/`).
- Studio: `SpecCard`, `SourceButton`, `UploadList` (reorder + crop/rotate), `OptionCard` (`lib/features/studio_editor/widgets/`), live name/DOP strip preview, step labels while processing.
- Result: `_ResultHero` (animated badge, "3.0 MB → 22.0 KB · 413 × 531 px"), interactive preview (fullscreen Before/After image zoom, multi-page PDF page preview + inspection, "Adjust in Studio" recovery when checks fail), check rows (measured from the output file plus quality warnings).
- Tools: `ToolsScreen` (live search filter + active-tab ad gating), `ToolScaffold`, `PdfThumbCache`, interactive tool screens (`ToolOutputScreen` fullscreen preview, inline rename, Keep in Vault).

## 4. Screens

Shell navigation has four bottom tabs: **Home · Tools · Vault · Settings**.

1. **Home** – header ("SnapSpec · Private PDF & photo tools") with search,
   Privacy card (links to **Privacy promise**), Continue card, Popular tools,
   inline banner (hidden for Pro), Forms with exact size rules (popular portals +
   category list), legal footer.
2. **Tools** – full on-device PDF and Photo toolkit (13+ offline tools).
3. **Portal** – checklist of slots with progress and the non-affiliation note.
4. **Studio** – spec card, Camera / Gallery / Files, drag/arrow page reorder, interactive crop & rotate (`_StudioCropDialog`),
   options (live-previewed name/date strip with date picker, paper clean-up, scanner look), pre-ad encrypted PDF validation, one primary button.
   No ads on this screen.
5. **Processing** (free users past the 3 monthly free uses) – the user's file,
   the current step and a short ad (interstitial, then a banner); the result
   waits at least 5 s only when an ad was shown; with no full-screen ad it
   waits up to 5 s for the banner. Skipped entirely for SnapSpec Pro and
   rewarded-ad tools (`JobGate`).
6. **Result** – verdict, measured stats, zoomable Before/After & PDF page preview, checks, "Adjust in Studio" recovery when needed, Save / Share (free),
   Keep in Vault (`VerificationReportScreen` / `ToolOutputScreen`).
7. **Vault, Settings (SnapSpec Pro card first, Privacy choices / Privacy promise,
   Appearance, Storage cache clean-up, version), Search, Quick tools (1 KB min default + quick KB chips), Pro (`ProScreen`).**

## 5. Rules

- No emojis as icons; Material icons only.
- Touch targets ≥ 48 dp; layouts must survive 200% text size.
- Plain English copy; no "magic", "seamless", "next-gen".
- Never show a number the app didn't measure.

## Future (not implemented)

- Document bundles ("combo packs") that fit several slots at once.
