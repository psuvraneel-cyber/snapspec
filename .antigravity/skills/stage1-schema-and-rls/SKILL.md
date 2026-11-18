---
name: stage1-schema-and-rls
description: Seeds and validates the 156 portal presets in Isar and verifies Supabase PostgreSQL DDL and RLS policies.
---
# Stage 1 Schema & Preset Seeding Skill
1. Validate `assets/presets/portal_specs_v1.json` has >= 150 unique `preset_id` entries covering Exams, Banking, University (MAKAUT/WBJEE), and Govt_ID.
2. Run `flutter test test/engine/shrink_engine_test.dart --plain-name "Stage 1"` via `dart_mcp_server`.
3. When connected to Supabase MCP, apply `supabase/migrations/001_initial_schema.sql` and verify RLS is enabled on all 5 tables.
