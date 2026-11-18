---
name: stage3-stitch-ui-generator
description: Guides Google Stitch MCP screen generation and binds the 5 Material 3 screens to Riverpod providers.
---
# Stage 3 Google Stitch MCP Screen Builder Skill
1. Ensure all 5 screens exist under `lib/features/`:
   - `home_search/home_search_screen.dart`
   - `combo_pack/combo_pack_screen.dart`
   - `studio_editor/studio_editor_screen.dart`
   - `verification_report/verification_report_screen.dart`
   - `vault_history/vault_history_screen.dart`
2. Never place any `BannerAd` or `InterstitialAd` widget inside `StudioEditorScreen`.
3. Wrap every interactive icon or chip in a minimum `48x48 dp` hitbox with explicit `Semantics`.
