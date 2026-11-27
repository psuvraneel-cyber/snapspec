# SnapSpec Pro, free allowance and ads while processing (2026-11-27)

Branch `feature/pro-and-ads`. Release APK, x86_64, Google test ads only
(`ENV` not `prod`), built with `--dart-define=SNAPSPEC_FREE_USES=2` so the limit
could be reached quickly (the real limit is 10). Emulator `Antigravity_Test`.

## Automated checks
- `flutter analyze`: no issues.
- `flutter test`: 339 passed, 2 skipped (benchmark tests, need `SNAPSPEC_BENCH=1`).
  New: `test/monetization/monetization_test.dart` (26 tests: decision table, allowance,
  Pro status, JobKey, processing timing, gate end-to-end, Pro screen, real Merge and
  Organise screens).

## Emulator run (release build)
| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | App opens in airplane mode | Home screen, no "connect" screen | 01_offline_launch.png |
| 2 | Free tool offline with free uses left (Merge) | Result, no ad; Save has no ad step | 02_offline_merge_free_use.png |
| 3 | Counter and Premium tags on Tools | "1 of 2 free uses left", Premium on 8 tools | 03_tools_counter.png |
| 4 | Premium tool offline (Organise) | "You are offline … Premium tools are free with one short ad" sheet | 04_premium_offline_sheet.png |
| 5 | Premium tool online | Opt-in sheet → test rewarded ad → "Reward granted" → result | 05–07 |
| 6 | Same file again | Result without a second ad | (dump) |
| 7 | Premium use does not use a free use | Counter still "1 of 2" | (dump) |
| 8 | Last free use, then a new file | "Free uses used for this month" sheet once | 08_used_up_sheet.png |
| 9 | Continue | Processing screen (title, Cancel, user's files, step, progress), then test interstitial over it | 13_processing_1.png, 13_processing_2.png, 10_processing_interstitial.png |
| 10 | Close the ad | Result shown at once (5 s minimum already passed) | 11_result_after_ad.png |
| 11 | New file inside the 90 s cooldown | No second interstitial; tiny job finished before the banner loaded, so result at once (no ad on screen → no wait, as specified) | 12_processing_no_interstitial.png |
| 12 | Settings | "SnapSpec Pro" card first (Get Pro, Restore purchases), ads row updated | 14_settings_pro_card.png |
| 13 | Pro screen on a sideloaded build | "SnapSpec Pro can't be bought right now…" (Play Billing has no products for this install); Restore works without error | 15_pro_screen_emulator.png |
| 14 | Crashes | none in logcat | — |

## Not verified here (needs Play Console)
Buying each plan, prices from Play, acknowledgement, restore on a new install,
week-pass expiry, cancel/lapse and pending payments need the `snapspec_pro`
subscription (base plans `monthly`, `yearly`, prepaid `week-pass`) in Play Console,
an internal-testing build and a licence-tester account.
