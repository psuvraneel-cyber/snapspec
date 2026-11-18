# Full App Review & Audit – Prompt (Antigravity · Gemini 3.8 Flash, High)

Run this AFTER the Phase 2 prompt is finished. Copy everything below the line into Antigravity as one task.

---

## ROLE AND MISSION
You are an independent senior auditor (Flutter/Android engineering, UX, accessibility, security/privacy, AdMob and Google Play policy). Audit **SnapSpec: Photo & PDF Tools** in `C:\Document Shrink\document_shrinking_starter` (Android package `com.suvraneel.snapspec`) end to end, then produce:
1. an **App Quality Score out of 100**, and
2. a **Play Store Readiness Score out of 100**,
both computed with the fixed rubrics below and backed only by evidence you collected in this session.

This is a **read-only audit**. You are a reviewer, not a fixer.

## THE EVIDENCE RULES (most important – read twice)
1. **Every factual claim needs evidence** you produced in this session: either
   - a file reference `path:line` (or `path:line-line`) with a short quote (≤ 3 lines), or
   - a command you ran, with the relevant output lines copied verbatim (saved to `docs/audit/evidence/`).
2. **Every number** in the report (test counts, coverage %, file sizes, APK/AAB size, preset counts, line counts, contrast ratios, permission counts, scores) must appear in the **Claims Ledger** (Appendix A) with its exact source. If a number is not in the ledger, it must not be in the report.
3. **Never invent results.** Do not guess test outcomes, performance timings, crash rates, device behaviour, install sizes, ad revenue, review ratings or user numbers. If you did not measure it, write **"Not verified – <reason>"**.
4. **Unverifiable = zero points.** A rubric criterion you could not verify earns 0 and is listed under "Not verified". The score is therefore a *lower bound*; also report **Verification coverage = verified rubric points ÷ 100**.
5. **Separate fact from judgement.** Use the labels **[FACT]** (directly evidenced) and **[ASSESSMENT]** (your reasoned opinion, citing the facts it rests on). Scores must cite the facts they rely on.
6. **No external comparisons without sources** (no "better than competitor X", no market statistics). Policy statements about Google Play / AdMob must name the policy and, if you browse, link the official page; if you cannot browse, say "from training knowledge – verify".
7. **Quote, don't paraphrase,** when a finding depends on exact text (manifest entries, privacy-policy sentences, UI strings).
8. If a command fails, record the failure output and continue; do not retry silently with altered commands without noting it.
9. Do not round in a way that changes meaning; show arithmetic for every score.

## HARD SAFETY / SCOPE RULES
- **Do not modify any existing file** in `lib/`, `test/`, `android/`, `ios/`, `assets/`, `config/`, `scripts/`, `tool/`, `website/`, `pubspec.yaml`.
- You MAY create files only under `docs/audit/` and temporary probe tests named `test/zz_audit_*_test.dart`. **Delete every probe test before finishing** and list them in the report (what they tested, result).
- **Never open, print, copy or quote `android/key.properties`** or attempt to read the keystore password. Do not run `keytool` with a password.
- **Do not build the release bundle or run `scripts/build_release.ps1`** unless the user explicitly confirms in chat during this task. Without that confirmation, mark release-artifact criteria (AAB size, release signing of an artifact, R8 output) as "Not verified – release build not run". A debug APK build is allowed.
- Do not upload anything, change GitHub repos, or log in to AdMob/Play Console. Network use is limited to read-only HTTP GETs of the public URLs listed in Section 7 (if browsing/curl is available).
- Do not paste secrets. If you find something that looks like a secret, report only its file path and type, never its value.

## SETUP (run first, save every output to `docs/audit/evidence/`)
Create `docs/audit/evidence/`. For each command, save full output to a file named in brackets (use `| tee` or redirect) and cite those files.
```
flutter --version                                   [00_flutter_version.txt]
flutter pub get                                     [01_pub_get.txt]
flutter analyze --fatal-infos                       [02_analyze.txt]
dart format --output=none --set-exit-if-changed lib test tool   [03_format.txt]
flutter test --coverage                             [04_test.txt]
flutter pub outdated                                [05_outdated.txt]
flutter pub deps --style=compact                    [06_deps.txt]
flutter build apk --debug --target-platform android-x64          [07_debug_build.txt]
git log --oneline -n 30   (if git exists)           [08_git_log.txt]
git status --short --ignored                        [09_git_status.txt]
```
Then compute from `coverage/lcov.info`: total line coverage % and per-file coverage for every file in `lib/` (write a small script; save output as [10_coverage.txt]). Find the merged manifest produced by the debug build under `build/app/intermediates/merged_manifest/` and save it as [11_merged_manifest_debug.xml]. Read the 'HANDOFF.md' and 'docs/phase2_plan.md' (if present) for context, but **verify every claim in them yourself** – they are not evidence.

---

## AUDIT SCOPE – CHECK EVERYTHING BELOW
For each area: list what you inspected (files, commands), findings with evidence, and the rubric points awarded.

### A. Build health & dependencies
- Analyzer, formatter, tests (pass/fail counts exactly as printed), coverage %.
- Every dependency in `pubspec.yaml`: is it actually imported in `lib/` (`grep -rn "package:<name>" lib`)? List unused ones (candidates from history: `image_cropper`, `flutter_image_compress`, `in_app_review`, `flutter_secure_storage`, `printing`, `intl` – verify each, do not assume).
- Outdated/discontinued packages from `pub outdated`.
- Android config: `android/app/build.gradle.kts` – `minSdk`, `targetSdk`, `compileSdk`, ABI filters, minify/shrink, proguard rules (`-dontwarn **` present?), signing logic and guards, AdMob App ID placeholders per build type.
- CI file `.github/workflows/ci_release.yml`: does its Flutter version and steps match the current project (would it pass)? Evidence only from the file.

### B. Architecture & code quality
- Map modules vs `HANDOFF.md`; flag mismatches.
- Dead code: classes never referenced (`grep` each public class in `lib/core/` – e.g. `AuthService`, `AuditLogger`, `ComboPack` leftovers). Report with grep evidence.
- Largest files (`wc -l lib/**/*.dart`), deeply nested build methods, duplicated helpers (e.g. multiple `_shortSlot`/date formatters).
- Error handling: user-facing errors vs swallowed exceptions (`catch (_) {}` occurrences with locations).
- State management consistency (Riverpod providers, ChangeNotifier repository).

### C. Core engine correctness (use probe tests if needed)
Verify with existing tests and, where untested, temporary probe tests:
- Image fit: cover crop preserves aspect; contain keeps full signature; output exact px; KB within window; JFIF DPI correct; padding stays ≤ max.
- Name strip: rendered below photo; Unicode names; equal font size.
- PDF: multi-page; min-KB padding; keep-original path; encrypted PDF rejection; 20-page cap.
- `ComplianceChecker`: detects wrong px, non-JPEG, non-PDF, page count.
- File validation: 25 MB limit, magic bytes, filename sanitisation.
Report each as Verified (test name/output) or Not verified.

### D. Preset data quality (`assets/presets/portal_specs_v1.json`)
Write a script (save output [12_presets.txt]) that reports: total presets, distinct portals, per-category counts, duplicates, `min_size_kb >= max_size_kb`, non-positive dimensions, implausible DPI (not in {72,96,150,200,240,300,600}), orientation sanity for photos (height ≥ width expected for passport-style photos – list exceptions), count of presets with `source_url` and `last_verified` (expected 0 unless updated), and the most repeated (width, height, min, max) tuples (template-pattern signal). **Do not judge whether a spec matches the real portal unless you fetched the official notice in this session and cite it.**

### E. UI / UX & visual polish (per screen)
Screens: BootScreen, Offline screen, Home, Search (normal + pick mode), Portal checklist, Studio (photo slot, signature slot, PDF slot), Result, Vault (empty + filled), Settings, Quick tool, consent/reward sheets.
For each: hierarchy, spacing/typography consistency (tokens from Phase 2 if present), empty/loading/error states, copy clarity, consistency with `DESIGN.md`. Evidence = code references; screenshots only if you actually captured them (see Section H). Grep for hard-coded colours in `lib/features` (`Color(0x`, `Colors.` excluding white/black/transparent) and list them.

### F. Accessibility
- Existing guideline tests (`androidTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`) – which screens they cover (cite test file), pass/fail.
- 200 % text-scale test coverage – which screens.
- Semantics labels on icon-only buttons (grep `IconButton(` without `tooltip`).
- Compute WCAG contrast ratios for the colour tokens in `app_palette.dart` (light, high contrast, dark if present): ink & mutedInk on canvas & surface, each tint ink on its wash, white on headerGradient stops. Write the script; save [13_contrast.txt]; list any pair < 4.5:1 (normal text).
- High contrast and dark mode: do all screens use `AppColors.of(context)`?

### G. Performance & reliability (static analysis only unless measured)
- Startup path: what runs before first frame (`main.dart`, `InternetGate`, HomeScreen init) – any blocking awaits?
- Heavy work off the UI isolate (`Isolate.run` usage in engine/PDF) vs on it (`SlateRenderer`, rasterizer, JSON load).
- Memory risks: max input 25 MB, up to 20 rasterised pages held in memory, image decode sizes.
- Timers/listeners disposed (`dispose` coverage for controllers, `Timer.periodic`, ChangeNotifier listeners).
- Any timing number you report must come from a measurement you ran and saved; otherwise "Not verified".

### H. Optional device verification (only if feasible)
If an emulator can be started (`emulator -avd Antigravity_Test -gpu swiftshader_indirect -memory 2048`, build the APK BEFORE starting it – the PC has limited RAM), install the debug APK and capture screenshots of each screen in light / dark / high contrast to `docs/audit/screens/` using `adb shell screencap -p /data/local/tmp/x.png` + `adb pull` (never save to `/sdcard`). Test: launch → boot → home; share an image into the app; save with the rewarded test ad; offline screen via `adb shell cmd connectivity airplane-mode enable/disable`. Record exactly what you observed. Stop the emulator afterwards. If you skip this, every device-dependent criterion is "Not verified".

### I. Monetisation & AdMob policy compliance
- Placements: list every `AdBannerSlot` usage with file:line and placement type; confirm none in `studio_editor_screen.dart`; check distance from Save/Share (Result banner is inside scroll content, buttons in bottom bar – verify).
- Rewarded: opt-in sheet exists (`reward_gate.dart`), "Not now" path, reward decision logic (`AdMobController.decide`), no-fill fallback, offline block, one ad per file, Vault re-share gating.
- Interstitial: frequency cap values and trigger point (on leaving Result after export) – not on app open/close.
- Consent: UMP flow in `ad_service.dart`, Privacy choices entry in Settings, `DELAY_APP_MEASUREMENT_INIT` in manifest.
- IDs: `config/admob.prod.json` format, debug vs release App ID (from merged manifests), test-device support, Gradle guard against shipping test ads.
- `app-ads.txt` live and matching publisher ID (Section 7).
- Rate policy risk of "rewarded ad required for every save" as **[ASSESSMENT]** with reasoning; do not cite a specific policy clause unless you can quote it.

### J. Privacy & security
- Merged manifest permissions: list each permission and which dependency added it (use `--debug`/`processDebugManifest` report or manifest-merger blame file under `build/app/outputs/logs/` if present). Explain why each is needed; flag `FOREGROUND_SERVICE` and `ACCESS_ADSERVICES_*` origins.
- Exported components and intent filters (`MainActivity` SEND/SEND_MULTIPLE): input limits and validation in `MainActivity.kt` (file count, size cap, filename sanitising) and `share_intake.dart`.
- Data storage: vault location, temp files (cache `shared/`, temporary share files) – are they cleaned?
- Secrets: grep the repo (excluding `build/`, `.dart_tool/`) for `password`, `secret`, `api_key`, `token`, private key headers. Confirm `android/key.properties` and `*.jks` are git-ignored (`git check-ignore -v`). Report paths only.
- `website/` repo: confirm it contains only public pages + `app-ads.txt` (list files).
- Compare **every factual statement in `website/snapspec/privacy.html`** with the code (e.g. "no analytics", "files never uploaded", permissions table, consent, data storage). Each mismatch is a finding.

### K. Legal & Google Play policy content
- Non-affiliation disclaimer: present in app (Home footer, Portal note, Settings) and on the website – cite locations and quote.
- Terms page coverage; privacy policy contact details; governing law statement.
- Target audience / children: app copy and policy say not directed at children – evidence.
- Government-information policy: app names government portals; disclaimer + official-source links present? (cite `lib/core/legal.dart`, `website/snapspec/disclaimer.html`).
- Store listing text: is there any prepared listing copy in the repo? If none, that is a readiness gap.

### L. Testing quality
- Count of tests per file (from `flutter test` output or by grepping `test(`/`testWidgets(`), what each suite covers, notable gaps (screens/flows with no test), flaky patterns (fixed delays, real-time waits).

### M. Documentation & process
- Is the app under version control? Commit history quality.
- Are `README.md`, `HANDOFF.md`, `DESIGN.md`, `GEMINI.md` accurate vs code? List stale statements with evidence (e.g. README claims vs current features).

---

## SCORE 1 – APP QUALITY SCORE (100 points, fixed rubric)
Award points per criterion. Each criterion has explicit pass conditions; partial credit only where stated. Cite evidence IDs (from the findings or ledger) for every awarded point. Unverified = 0.

| # | Category (max) | Criteria and points |
|---|---|---|
| 1 | Build health (10) | Analyzer clean 3 · formatter clean 1 · all tests pass 3 · debug build succeeds 1 · no unused deps 1 (0 if any) · no discontinued deps 1 |
| 2 | Engine correctness (14) | Each of these verified by a passing test (existing or probe): aspect crop 2 · contain mode 1 · exact px + KB window + DPI 3 · slate below photo + Unicode 2 · PDF multi-page + min-KB 2 · keep-original PDF 1 · compliance checker catches wrong px & fake PDF 2 · file validation limits 1 |
| 3 | Code quality & architecture (10) | Clear layering matching HANDOFF 2 · no dead code 2 (−1 per dead class, min 0) · no swallowed exceptions that hide user-visible failures 2 (−0.5 each) · no file > 700 lines 1 · consistent state management 1 · no duplicated helpers 1 · disposal of controllers/timers 1 |
| 4 | Test quality (8) | Line coverage ≥ 70 % → 3, 50–69 % → 2, 30–49 % → 1 · every screen has ≥ 1 widget test 2 (−0.5 per uncovered screen) · critical flows tested (save/reward gate, offline gate, share intake pick, vault persistence) 2 · no real-time sleeps in tests 1 |
| 5 | UI/UX & visual consistency (14) | Every screen has loading/empty/error state 3 · consistent tokens (spacing/radius/type) 3 · no hard-coded colours in features 2 · copy clear, no jargon/placeholder text 2 · consistent headers 2 · motion/feedback present and purposeful 2 |
| 6 | Accessibility (8) | Guideline tests pass and cover ≥ 3 screens 3 · all token contrast pairs ≥ 4.5:1 2 (−0.5 per failing pair) · icon-only buttons labelled 1 · 200 % text-scale test on ≥ 2 screens 1 · high contrast/dark mode use theme colours everywhere 1 |
| 7 | Performance & reliability (6) | Nothing blocks first frame 2 · heavy image/PDF work off UI isolate 2 · documented memory limits enforced (25 MB, 20 pages) 1 · measured startup/processing timing evidence 1 (0 if not measured) |
| 8 | Security & privacy (10) | Every permission justified 2 · exported intent input validated/limited 2 · no secrets committed / signing files ignored 2 · temp/cache files cleaned 1 · privacy policy matches code (0 mismatches 3, −1 per mismatch) |
| 9 | Monetisation & ad policy (10) | No ads in Studio / near Save-Share 2 · rewarded strictly opt-in with no-fill fallback 2 · interstitial capped, not on open/exit 2 · UMP consent + privacy options 2 · release uses real IDs, debug uses test IDs, guard present 2 |
| 10 | Legal & content (5) | Non-affiliation disclaimer in app + web 2 · privacy + terms live with contact 2 · official sources linked 1 |
| 11 | Data quality (5) | No structural errors in presets 2 · photo orientation sane 1 · presets with source + last_verified: ≥ 80 % → 2, ≥ 30 % → 1, else 0 |

Show a table: criterion → points awarded → evidence IDs → note. Sum = **App Quality Score**. Band: 90–100 Excellent · 75–89 Good · 60–74 Fair · 40–59 Weak · < 40 Poor. Also show **Verification coverage %**.

## SCORE 2 – PLAY STORE READINESS SCORE (100 points)
Split into what the repo can prove and what only the owner/console can prove. Owner/console items can **never** be marked passed from the repo; mark them "Owner action – unverified" (0 points) unless the user supplies evidence in chat.

**Blockers** (any FAIL caps the readiness score at 49 and verdict "Not ready"): release signing configured (key.properties present + Gradle signing config – do NOT read the file contents; existence + `git check-ignore` + gradle config is enough) · targetSdk meets Google Play's current minimum for new apps (state the minimum you rely on and its source) · app builds (debug build success as proxy; release unverified unless built with permission) · privacy policy URL live (HTTP 200) · no ads/consent policy violation found in Section I · data-safety-relevant behaviour disclosed in privacy policy.

| Part | Item | Points |
|---|---|---|
| Repo (70) | targetSdk/compileSdk current 6 · AAB-capable release config + signing guard 6 · versionCode/versionName set 3 · R8/minify enabled with sane proguard rules 4 · adaptive icon + legacy icons present 4 · app label final 2 · Play icon 512×512 PNG in `store_assets/` (verify actual pixel size) 3 · feature graphic 1024×500 (verify size) 3 · phone screenshots in repo (≥ 2, correct aspect) 4 · store listing text prepared in repo (title ≤ 30 chars, short ≤ 80, full ≤ 4000, contains disclaimer) 5 · privacy URL live 4 · terms URL live 2 · app-ads.txt live + correct publisher 4 · permissions minimal & justified 5 · no debug-only code paths in release (e.g. test IDs only behind `ENV`) 3 · crash/ANR risk review clean 4 · AdMob real IDs wired 4 · content suitable for 18+ audience setting 2 · license notices (OFL font, if added) 2 |
| Owner/console (30) | AdMob payment profile complete 5 · own device registered as AdMob test device 3 · Data safety form completed 5 · content rating questionnaire 3 · target audience set 3 · ads declaration 2 · store listing + screenshots uploaded 4 · internal test track created 2 · closed test with ≥ 12 testers for 14 days (if personal account) 3 |

Show the table with evidence per item, the blocker results, the arithmetic, and verdict: **Ready for Internal testing / Ready for Closed testing / Ready for Production / Not ready**, with the exact items preventing the next level.

## 7. PUBLIC URLS TO CHECK (read-only GET, record status codes)
- https://psuvraneel-cyber.github.io/snapspec/privacy.html
- https://psuvraneel-cyber.github.io/snapspec/terms.html
- https://psuvraneel-cyber.github.io/snapspec/disclaimer.html
- https://psuvraneel-cyber.github.io/app-ads.txt (must contain `pub-4491880979711157, DIRECT, f08c47fec0942fa0`)
Save responses (status + first lines) to [14_urls.txt]. If network access is unavailable, mark "Not verified".

## REPORT – write `docs/audit/AUDIT_REPORT.md`
Structure exactly:
1. **Summary** – App Quality Score, Play Store Readiness Score + verdict, Verification coverage %, top 5 risks (each with evidence ID).
2. **Method** – what you ran, what you could not run and why.
3. **Findings** – grouped by area A–M. Each finding:
   `ID | Severity (Blocker/High/Medium/Low/Info) | Area | [FACT]/[ASSESSMENT] | Evidence (path:line quote or evidence file + lines) | Impact | Recommended fix (no code changes made)`.
4. **Score 1 table** with arithmetic.
5. **Score 2 table** with blockers, arithmetic and verdict.
6. **Not verified list** – every criterion scored 0 for lack of evidence, with what would be needed to verify it.
7. **Prioritised action plan** – ordered list (Blockers → High → Medium), each item referencing finding IDs and the score points it would recover.
8. **Probe tests** – names, purpose, result, confirmation they were deleted.
9. **Appendix A – Claims Ledger** – table: `Claim/number | Value | Source (command + evidence file:line, or path:line)`. Every number in the report must be here.
10. **Appendix B – Evidence index** – list of files in `docs/audit/evidence/` and what each contains.

## FINAL SELF-CHECK (do before finishing, and state the results at the end of the report)
- [ ] Every number in the report appears in the Claims Ledger with a real source.
- [ ] No sentence states a device result, timing, or test outcome that you did not observe.
- [ ] No existing project file was modified (`git status` shows only `docs/audit/` additions; show the output).
- [ ] All `test/zz_audit_*` probe files deleted.
- [ ] `android/key.properties` was never opened or printed.
- [ ] Both scores' arithmetic re-added and correct.
If any box cannot be ticked, say which and why.
