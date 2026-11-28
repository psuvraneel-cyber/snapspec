# 3 free uses a month and a 5 s banner wait (2026-11-29)

Owner's changes:
- The monthly allowance of ad-free uses is now **3**, down from 10.
- When no full-screen ad can play (90 s cooldown, or none available) but ads are working, the processing screen now **waits up to 5 s for the banner**. If the banner appears, the screen stays until 5 s have passed since it opened. If no banner arrives within 5 s, the result is shown without an ad. With no ad service at all, there is still no wait.

## Automated checks
- `flutter analyze`: no issues.
- `flutter test`: 342 passed, 2 skipped (benchmark). There are three new timing tests in `test/monetization/monetization_test.dart`:
  - waits up to 5 s for the banner;
  - when the banner arrives during the wait, the result waits until 5 s are up;
  - cancelling during the wait shows no result.

## Emulator (release APK, test ads, default limit of 3)

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Tools counter on a fresh install | "3 of 3 free uses left this month" | (dump) |
| 2 | Three merges of different files | Counter goes 2 of 3, 1 of 3, then "used" | (dump) |
| 3 | 4th file | Note: "You have used your 3 free uses this month…" | 01_used_up_sheet_3.png |
| 4 | Continue | Test interstitial, then the result | 02_interstitial.png |
| 5 | 5th file within 90 s (no interstitial) | Processing screen waits; test banner appears at the bottom; result follows | 03_wait_4.png |
| 6 | Crashes | None in logcat | — |
