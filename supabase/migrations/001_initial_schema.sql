-- Supabase Migration 001: Document Shrinking Schema & RLS Policies
CREATE TABLE IF NOT EXISTS public.portal_presets (
  preset_id TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  portal_name TEXT NOT NULL,
  slot_name TEXT NOT NULL,
  doc_format TEXT NOT NULL,
  target_width_px INT,
  target_height_px INT,
  target_dpi INT NOT NULL DEFAULT 200,
  min_size_kb INT NOT NULL,
  max_size_kb INT NOT NULL,
  requires_name_dop_slate BOOLEAN NOT NULL DEFAULT FALSE,
  requires_white_bg_clean BOOLEAN NOT NULL DEFAULT FALSE,
  version_number INT NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.documents (
  document_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  source_mime_type TEXT NOT NULL,
  original_local_uri TEXT NOT NULL,
  original_size_bytes INT NOT NULL,
  original_width_px INT,
  original_height_px INT,
  original_dpi INT,
  sha256_checksum TEXT NOT NULL,
  is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.document_versions (
  version_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id UUID NOT NULL REFERENCES public.documents(document_id) ON DELETE CASCADE,
  preset_id TEXT REFERENCES public.portal_presets(preset_id),
  version_number INT NOT NULL,
  output_local_uri TEXT NOT NULL,
  output_mime_type TEXT NOT NULL,
  output_size_bytes INT NOT NULL,
  target_min_kb INT NOT NULL,
  target_max_kb INT NOT NULL,
  output_width_px INT,
  output_height_px INT,
  output_dpi INT NOT NULL,
  jpeg_quality_applied INT,
  padding_bytes_added INT NOT NULL DEFAULT 0,
  slate_text_applied TEXT,
  white_bg_filter_applied BOOLEAN NOT NULL DEFAULT FALSE,
  compliance_status TEXT NOT NULL,
  processing_duration_ms INT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.user_preferences (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  locale_code TEXT NOT NULL DEFAULT 'en',
  default_candidate_name TEXT,
  default_dpi INT NOT NULL DEFAULT 200,
  high_contrast_mode BOOLEAN NOT NULL DEFAULT FALSE,
  preserve_exif_metadata BOOLEAN NOT NULL DEFAULT FALSE,
  rewarded_ad_free_until TIMESTAMPTZ,
  completed_exports_count INT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.audit_logs (
  log_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL,
  user_id UUID,
  event_type TEXT NOT NULL,
  stage_name TEXT NOT NULL,
  preset_id TEXT,
  input_size_bytes INT,
  output_size_bytes INT,
  latency_ms INT,
  error_code TEXT,
  device_sdk_int INT,
  app_version TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.portal_presets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public read access to portal_presets"
  ON public.portal_presets FOR SELECT USING (true);

CREATE POLICY "Tenant isolation for documents"
  ON public.documents FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Tenant isolation for document_versions"
  ON public.document_versions FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM public.documents d
      WHERE d.document_id = document_versions.document_id
      AND d.user_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.documents d
      WHERE d.document_id = document_versions.document_id
      AND d.user_id = auth.uid()
    )
  );

CREATE POLICY "Tenant isolation for user_preferences"
  ON public.user_preferences FOR ALL
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Append-only audit_logs for clients"
  ON public.audit_logs FOR INSERT WITH CHECK (true);

CREATE POLICY "User can read own audit logs"
  ON public.audit_logs FOR SELECT USING (auth.uid() = user_id);
