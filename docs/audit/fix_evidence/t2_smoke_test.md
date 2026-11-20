# Task 2/3 – release APK smoke test (20 Nov 2026)

APK: `flutter build apk --release --target-platform android-x64` (R8 on, no prod defines → Google test ad units).
Build log: `t2_release_build_final.txt` – "Built build\app\outputs\flutter-apk\app-release.apk (25.2MB)", 233.7 s.
`build/app/outputs/mapping/release/mapping.txt` exists (38,122,779 bytes); no `missing_rules.txt` generated.
Device: Android emulator `Antigravity_Test` (x86_64, 1080×2400, software GPU). The emulator crashed once
(exit 139) after its first boot and was restarted; the app was not involved (crash was in the emulator process).

| # | Step | Result | Evidence |
|---|---|---|---|
| 1 | Launch → boot screen → Home | PASS (`am start -W` TotalTime 3794 ms, one emulator run, not a benchmark) | screens_t2/01_launch.png |
| 2 | Open portal (IBPS PO) | PASS | screens_t2/02_portal.png |
| 3 | Studio → Gallery (system photo picker) → pick synthetic image | PASS | 03_studio.png, 04_picker.png, 05_studio_file.png |
| 4 | Fit → Result (200×230 px, 27.5 KB, 200 DPI, all checks green) | PASS | 06_result.png |
| 5 | Save → reward gate → rewarded **test** ad → "Reward granted" → saved to Gallery | PASS (`/sdcard/Pictures/ibps_po_photo_snapspec.jpg`, 28,160 bytes) | 07_reward_gate.png, 08_rewarded_ad.png, 09_ad_done.png |
| 6 | Share an image into the app (Files app → Share → SnapSpec) | PASS – "Which document is this?" picker with the shared file name | 11_share_intake.png |
| 7 | Settings → Privacy policy opens externally | PASS – hands off to Chrome (emulator Chrome stopped at its own first-run screen; not accepted) | 12_settings.png, 13_privacy_link.png |
| – | Inline adaptive banner (Home) | PASS – Google test banner shown | 14_banner_home.png |
| – | Interstitial on leaving Result | Not verified – capped (1 per 2 exports, 90 s); only one export was made |

Task 3 check: this APK has `FOREGROUND_SERVICE` removed; rewarded and banner test ads load (steps 5 and banner row).

Notes:
- An `adb shell am start -a SEND` intent with a MediaStore URI reached the app but delivered no file
  (the shell can't grant read access to MediaStore items); a real share from the Files app works (step 6).
- The emulator also has an older package `com.suvraneel.document_shrinking` installed (pre-rename build);
  it appears as a second "SnapSpec" entry in the share sheet. Only on this emulator; not in the app.
- This APK was built before the preset verification commit, so the spec card still showed
  "not yet checked" for IBPS.
