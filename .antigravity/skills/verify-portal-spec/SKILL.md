---
name: verify-portal-spec
description: Verifies that a shrunk JPEG or PDF output file strictly satisfies target KB bounds, exact pixel dimensions, and JFIF binary DPI headers.
---
# Stage 2 Portal Spec & Binary Header Verification Skill
1. Run `flutter test test/engine/shrink_engine_test.dart --plain-name "Stage 2"`.
2. Assert output byte length `L` satisfies `minKb * 1024 <= L <= maxKb * 1024`.
3. Assert JFIF APP0 header bytes `13..17` equal `[0x01, dpi >> 8, dpi & 0xFF, dpi >> 8, dpi & 0xFF]`.
4. Confirm `img.decodeJpg(outputBytes)` returns a valid image of `targetWidth x targetHeight`.
