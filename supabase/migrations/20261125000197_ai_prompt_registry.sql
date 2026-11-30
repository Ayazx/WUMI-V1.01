-- P-10 — provider-independent, versioned AI prompt registry + execution-record foundation.
--
-- Milestone: an auditable registry and execution-record shape WITHOUT external AI calls.
-- No Anthropic/OpenAI/Gemini requests, no provider credentials, no real-patient routing.
-- Existing work (Wumi, HIVE) untouched. Local development Supabase target only (audited).

CREATE TABLE IF NOT EXISTS public.ai_prompt_definitions (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  prompt_key             text NOT NULL,
  version                int  NOT NULL CHECK (version >= 1),
  status                 text NOT NULL DEFAULT 'draft'
                           CHECK (status IN ('draft','published','retired')),
  name                   text NOT NULL DEFAULT '',
  purpose                text NOT NULL DEFAULT '',
  category               text NOT NULL DEFAULT 'other'
                           CHECK (category IN ('scribe','summarisation','document_extraction',
                                               'prescription_parsing','clinical_guardrails',
                                               'operations','other')),
  system_prompt          text NOT NULL DEFAULT '',
  instruction            text NOT NULL DEFAULT '',
  input_schema           jsonb NOT NULL DEFAULT '{}'::jsonb,
  expected_output_schema jsonb NOT NULL DEFAULT '{}'::jsonb,
  variables              jsonb NOT NULL DEFAULT '[]'::jsonb,
  published_at           timestamptz,
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  UNIQUE (prompt_key, version),
  CONSTRAINT ai_prompts_key_nonblank CHECK (trim(prompt_key) <> '')
);

CREATE INDEX IF NOT EXISTS ai_prompts_status_key ON public.ai_prompt_definitions (status, prompt_key, version);
CREATE INDEX IF NOT EXISTS ai_prompts_category ON public.ai_prompt_definitions (category);

-- Version history for audit/reproducibility. Append-only in practice.
CREATE TABLE IF NOT EXISTS public.ai_prompt_versions (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  prompt_key        text NOT NULL,
  version           int NOT NULL CHECK (version >= 1),
  payload           jsonb NOT NULL,
  created_at        timestamptz NOT NULL DEFAULT now(),
  recorded_by       text
);

CREATE TABLE IF NOT EXISTS public.ai_executions (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  execution_key         text, -- client/vendor-supplied unique, optional
  payload_fingerprint   text,
  prompt_key            text NOT NULL,
  prompt_version        int NOT NULL,
  workflow_id           text NOT NULL,
  input_schema_version  text,
  output_schema_version text,
  status                text NOT NULL DEFAULT 'pending'
                          CHECK (status IN ('pending','accepted','rejected','error','estimated')),
  model                 text,
  tokens_in             int,
  tokens_out            int,
  cost_usd              numeric(12,6),
  estimated             boolean NOT NULL DEFAULT false, -- true only when caller or DB estimate is used
  retry_count           int NOT NULL DEFAULT 0,
  error_classification  text,
  trace_ids             uuid[] NOT NULL DEFAULT '{}'::uuid[],
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  UNIQUE (execution_key),
  FOREIGN KEY (prompt_key, prompt_version) REFERENCES public.ai_prompt_definitions (prompt_key, version)
);

CREATE INDEX IF NOT EXISTS ai_executions_status_at ON public.ai_executions (status, created_at DESC);
ALTER TABLE public.ai_executions ALTER COLUMN execution_key DROP NOT NULL;
ALTER TABLE public.ai_executions ADD COLUMN IF NOT EXISTS payload_fingerprint text;
ALTER TABLE public.ai_prompt_definitions ADD COLUMN IF NOT EXISTS published_at timestamptz;
ALTER TABLE public.ai_prompt_definitions ALTER COLUMN category SET DEFAULT 'other';
ALTER TABLE public.ai_prompt_definitions ALTER COLUMN updated_at SET DEFAULT now();
ALTER TABLE public.ai_executions ALTER COLUMN updated_at SET DEFAULT now();

-- ── RLS/grants: RPC-only writes (R-02); SELECT gated by permission. ──
REVOKE ALL ON TABLE public.ai_prompt_definitions FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.ai_prompt_versions FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.ai_executions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.ai_prompt_definitions TO authenticated;
GRANT SELECT ON TABLE public.ai_prompt_versions TO authenticated;
GRANT SELECT ON TABLE public.ai_executions TO authenticated;

-- ---------------------------------------------------------------------------
-- Permission bootstrap (local/product roles only; reversible by migration revert).
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  INSERT INTO authz.permissions (permission)
  VALUES ('ai.manage_prompts') ON CONFLICT DO NOTHING;
  INSERT INTO authz.permissions (permission)
  VALUES ('ai.record_execution') ON CONFLICT DO NOTHING;
EXCEPTION WHEN OTHERS THEN RAISE;
END $$;

DO $$
BEGIN
  INSERT INTO authz.role_permissions (role, permission) VALUES ('clinic_admin','ai.manage_prompts') ON CONFLICT DO NOTHING;
  INSERT INTO authz.role_permissions (role, permission) VALUES ('clinic_admin','ai.record_execution') ON CONFLICT DO NOTHING;
  INSERT INTO authz.role_permissions (role, permission) VALUES ('hospital_admin','ai.manage_prompts') ON CONFLICT DO NOTHING;
  INSERT INTO authz.role_permissions (role, permission) VALUES ('hospital_admin','ai.record_execution') ON CONFLICT DO NOTHING;
  INSERT INTO authz.role_permissions (role, permission) VALUES ('doctor','ai.manage_prompts') ON CONFLICT DO NOTHING;
  INSERT INTO authz.role_permissions (role, permission) VALUES ('doctor','ai.record_execution') ON CONFLICT DO NOTHING;
END $$;

ALTER TABLE public.ai_prompt_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_prompt_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_executions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS ai_prompts_select ON public.ai_prompt_definitions;
CREATE POLICY ai_prompts_select ON public.ai_prompt_definitions FOR SELECT TO authenticated
  USING (authz.has_permission('ai.manage_prompts'));
DROP POLICY IF EXISTS ai_prompts_update ON public.ai_prompt_definitions;
DROP POLICY IF EXISTS ai_versions_select ON public.ai_prompt_versions;
CREATE POLICY ai_versions_select ON public.ai_prompt_versions FOR SELECT TO authenticated
  USING (authz.has_permission('ai.manage_prompts'));
DROP POLICY IF EXISTS ai_executions_select ON public.ai_executions;
CREATE POLICY ai_executions_select ON public.ai_executions FOR SELECT TO authenticated
  USING (authz.has_permission('ai.manage_prompts'));
DROP POLICY IF EXISTS ai_executions_insert ON public.ai_executions;
DROP POLICY IF EXISTS ai_executions_update ON public.ai_executions;

-- ── Audit triggers (R-03) ──
DROP TRIGGER IF EXISTS ai_prompt_definitions_audit ON public.ai_prompt_definitions;
CREATE TRIGGER ai_prompt_definitions_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.ai_prompt_definitions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS ai_prompt_versions_audit ON public.ai_prompt_versions;
CREATE TRIGGER ai_prompt_versions_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.ai_prompt_versions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS ai_executions_audit ON public.ai_executions;
CREATE TRIGGER ai_executions_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.ai_executions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- Drop prior parameter signatures if present so no unrevoked overloads remain.
DROP FUNCTION IF EXISTS public.api_ai_prompt_define(text,text,text,text,text,text,jsonb,jsonb,jsonb);
DROP FUNCTION IF EXISTS public.api_ai_prompt_publish(text,int);
DROP FUNCTION IF EXISTS public.api_ai_prompt_retire(text,int);
DROP FUNCTION IF EXISTS public.api_ai_prompt_resolve(text,int);
DROP FUNCTION IF EXISTS public.api_ai_prompt_history(text);
DROP FUNCTION IF EXISTS public.api_ai_execution_record(text,int,text,text,text,text,text,int,int,numeric,boolean,int,text,text,uuid[]);

-- ---------------------------------------------------------------------------
-- Core RPCs (provider-independent). All mutations audited via authz.audit_row().
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_ai_prompt_define(
  p_prompt_key             text,
  p_name                   text DEFAULT '',
  p_purpose                text DEFAULT '',
  p_category               text DEFAULT 'other',
  p_system_prompt          text DEFAULT '',
  p_instruction            text DEFAULT '',
  p_input_schema           jsonb DEFAULT '{}'::jsonb,
  p_expected_output_schema jsonb DEFAULT '{}'::jsonb,
  p_variables              jsonb DEFAULT '[]'::jsonb,
  p_organization_id        uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_org_count int;
  v_version int;
  v_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.manage_prompts', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_prompt_key IS NULL OR trim(p_prompt_key) = '' THEN
    RAISE EXCEPTION 'invalid_prompt_key' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.ai_prompt_definitions
    (prompt_key,version,name,purpose,category,system_prompt,instruction,input_schema,expected_output_schema,variables)
  VALUES (p_prompt_key, 1, p_name, p_purpose, p_category, p_system_prompt, p_instruction,
          COALESCE(p_input_schema,'{}'::jsonb), COALESCE(p_expected_output_schema,'{}'::jsonb),
          COALESCE(p_variables,'[]'::jsonb))
  ON CONFLICT (prompt_key, version) DO NOTHING RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    SELECT max(version)+1 INTO v_version FROM public.ai_prompt_definitions WHERE prompt_key=p_prompt_key;
    INSERT INTO public.ai_prompt_definitions
      (prompt_key,version,name,purpose,category,system_prompt,instruction,input_schema,expected_output_schema,variables)
    VALUES (p_prompt_key, coalesce(v_version,1), p_name, p_purpose, p_category, p_system_prompt, p_instruction,
            COALESCE(p_input_schema,'{}'::jsonb), COALESCE(p_expected_output_schema,'{}'::jsonb),
            COALESCE(p_variables,'[]'::jsonb))
    RETURNING id, version INTO v_id, v_version;
  ELSE
    v_version := 1;
  END IF;

  INSERT INTO public.ai_prompt_versions (prompt_key,version,payload,recorded_by)
  VALUES (p_prompt_key, v_version,
          jsonb_build_object('name',p_name,'category',p_category,'system_prompt',p_system_prompt,
                             'instruction',p_instruction,'input_schema',p_input_schema,
                             'expected_output_schema',p_expected_output_schema,'variables',p_variables),
          v_uid::text);

  RETURN jsonb_build_object('prompt_key',p_prompt_key,'version',v_version,'ok',true);
END $$;

CREATE OR REPLACE FUNCTION public.api_ai_prompt_publish(
  p_prompt_key      text,
  p_version         int,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_org_count int;
  v_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.manage_prompts', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.ai_prompt_definitions
     SET status='published', published_at=now(), updated_at=now()
   WHERE prompt_key=p_prompt_key AND version=p_version
     AND status='draft'
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    RAISE EXCEPTION 'prompt_not_found_or_already_published' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object('prompt_key',p_prompt_key,'version',p_version,'status','published','ok',true);
END $$;

CREATE OR REPLACE FUNCTION public.api_ai_prompt_retire(
  p_prompt_key      text,
  p_version         int,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_org_count int;
  v_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.manage_prompts', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.ai_prompt_definitions
     SET status='retired', updated_at=now()
   WHERE prompt_key=p_prompt_key AND version=p_version AND status<>'retired'
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    RAISE EXCEPTION 'prompt_not_found_or_already_retired' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object('prompt_key',p_prompt_key,'version',p_version,'status','retired','ok',true);
END $$;

CREATE OR REPLACE FUNCTION public.api_ai_prompt_resolve(
  p_prompt_key      text,
  p_version_hint    int DEFAULT NULL,
  p_organization_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_org_count int;
  v_row public.ai_prompt_definitions%ROWTYPE;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.manage_prompts', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('ai_prompt_read', 600, 3600);

  IF p_version_hint IS NULL THEN
    SELECT * INTO v_row FROM public.ai_prompt_definitions
     WHERE prompt_key=p_prompt_key AND status='published' ORDER BY version DESC LIMIT 1;
  ELSE
    SELECT * INTO v_row FROM public.ai_prompt_definitions
     WHERE prompt_key=p_prompt_key AND version=p_version_hint AND status='published';
  END IF;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'prompt_not_found' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object('id',v_row.id,'prompt_key',v_row.prompt_key,'version',v_row.version,
                            'status',v_row.status,'name',v_row.name,'purpose',v_row.purpose,
                            'category',v_row.category,'system_prompt',v_row.system_prompt,
                            'instruction',v_row.instruction,'input_schema',v_row.input_schema,
                            'expected_output_schema',v_row.expected_output_schema,'variables',v_row.variables);
END $$;

CREATE OR REPLACE FUNCTION public.api_ai_prompt_history(
  p_prompt_key      text,
  p_organization_id uuid DEFAULT NULL
)
RETURNS TABLE(id uuid, prompt_key text, version int, status text, name text, created_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_org_count int;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.manage_prompts', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('ai_prompt_read', 600, 3600);

  RETURN QUERY SELECT d.id,d.prompt_key,d.version,d.status,d.name,d.created_at
           FROM public.ai_prompt_definitions d WHERE d.prompt_key=p_prompt_key ORDER BY d.version;
END $$;

CREATE OR REPLACE FUNCTION public.api_ai_execution_record(
  p_prompt_key            text,
  p_prompt_version        int,
  p_workflow_id           text,
  p_input_schema_version  text DEFAULT NULL,
  p_output_schema_version text DEFAULT NULL,
  p_status                text DEFAULT 'accepted',
  p_model                 text DEFAULT NULL,
  p_tokens_in             int DEFAULT NULL,
  p_tokens_out            int DEFAULT NULL,
  p_cost_usd              numeric DEFAULT NULL,
  p_estimated             boolean DEFAULT false,
  p_retry_count           int DEFAULT 0,
  p_error_classification  text DEFAULT NULL,
  p_execution_key         text DEFAULT NULL,
  p_traces                uuid[] DEFAULT '{}'::uuid[],
  p_organization_id       uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE
  v_uid         uuid;
  v_org         uuid;
  v_org_count   int;
  v_id          uuid;
  v_row         public.ai_executions%ROWTYPE;
  v_fingerprint text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('ai.record_execution', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.ai_prompt_definitions
     WHERE prompt_key=p_prompt_key AND version=p_prompt_version AND status='published'
  ) THEN
    RAISE EXCEPTION 'prompt_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF p_estimated AND p_model IS NOT NULL THEN
    RAISE EXCEPTION 'estimated_records_must_not_claim_a_model' USING ERRCODE = 'P0001';
  END IF;

  IF p_tokens_in IS NOT NULL AND p_tokens_out IS NOT NULL AND p_cost_usd IS NULL AND NOT p_estimated THEN
    RAISE EXCEPTION 'quantitative_usage_requires_estimated_flag_or_provider_values' USING ERRCODE = 'P0001';
  END IF;

  v_fingerprint := encode(extensions.digest(concat_ws('|',
    p_prompt_key,
    p_prompt_version::text,
    coalesce(p_workflow_id,''),
    coalesce(p_input_schema_version,''),
    coalesce(p_output_schema_version,''),
    coalesce(p_status,''),
    coalesce(p_model,''),
    coalesce(p_tokens_in::text,''),
    coalesce(p_tokens_out::text,''),
    coalesce(p_cost_usd::text,''),
    p_estimated::text,
    coalesce(p_error_classification,'')
  ), 'sha256'), 'hex');

  INSERT INTO public.ai_executions
    (execution_key,payload_fingerprint,prompt_key,prompt_version,workflow_id,input_schema_version,output_schema_version,status,
     model,tokens_in,tokens_out,cost_usd,estimated,retry_count,error_classification,trace_ids)
  VALUES (p_execution_key,v_fingerprint,p_prompt_key,p_prompt_version,p_workflow_id,p_input_schema_version,
          p_output_schema_version,p_status,p_model,p_tokens_in,p_tokens_out,p_cost_usd,
          p_estimated,p_retry_count,p_error_classification,coalesce(p_traces,'{}'::uuid[]))
  ON CONFLICT (execution_key) DO NOTHING RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    SELECT * INTO v_row FROM public.ai_executions
     WHERE execution_key = p_execution_key FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'execution_record_failed' USING ERRCODE = 'P0001';
    END IF;
    IF v_row.payload_fingerprint IS DISTINCT FROM v_fingerprint THEN
      RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
    END IF;
    UPDATE public.ai_executions SET retry_count = retry_count + 1, updated_at=now()
     WHERE id = v_row.id RETURNING id INTO v_id;
  END IF;

  SELECT * INTO v_row FROM public.ai_executions WHERE id=v_id;
  RETURN jsonb_build_object('execution_id',v_row.id,'prompt_key',v_row.prompt_key,'version',v_row.prompt_version,
                            'status',v_row.status,'created_at',v_row.created_at);
END $$;

REVOKE ALL ON FUNCTION public.api_ai_prompt_define(text,text,text,text,text,text,jsonb,jsonb,jsonb,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_ai_prompt_publish(text,int,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_ai_prompt_retire(text,int,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_ai_prompt_resolve(text,int,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_ai_prompt_history(text,uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_ai_execution_record(text,int,text,text,text,text,text,int,int,numeric,boolean,int,text,text,uuid[],uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.api_ai_prompt_define(text,text,text,text,text,text,jsonb,jsonb,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_ai_prompt_publish(text,int,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_ai_prompt_retire(text,int,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_ai_prompt_resolve(text,int,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_ai_prompt_history(text,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_ai_execution_record(text,int,text,text,text,text,text,int,int,numeric,boolean,int,text,text,uuid[],uuid) TO authenticated;
