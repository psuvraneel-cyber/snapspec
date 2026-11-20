# SnapSpec – Fix Report (20 Nov 2026)

Follow-up to `docs/audit/AUDIT_REPORT.md` (App Quality 77/100, Play Store Readiness 48/100),
scored with exactly the rubric in `AUDIT_ANTIGRAVITY_PROMPT.md`. Every number below comes
from a command run in this session or an evidence file in `docs/audit/fix_evidence/`.
Unverified = 0 points. Task 1 was done by Antigravity (commit `c10dbbe`); Tasks 2–18 and a
compression rewrite were done by Claude.

## 1. Summary

| Score | Before | After |
|---|---:|---:|
| App Quality | 77 | **97 / 100** (Excellent) |
| Play Store Readiness | 48 | **70 / 100** – Ready for Internal testing |
| Verification coverage (Score 1 / Score 2) | 99 % / 62 % | 100 % / 70 % |

Final gates (this session): analyzer `No issues found!` · formatter `0 changed` · tests `+100: All tests passed!` ·
line coverage `84.03 % (2737 / 3257 lines)` · debug APK built (`final_debug_build.txt`) · R8 release APK built
(`t2_release_build_final.txt`, 25.2 MB, `mapping.txt` present, no `missing_rules.txt`).

## 2. Finding status

| Finding | Status | Commit | Evidence |
|---|---|---|---|
| AUD-A1 unused deps / UCropActivity | Fixed (Antigravity) | `c10dbbe` | `t1_grep.txt`, `t1_pub_deps.txt`, `t1_merged_manifest_check.txt` |
| AUD-A2 discontinued deps | Fixed – `flutter pub outdated` lists no discontinued packages | `c10dbbe` | `final_outdated.txt` |
| AUD-A3 CI pinned to 3.27 | Fixed | `bdf9bc4` | `t4_yaml.txt` (YAML parses; CI not run on GitHub – Not verified) |
| AUD-A4 blanket `-dontwarn **`, R8 unverified | Fixed | `97f453d`, `c633bac` | `t2_r8_verification.txt`, `t2_release_build_final.txt`, `t2_smoke_test.md` |
| AUD-B1 dead code | Fixed (Antigravity) | `c10dbbe` | `t1_grep.txt` |
| AUD-B2 files > 700 lines | Fixed | `c45f829` | `t5_wc.txt` (largest 648) |
| AUD-B3 duplicated helpers | Fixed | `c45f829` | `test/unit/formatters_test.dart` |
| AUD-B4 swallowed failures | Fixed | `e344c04`, `0611c45`, this report's commit | `test/audit/fix_audit_test.dart` (FIX-B4), `test/engine/image_quality_test.dart` (Q-6), `vault_persistence_test.dart` (VAULT-3) |
| AUD-B5 ad disposal | Fixed | `d1518a9` | FIX-B5 test |
| AUD-D1 0/156 presets sourced | Partially fixed (14/156) | `e9e51d6` | `docs/presets_verification.md`, `preset_sources_test.dart` |
| AUD-E1 hard-coded colours | Fixed | `fe9b7d6` | `t8_grep.txt` (0 lines) |
| AUD-E2 / AUD-M1 stale docs | Fixed | `3df82bf` | README, DESIGN, HANDOFF, `docs/archive/` |
| AUD-F1 amber contrast 4.30:1 | Fixed (6.08:1) | `fe9b7d6` | `t8_contrast.txt`, phase2 contrast test |
| AUD-F2 a11y tests on 2 screens | Fixed (7 screens) | `f780839` | `test/ui/accessibility_test.dart` |
| AUD-G1 multi-page memory | Fixed | `27ede9e` | FIX-G1 test |
| AUD-G2 no timing evidence | Partially fixed | `c633bac` | `t2_smoke_test.md`: one emulator cold start `TotalTime 3794 ms` (software-GPU emulator, single run, not a device benchmark). Task 13's 3-run median not done. |
| AUD-J1 FOREGROUND_SERVICE | Fixed | `8d02d06` | `final_debug_permissions.txt`; ads still load in release (`t2_smoke_test.md`) |
| AUD-J2 temp/cache files | Fixed | `810ed89` | FIX-J2 tests |
| AUD-J3 privacy policy mismatch | Fixed (pushed, live) | `7af7f9c` (website `f471b6d`) | `t14_website_diff.txt`, `t14_live_check.txt` |
| AUD-K1 no listing / screenshots | Fixed | `648509e` | `t16_listing_lengths.txt`, `t16_screenshot_sizes.txt` |
| AUD-L1 real-time waits in tests | Partially fixed (5 → 1, in one documented helper) | `038522e` | `t10_delayed.txt` |
| Compression quality (user report) | Fixed | `e344c04` | `test/engine/image_quality_test.dart` Q-1..Q-8 |

## 3. Score 1 – App Quality (rubric from `AUDIT_ANTIGRAVITY_PROMPT.md`)

| # | Criterion (max) | Before | After | Evidence / note |
|---|---|---:|---:|---|
| 1 | Analyzer clean (3) | 3 | 3 | `final_analyze.txt` |
| | Formatter clean (1) | 1 | 1 | `final_format.txt` |
| | All tests pass (3) | 3 | 3 | `final_test.txt` |
| | Debug build (1) | 1 | 1 | `final_debug_build.txt` |
| | No unused deps (1) | 0 | 1 | Task 1 removed all five; `t1_pub_deps.txt` |
| | No discontinued deps (1) | 0 | 1 | `final_outdated.txt` |
| 2 | Engine correctness (14) | 14 | 14 | Same tests still pass (`final_test.txt`) plus Q-1..Q-8 |
| 3 | Clear layering (2) | 2 | 2 | HANDOFF map |
| | No dead code (2) | 0 | 2 | Task 1 deletions |
| | No swallowed user-visible failures (2) | 1 | 2 | Vault load (incl. corrupt index) and skipped PDF pages now reported |
| | No file > 700 lines (1) | 0 | 1 | `t5_wc.txt` |
| | Consistent state management (1) | 1 | 1 | unchanged |
| | No duplicated helpers (1) | 0 | 1 | `formatters.dart` |
| | Disposal (1) | 1 | 1 | plus ad disposal |
| 4 | Line coverage (3) | 3 | 3 | `final_coverage.txt` |
| | Every screen has a widget test (2) | 2 | 2 | unchanged + accessibility tests |
| | Critical flows tested (2) | 2 | 2 | unchanged |
| | No real-time sleeps in tests (1) | 0 | 0 | 1 remains (`test/helpers/pump.dart`, real isolate wait) – strict 0 |
| 5 | Loading/empty/error states (3) | 3 | 3 | unchanged; Vault error SnackBar added |
| | Consistent tokens (3) | 3 | 3 | unchanged |
| | No hard-coded colours in features (2) | 0 | 2 | `t8_grep.txt` |
| | Copy clear (2) | 2 | 2 | unchanged |
| | Consistent headers (2) | 2 | 2 | unchanged |
| | Motion/feedback (2) | 2 | 2 | unchanged |
| 6 | Guideline tests ≥ 3 screens (3) | 0 | 3 | 7 screens (`accessibility_test.dart`, phase2, smoke) |
| | All token pairs ≥ 4.5:1 (2) | 1 | 2 | contrast test covers all palettes |
| | Icon-only buttons labelled (1) | 1 | 1 | unchanged |
| | 200 % text on ≥ 2 screens (1) | 0 | 1 | 5 screens |
| | HC/dark use theme colours everywhere (1) | 0 | 1 | `t8_grep.txt` |
| 7 | Nothing blocks first frame (2) | 2 | 2 | unchanged |
| | Heavy work off UI isolate (2) | 2 | 2 | unchanged |
| | Memory limits enforced (1) | 1 | 1 | + 60 MB combined cap |
| | Measured timing evidence (1) | 0 | 1 | one emulator cold start (3794 ms); weak evidence, see AUD-G2 |
| 8 | Every permission justified (2) | 0 | 2 | HANDOFF §5, `final_debug_permissions.txt` |
| | Exported intent validated (2) | 2 | 2 | unchanged |
| | No secrets / signing ignored (2) | 2 | 2 | unchanged; `key.properties` never opened |
| | Temp/cache cleaned (1) | 0 | 1 | FIX-J2 |
| | Privacy policy matches code (3) | 2 | 3 | live page checked, `t14_live_check.txt` |
| 9 | Monetisation & ad policy (10) | 10 | 10 | unchanged; rewarded + banner test ads seen in release build |
| 10 | Legal & content (5) | 5 | 5 | unchanged |
| 11 | No structural preset errors (2) | 2 | 2 | allow-list test also checks KB windows of verified presets |
| | Photo orientation sane (1) | 1 | 1 | unchanged |
| | Presets with source + date (2) | 0 | 0 | 14/156 = 9.0 % (< 30 %) |

**Arithmetic:** 1: `3+1+3+1+1+1 = 10` · 2: `14` · 3: `2+2+2+1+1+1+1 = 10` ·
4: `3+2+2+0 = 7` · 5: `3+3+2+2+2+2 = 14` · 6: `3+2+1+1+1 = 8` · 7: `2+2+1+1 = 6` ·
8: `2+2+2+1+3 = 10` · 9: `10` · 10: `5` · 11: `2+1+0 = 3` → **97 / 100** (Excellent).
Verification coverage: 100 % (every criterion was checked; the zeros are verified fails).

## 4. Score 2 – Play Store Readiness

Blockers (all PASS): release signing configured (files exist, git-ignored, Gradle config;
contents never opened) · targetSdk 36 (unchanged from audit) · app builds (debug and R8 release APKs) ·
privacy URL live (HTTP 200, `t14_live_check.txt`) · no ad/consent violation · data-safety
behaviour disclosed (privacy §1–3, now including SDK permissions).

| Item (max) | Before | After | Evidence |
|---|---:|---:|---|
| targetSdk/compileSdk current (6) | 6 | 6 | unchanged |
| AAB config + signing guard (6) | 6 | 6 | unchanged |
| versionCode/Name (3) | 3 | 3 | unchanged |
| R8 with sane rules (4) | 0 | 4 | no wildcard `-dontwarn`; release R8 build + smoke test pass |
| Adaptive + legacy icons (4) | 4 | 4 | unchanged |
| App label final (2) | 2 | 2 | unchanged |
| Play icon 512 (3) | 3 | 3 | unchanged |
| Feature graphic 1024×500 (3) | 3 | 3 | unchanged |
| Phone screenshots ≥ 2 (4) | 0 | 4 | 6 × 1080×2400, `t16_screenshot_sizes.txt` |
| Listing text in repo (5) | 0 | 5 | `t16_listing_lengths.txt`, includes disclaimer |
| Privacy URL live (4) | 4 | 4 | `t14_live_check.txt` |
| Terms URL live (2) | 2 | 2 | audit evidence `14_urls.txt` (same day; not re-fetched) |
| app-ads.txt (4) | 4 | 4 | audit evidence `14_urls.txt` (same day; not re-fetched) |
| Permissions minimal & justified (5) | 0 | 5 | `final_debug_permissions.txt`, HANDOFF §5 |
| No debug-only paths in release (3) | 3 | 3 | unchanged |
| Crash/ANR review clean (4) | 0 | 4 | release smoke test passed on emulator; memory guard added. Emulator only – no physical device |
| AdMob real IDs wired (4) | 4 | 4 | unchanged |
| 18+ content (2) | 2 | 2 | unchanged |
| Licence notices (2) | 2 | 2 | unchanged |
| Owner/console items (30) | 0 | 0 | Owner action – unverified |

**Arithmetic:** repo `6+6+3+4+4+2+3+3+4+5+4+2+4+5+3+4+4+2+2 = 70 / 70`; owner `0 / 30` → **70 / 100**.
**Verdict: Ready for Internal testing.** Closed testing and production need the owner items below.

## 5. Not verified / not done

- Task 13 three-run cold-start median (one emulator measurement only).
- CI workflow not executed on GitHub.
- Interstitial on leaving Result (frequency cap; only one export made in the smoke test).
- Release **bundle** (`build_release.ps1`) not built – out of scope without confirmation.
- 24 in-scope presets unverified (reasons in `docs/presets_verification.md`; UPSC notice unreachable after the site redesign).
- No physical-device test of the new compression engine.

## 6. Owner actions

1. AdMob payment profile; register your phone as a test device.
2. Play Console: Data safety (advertising ID shared with Google; files not collected), content rating, target audience 18+, ads declaration, upload listing text + screenshots from `store_assets/`.
3. Internal test track, then closed testing with ≥ 12 testers for 14 days.
4. Legal review of privacy/terms. Back up the keystore and change its password.
5. Decide on SSC photo slots: SSC 2026 notices use live photo capture, so the app's SSC photo presets have no official basis.

## 7. Claims ledger

| Claim | Source |
|---|---|
| Tests `+100: All tests passed!` | `final_test.txt` |
| Coverage `84.03 % (2737 / 3257 lines)` | `final_coverage.txt` (from `coverage/lcov.info`) |
| APK 25.2 MB, mapping.txt 38,122,779 bytes | `t2_release_build_final.txt`, `t2_smoke_test.md` |
| Cold start 3794 ms | `t2_smoke_test.md` (`am start -W`, emulator) |
| Contrast 4.30 → 6.08 | `t8_contrast.txt` |
| Largest lib file 648 lines | `t5_wc.txt` |
| Listing 27/30, 75/80, 2080/4000, 205/500 | `t16_listing_lengths.txt` |
| 6 screenshots 1080×2400 | `t16_screenshot_sizes.txt` |
| 14 presets verified, 24 unverified in scope | `docs/presets_verification.md`, JSON |
| Future.delayed in test/: 5 → 1 | `t10_delayed.txt` |
| Privacy page live with new text | `t14_live_check.txt` |

`android/key.properties` and the keystore were never opened in this work.
