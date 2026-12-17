# 000 — SnapSpec Master Product, Engineering & 100k+ Growth Plan

- **Status**: Phase 1 Completed (Pending Phase 2 Go-Ahead)
- **Commit**: `bb734ff`
- **Positioning**: India-first Exam & Govt ID Powerhouse (SSC, UPSC, IBPS, NEET, JEE, PAN, Aadhaar, Passport) + Clean Global PDF/Photo Utility
- **Growth & Attribution Rule**: Safe Hybrid — exam/ID portal exports remain 100% untouched for strict portal acceptance; shareable Exam Spec Cards carry clean attribution + Play link; general free PDF/collage outputs offer an opt-out footer toggle.
- **First-Run Activation**: Single dismissible Goal-Picker card/sheet on first launch (*Exam Form*, *Govt ID / Passport*, *PDF & Photo Tools*) + instant English/Hindi switch (zero forced carousels).

---

## Audit & Diagnosis Summary

### Animation Audit Highlights (vs. Emil Kowalski / `AUDIT.md`)
- **HIGH (`lib/features/gate/internet_gate.dart:129-131`)**: `AnimatedSwitcher` uses `switchOutCurve: Curves.easeIn` over `420ms` (> 300ms UI budget), delaying perceived launch transition.
- **HIGH (`lib/core/widgets/pressable.dart:37-41`)**: Ignores `MediaQuery.disableAnimationsOf(context)`, uses bare symmetric `110ms` `Curves.easeOut` instead of asymmetric press-down (`120ms`) / release (`180ms`) with exponential `Cubic(0.23, 1, 0.32, 1)`.
- **MEDIUM (`lib/core/widgets/skeleton.dart:26-29`, `lib/features/pro/processing_screen.dart:355-357`)**: Repeating `AnimationController`s keep ticking when reduced motion is enabled instead of pausing in `didChangeDependencies`.
- **MEDIUM (`lib/features/verification_report/verification_report_screen.dart:623-641`, `lib/features/studio_editor/studio_editor_screen.dart:789`, `lib/features/home/widgets/continue_section.dart:148-155`)**: Hardcoded curves/durations without tokens; `_ResultHero` scales from `0.72` (below `0.90` physicality floor) without opacity; Studio `AnimatedSwitcher` ignores reduced motion; toggling `"Add Candidate Name & Date of Photo Slate"` teleports open.

---

## Phase 1: Stability, Motion Craft, Activation & Core Workflow Depth (Immediate Execution)

### Track 1A — Fix `HONEST-3c` Concurrency Blocker & Baseline Verification
1. Reproduce `test/audit/honest_claims_test.dart` (`HONEST-3c`) and inspect interaction between [`UploadThumb`](file:///c:/Document%20Shrink/document_shrinking_starter/lib/features/studio_editor/widgets/source_buttons.dart#L63-L85) (`PdfPageThumb` calling `PdfTools.thumbnail` via `pdfrx`) and `StudioEditorScreen` / `PdfShrinker` teardown/init under `SingleChildScrollView`.
2. Serialize or defer `PdfTools.thumbnail` safely in [`PdfPageThumb`](file:///c:/Document%20Shrink/document_shrinking_starter/lib/features/tools/widgets/tool_common.dart#L442-L513) / `PdfTools` so concurrent PDFium open/shrink calls never contend or hang.
3. Verify full `flutter test` suite + `flutter analyze --fatal-infos`.

### Track 1B — Motion Overhaul (Plans `001`–`003`)
1. Add `AppMotion` (`easeOut`, `easeInOut`, `pressDown`, `pressUp`, `fast`, `medium`, `celebrate`) to `lib/core/theme/tokens.dart`.
2. Remove `Curves.easeIn` from `InternetGate` (`switchOutCurve`), add opacity-safe reduced-motion transitions to `BootScreen`, `Pressable`, `StudioEditorScreen`, `ProcessingScreen`, and `VerificationReportScreen`.
3. Pause idle `AnimationController` loops in `SkeletonBox` and `_Pulse` when `disableAnimationsOf(context)` is true.
4. Animate `_ResultHero` from `scale(0.92) + opacity(0)` using `AppMotion.easeOut`, and add `AnimatedSize` + subtle fade on Studio Slate option expansion.

### Track 1C — Month-1 Growth & Day-1 Conversion Loops
1. **Fast First-Launch Goal Picker (`lib/features/home/widgets/goal_picker_banner.dart` / `SettingsStore`)**:
   - Single dismissible card on Home (persisted `onboarding_goal` & `onboarding_done` in `SettingsStore`) letting users pick *Exam Form*, *Govt ID / Passport*, or *PDF & Photo Tools* + switch **English / हिन्दी** in one tap—without ever blocking immediate tool access.
   - Re-prioritizes Home order subtly or jumps straight to matching category/tools.
2. **1-Tap Share Exam Spec Card (`lib/features/portal/portal_screen.dart`, `lib/features/portal/spec_card_share.dart`)**:
   - Generates a crisp, WhatsApp/Telegram-friendly spec summary card image + copyable text checklist (`Portal · Slot · Pixels · KB · DPI · Format`) plus Play Store install prompt (`"Checked offline with SnapSpec"`), turning every student study group into an organic acquisition channel.
3. **Custom Reusable Portal Presets (`lib/core/database/custom_presets.dart`, `lib/features/home_search/home_search_screen.dart`)**:
   - Let users create, save, edit, and share custom exact-spec presets (KB min/max, W×H px, DPI, PDF/JPG, Slate toggle) right inside HomeSearch / Tools alongside the built-in 150+ exams.
4. **Honest Post-Result Rating Nudge & Safe Hybrid Share Attribution (`lib/features/verification_report/verification_report_screen.dart`, `lib/features/tools/tool_output_screen.dart`)**:
   - Surface a subtle 1-tap **"Finding SnapSpec helpful? Rate on Play Store"** prompt *only* after a verified green `allPassed` Compliance Result (persisted `rated_or_dismissed` in `SettingsStore` so it never nags repeatedly).
   - Add an opt-out toggle in free general `Images to PDF` / non-portal `ToolOutputScreen` exports (`"Include 'Made offline with SnapSpec' footer"`)—never touching Exam/ID/Photo outputs.

### Track 1D — Deep Tool Upgrades (`Fill & Sign`, `Redact`, `Studio`, `Result Comparison`)
1. **Fill & Sign (`lib/features/tools/fill_sign_screen.dart`)**:
   - **Persistent Saved Signature**: Persist user's drawn signature strokes/PNG to `SettingsStore` / app documents (`saved_signature.png`) so frequent form fillers don't redraw every launch.
   - **Direct Corner Drag-to-Resize Handle**: Attach a 48 dp bottom-right resize handle directly on the selected stamp overlay (keeping the bottom `Size` slider synced for precision/accessibility).
   - **Freehand Pen & Highlighter Tool**: Add an ink/highlighter mode drawing smooth strokes directly onto the active page and compositing crisply into `PageStamp` on save.
2. **Redact PDF (`lib/features/tools/redact_pdf_screen.dart`)**:
   - **Drag-to-Move & Corner Drag-to-Resize**: Drag inside a selected `RedactBox` to reposition it, or drag its bottom-right 48 dp handle to resize accurately.
   - **Multi-Step Undo & Redo History**: Track `_redoBoxes` and box additions/removals/edits cleanly with Undo & Redo toolbar controls.
   - **Search-All Match Review**: Show per-page match count after `"Mark all"` so users can jump straight to pages with marked matches.
3. **Studio Editor (`lib/features/studio_editor/studio_editor_screen.dart`, `lib/features/verification_report/verification_report_screen.dart`)**:
   - **Multi-Page PDF Management**: When an uploaded PDF in a PDF slot has multiple pages (or alongside photos), expose per-page reorder / rotate / delete preview controls (reusing `PdfPageThumb` & `PageEdit`-style transforms) before fitting.
   - **Full Format Header Inspection**: Extend `_imageDims` to decode WebP (VP8/VP8L/VP8X) and BMP dimensions alongside JPEG/PNG so low-resolution warnings work across all accepted image types.
   - **Interactive Before / After Split Slider (`lib/core/widgets/fullscreen_preview.dart`, `verification_report_screen.dart`)**: Replace static tab-only Before/After toggle with a smooth draggable split-curtain comparison slider (plus accessible keyboard/button toggle).

---

## Phase 2: Scale, Localization, Batch Productivity & Tablet Ergonomics

### Track 2A — Vault Folders, Multi-Select & ZIP Backup (`vault_history_screen.dart`, `archive`)
- Group Vault documents by Portal/Folder (`All`, `By Portal / Folder`, `Photos`, `PDFs`).
- Multi-select mode with batch **Share as ZIP** (using `archive` already present in `pubspec.lock`), batch **Save**, and batch **Delete**.
- Local Vault Export / Backup ZIP flow for phone migration.

### Track 2B — Batch QuickTools Queue (`quick_tool_screen.dart`, `tool_output_screen.dart`)
- Allow multi-photo and multi-PDF batch compression/resize queues in `QuickToolScreen` with progress indicator, per-file result summary, and multi-file export.

### Track 2C — Full Localization (`app_en.arb`, `app_hi.arb`, `AppLocalizations`)
- Extract hardcoded English strings from Studio, QuickTools, Tools, Portal, Vault, Privacy, and Verification Report into `lib/l10n/app_en.arb`.
- Ship complete Hindi translation (`lib/l10n/app_hi.arb`) with locale selector (`System`, `English`, `हिन्दी`) in onboarding & `SettingsScreen`.
- Locale-aware date format hint/default (`DD-MM-YYYY` in India/UK vs `MM-DD-YYYY` in US) inside Studio's Candidate Slate field.

### Track 2D — Streaming File I/O, Reactive State & Desktop/Tablet Polish
- **File-Backed `PickedFile` / `StudioUpload`**: Carry optional `String? path` alongside lazy buffered reads so large 25–100 MB PDFs & 30-photo batches avoid holding every file uncompressed in RAM simultaneously, while preserving zero-friction in-memory test constructors.
- **Lazy Tab Mounting & Reactive Riverpod State**: Replace `HomeShell`'s eager `IndexedStack` + manual `ListenableBuilder` listeners with clean Riverpod `ChangeNotifierProvider` / lazy-mounted tabs so Vault/Tools don't build prematurely on cold start.
- **Tablet & Chromebook Power-User Controls**: Drag-and-drop file import on Home/Studio/Tools + keyboard shortcuts (`Esc` to deselect/dismiss, `Ctrl+Z` / `Ctrl+Y` / `Ctrl+Shift+Z` undo/redo in Fill & Sign and Redact, Left/Right arrows for PDF pages).
