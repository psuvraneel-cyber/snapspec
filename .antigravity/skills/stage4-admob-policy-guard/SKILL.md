---
name: stage4-admob-policy-guard
description: Audits AdMob unit IDs, editor screen ad exclusion, frequency caps, and the 4,000 ms offline fallback.
---
# Stage 4 AdMob Policy & Non-Blocking Fallback Skill
1. Verify `AdMobController` uses official Google Test Ad Unit IDs whenever `ENV != 'prod'`.
2. Verify `runRewardedGateWithFallback` enforces a `4,000 ms` timeout that grants the user's export when offline or on `ERROR_CODE_NO_FILL`.
3. Run `flutter test test/engine/shrink_engine_test.dart --plain-name "Stage 4"`.
