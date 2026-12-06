-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
CREATE TABLE IF NOT EXISTS authz.feature_flags (
  id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  key         text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{2,62}$'),
  enabled     boolean NOT NULL DEFAULT false,
  description text NOT NULL CHECK (length(btrim(description)) BETWEEN 5 AND 300),
  updated_by  uuid REFERENCES auth.users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.feature_flags ADD COLUMN IF NOT EXISTS id uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE;
ALTER TABLE authz.feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.feature_flags FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.feature_flags FROM PUBLIC, anon, authenticated;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'feature_flags_audit') THEN
    CREATE TRIGGER feature_flags_audit AFTER INSERT OR UPDATE OR DELETE ON authz.feature_flags
      FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
  END IF;
END $$;

CREATE OR REPLACE FUNCTION authz.feature_enabled(p_key text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE((SELECT f.enabled FROM authz.feature_flags f WHERE f.key = p_key), false);
$$;
REVOKE ALL ON FUNCTION authz.feature_enabled(text) FROM PUBLIC, anon, authenticated;

-- Rate limit usable by anon callers (authz.rate_limit raises not_authenticated when auth.uid() is NULL).
CREATE TABLE IF NOT EXISTS authz.public_rate_limit_counters (
  actor_key     text NOT NULL,           -- 'uid:<uuid>' or 'anon:<sha256 hex of client key>' or 'anon:*'
  bucket        text NOT NULL,
  window_start  timestamptz NOT NULL,
  attempt_count integer NOT NULL DEFAULT 0,
  PRIMARY KEY (actor_key, bucket, window_start)
);
ALTER TABLE authz.public_rate_limit_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.public_rate_limit_counters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.public_rate_limit_counters FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.rate_limit_public(
  p_bucket text, p_client_key text, p_limit integer, p_window_seconds integer, p_anon_global_limit integer
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_window timestamptz := to_timestamp(floor(extract(epoch FROM now()) / p_window_seconds) * p_window_seconds);
  v_key text;
  v_count integer;
BEGIN
  IF v_uid IS NOT NULL THEN
    v_key := 'uid:' || v_uid::text;
  ELSE
    -- shortcut: the client key is caller-supplied (the Next.js server passes a hashed IP); a caller who rotates it
    -- is still bounded by the anon-global ceiling below. Upgrade to an edge limiter if abuse appears.
    v_key := 'anon:' || encode(extensions.digest(COALESCE(NULLIF(btrim(p_client_key), ''), 'none'), 'sha256'), 'hex');
    INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
    VALUES ('anon:*', p_bucket, v_window, 1)
    ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
    RETURNING attempt_count INTO v_count;
    IF v_count > p_anon_global_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
  END IF;
  INSERT INTO authz.public_rate_limit_counters AS c (actor_key, bucket, window_start, attempt_count)
  VALUES (v_key, p_bucket, v_window, 1)
  ON CONFLICT (actor_key, bucket, window_start) DO UPDATE SET attempt_count = c.attempt_count + 1
  RETURNING attempt_count INTO v_count;
  IF v_count > p_limit THEN RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.rate_limit_public(text, text, integer, integer, integer) FROM PUBLIC, anon, authenticated;
-- ── end wave-13 prelude v1 ──


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 262 (Wave 13 · Track 2) — patient health-history intake and clinician reconciliation.
--
-- WHAT THIS ADDS
--   * Six patient-reported fact tables (FHIR-shaped, asserter-discriminated): medication_statements,
--     procedures (surgeries, procedures and hospital stays), family_member_history,
--     social_history_entries, reproductive_history_entries, patient_access_needs.
--   * patient_immunizations gains asserter / verification_status / date_precision so a patient can
--     report a vaccine; facility_id, recorded_by and administered_on may be NULL only on patient rows.
--   * allergy_intolerances, conditions and patient_immunizations gain derived_from_reported_id and
--     reviewed_by / reviewed_at so a clinician confirmation keeps provenance.
--   * authz.patient_intake_progress (per-section status, version and enumerated section answers),
--     public.patient_intake_submissions, authz.intake_requests (idempotency ledger).
--   * Nine RPCs, frozen in WAVE13-CONTRACTS.md §3.2.
--
-- RULES THIS FILE HOLDS (H-2, H-4, H-5)
--   * Every fact a patient, proxy or receptionist enters through the intake is asserter='patient' and
--     verification_status='unconfirmed'. A clinician confirmation creates a NEW asserter='practitioner'
--     row linked by derived_from_reported_id; the patient's own clinical fields are never edited.
--   * The new tables have no client write grant at all: writes go only through the RPCs, which
--     validate the payload against authz.intake_section_schema() (the web validator is tested
--     against the same JSON). Clients may SELECT their own rows (self or active proxy).
--   * No clinical code is invented. Checklist answers (for example "diabetes") are stored uncoded
--     with a UI item key in fhir_extensions and flagged for clinician coding. A code is stored only
--     when the patient picked it from public.codes (composite FK). social_history_entries.loinc_code
--     stays NULL: Track 0 could not verify the candidate LOINC codes on loinc.org (RESEARCH Q3).
--   * Sensitive answers (women's health, mental health) are added to the patient's Vault when the
--     patient has a Vault PIN and did not opt out; without a PIN they cannot be vaulted (the patient
--     would lose access to their own answers), and the UI says so.
--   * The T1 onboarding table is read only when present (to_regclass guard), so this migration does
--     not depend on any other wave-13 migration.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) Columns on existing patient-assertable tables
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.allergy_intolerances
  ADD COLUMN IF NOT EXISTS derived_from_reported_id uuid REFERENCES public.allergy_intolerances(id),
  ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;
ALTER TABLE public.conditions
  ADD COLUMN IF NOT EXISTS derived_from_reported_id uuid REFERENCES public.conditions(id),
  ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;

ALTER TABLE public.patient_immunizations
  ADD COLUMN IF NOT EXISTS asserter text NOT NULL DEFAULT 'practitioner',
  ADD COLUMN IF NOT EXISTS verification_status text NOT NULL DEFAULT 'confirmed',
  ADD COLUMN IF NOT EXISTS date_precision text NOT NULL DEFAULT 'day',
  ADD COLUMN IF NOT EXISTS derived_from_reported_id uuid REFERENCES public.patient_immunizations(id),
  ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;
ALTER TABLE public.patient_immunizations
  ALTER COLUMN facility_id DROP NOT NULL,
  ALTER COLUMN recorded_by DROP NOT NULL,
  ALTER COLUMN administered_on DROP NOT NULL;
DO $$ BEGIN
  ALTER TABLE public.patient_immunizations
    ADD CONSTRAINT patient_immunizations_asserter_chk CHECK (asserter IN ('patient', 'practitioner')),
    ADD CONSTRAINT patient_immunizations_verification_chk
      CHECK (verification_status IN ('unconfirmed', 'confirmed', 'refuted', 'entered-in-error')),
    ADD CONSTRAINT patient_immunizations_date_precision_chk CHECK (date_precision IN ('day', 'year', 'unknown')),
    -- Clinic rows keep every column the clinician path always required.
    ADD CONSTRAINT patient_immunizations_practitioner_complete_chk CHECK (
      asserter = 'patient'
      OR (facility_id IS NOT NULL AND recorded_by IS NOT NULL AND administered_on IS NOT NULL)
    ),
    ADD CONSTRAINT patient_immunizations_unknown_date_chk CHECK (
      administered_on IS NOT NULL OR (asserter = 'patient' AND date_precision = 'unknown')
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS patient_immunizations_reported_idx
  ON public.patient_immunizations (patient_id) WHERE asserter = 'patient';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) New patient-reported fact tables. Common shape: patient_id, asserter, verification_status,
--     recorded_by, derived_from_reported_id, reviewed_by/at, encrypted note, version, timestamps.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.medication_statements (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  code_system              text,
  code_code                text,
  display_name             text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 200),
  strength                 text CHECK (strength IS NULL OR length(strength) <= 60),
  frequency                text NOT NULL CHECK (frequency IN ('once_daily','twice_daily','three_times_daily',
                             'four_times_daily','as_needed','weekly','other','unknown')),
  started_year             integer CHECK (started_year IS NULL OR started_year BETWEEN 1900 AND 2100),
  prescribed_by            text CHECK (prescribed_by IS NULL OR prescribed_by IN ('doctor','pharmacist','self','unknown')),
  adherence                text CHECK (adherence IS NULL OR adherence IN ('every_dose','most_doses','often_miss','stopped','unknown')),
  status                   text NOT NULL DEFAULT 'active' CHECK (status IN ('active','stopped')),
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.medication_statements(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  fhir_extensions          jsonb,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT medication_statements_code_fk FOREIGN KEY (code_system, code_code) REFERENCES public.codes (system, code),
  CONSTRAINT medication_statements_code_pair_chk CHECK ((code_system IS NULL) = (code_code IS NULL))
);

CREATE TABLE IF NOT EXISTS public.procedures (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  category                 text NOT NULL CHECK (category IN ('surgery','procedure','hospital_admission')),
  code_system              text,
  code_code                text,
  display_name             text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 200),
  performed_year           integer CHECK (performed_year IS NULL OR performed_year BETWEEN 1900 AND 2100),
  facility_name            text CHECK (facility_name IS NULL OR length(facility_name) <= 120),
  complications            text CHECK (complications IS NULL OR complications IN ('none','yes','unknown')),
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.procedures(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  fhir_extensions          jsonb,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT procedures_code_fk FOREIGN KEY (code_system, code_code) REFERENCES public.codes (system, code),
  CONSTRAINT procedures_code_pair_chk CHECK ((code_system IS NULL) = (code_code IS NULL))
);

CREATE TABLE IF NOT EXISTS public.family_member_history (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  relationship             text NOT NULL CHECK (relationship IN ('mother','father','sister','brother','son','daughter',
                             'grandparent','aunt_uncle','cousin','other')),
  condition_key            text,
  code_system              text,
  code_code                text,
  display_name             text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 200),
  onset_age                integer CHECK (onset_age IS NULL OR onset_age BETWEEN 0 AND 120),
  deceased                 text CHECK (deceased IS NULL OR deceased IN ('yes','no','unknown')),
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.family_member_history(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT family_member_history_code_fk FOREIGN KEY (code_system, code_code) REFERENCES public.codes (system, code),
  CONSTRAINT family_member_history_code_pair_chk CHECK ((code_system IS NULL) = (code_code IS NULL))
);

CREATE TABLE IF NOT EXISTS public.social_history_entries (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  item_key                 text NOT NULL CHECK (item_key IN ('tobacco_smoked','smokeless_tobacco','shisha','alcohol',
                             'physical_activity','diet_pattern','sleep','occupation')),
  answer                   text NOT NULL CHECK (answer IN ('current','former','never','unknown','prefer_not_to_say')),
  detail                   jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(detail) = 'object'),
  loinc_code               text,   -- NULL until a code is verified on loinc.org (RESEARCH Q3); never invented
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.social_history_entries(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS social_history_entries_patient_item_uq
  ON public.social_history_entries (patient_id, item_key) WHERE asserter = 'patient' AND verification_status = 'unconfirmed';

CREATE TABLE IF NOT EXISTS public.reproductive_history_entries (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  item_key                 text NOT NULL CHECK (item_key IN ('pregnancy_status','lmp','gravida','para','contraception','menopause')),
  answer_status            text NOT NULL CHECK (answer_status IN ('answered','unknown','prefer_not_to_say')),
  value_code               text CHECK (value_code IS NULL OR length(value_code) <= 40),
  value_int                integer CHECK (value_int IS NULL OR value_int BETWEEN 0 AND 30),
  value_date               date,
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.reproductive_history_entries(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS reproductive_history_entries_patient_item_uq
  ON public.reproductive_history_entries (patient_id, item_key) WHERE asserter = 'patient' AND verification_status = 'unconfirmed';

CREATE TABLE IF NOT EXISTS public.patient_access_needs (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  need_type                text NOT NULL CHECK (need_type IN ('mobility','hearing','vision','cognitive','communication','other')),
  preferred_communication  text CHECK (preferred_communication IS NULL OR preferred_communication IN
                             ('spoken','written','sign_language','large_print','easy_read')),
  asserter                 text NOT NULL CHECK (asserter IN ('patient','practitioner')),
  verification_status      text NOT NULL DEFAULT 'unconfirmed'
                             CHECK (verification_status IN ('unconfirmed','confirmed','refuted','entered-in-error')),
  recorded_by              uuid REFERENCES auth.users(id),
  derived_from_reported_id uuid REFERENCES public.patient_access_needs(id),
  reviewed_by              uuid REFERENCES auth.users(id),
  reviewed_at              timestamptz,
  note_cipher              bytea,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS authz.patient_intake_progress (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id  uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  section     text NOT NULL CHECK (section IN ('about_you','emergency_contact','allergies','medications','conditions',
                'procedures','hospital_stays','family_history','lifestyle','womens_health','vaccinations',
                'access_needs','care_preferences','documents','review')),
  status      text NOT NULL DEFAULT 'not_started'
                CHECK (status IN ('not_started','in_progress','completed','skipped','declined')),
  answers     jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(answers) = 'object'),  -- schema-validated, enumerated
  version     integer NOT NULL DEFAULT 0,
  updated_by  uuid REFERENCES auth.users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (patient_id, section)
);

CREATE TABLE IF NOT EXISTS public.patient_intake_submissions (
  id                          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id                  uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  submitted_by                uuid NOT NULL REFERENCES auth.users(id),
  mode                        text NOT NULL CHECK (mode IN ('self','proxy','staff_assisted')),
  facility_id                 uuid REFERENCES public.facilities(id),   -- set for staff_assisted
  share_with_future_providers boolean NOT NULL DEFAULT true,
  submitted_at                timestamptz NOT NULL DEFAULT now(),
  section_summary             jsonb NOT NULL CHECK (jsonb_typeof(section_summary) = 'object'),  -- statuses and counts only
  version                     integer NOT NULL DEFAULT 1,
  created_at                  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS authz.intake_requests (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_uid   uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id  uuid NOT NULL,
  rpc         text NOT NULL,
  response    jsonb NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (actor_uid, request_id)
);

CREATE INDEX IF NOT EXISTS medication_statements_patient_idx ON public.medication_statements (patient_id);
CREATE INDEX IF NOT EXISTS medication_statements_derived_idx ON public.medication_statements (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS procedures_patient_idx ON public.procedures (patient_id, category);
CREATE INDEX IF NOT EXISTS procedures_derived_idx ON public.procedures (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS family_member_history_patient_idx ON public.family_member_history (patient_id);
CREATE INDEX IF NOT EXISTS family_member_history_derived_idx ON public.family_member_history (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS social_history_entries_derived_idx ON public.social_history_entries (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS reproductive_history_entries_derived_idx ON public.reproductive_history_entries (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS patient_access_needs_patient_idx ON public.patient_access_needs (patient_id);
CREATE INDEX IF NOT EXISTS patient_access_needs_derived_idx ON public.patient_access_needs (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS patient_intake_submissions_patient_idx ON public.patient_intake_submissions (patient_id, submitted_at DESC);
CREATE INDEX IF NOT EXISTS allergy_intolerances_derived_idx ON public.allergy_intolerances (derived_from_reported_id);
CREATE INDEX IF NOT EXISTS conditions_derived_idx ON public.conditions (derived_from_reported_id);

-- ── RLS: forced everywhere; clients read their own (or an active dependant's) rows, never write. ──
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['medication_statements','procedures','family_member_history','social_history_entries',
                           'reproductive_history_entries','patient_access_needs','patient_intake_submissions'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'p_' || t || '_select', t);
    EXECUTE format($p$CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (
        (SELECT authz.is_active((SELECT auth.uid())))
        AND ((SELECT authz.is_patient_self(patient_id)) OR (SELECT authz.is_patient_proxy(patient_id))
             OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true')
        AND NOT authz.is_vault_blocked(%L, id, patient_id))$p$,
      'p_' || t || '_select', t,
      CASE t WHEN 'reproductive_history_entries' THEN 'reproductive_history' ELSE t END);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', t || '_audit', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()',
      t || '_audit', t);
    IF t <> 'patient_intake_submissions' THEN   -- ciphertexts bound to their row (…0137)
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', 'trg_' || t || '_bind_note', t);
      EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE OF note_cipher ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher(''note_cipher'')',
        'trg_' || t || '_bind_note', t);
    END IF;
    EXECUTE format('DROP TRIGGER IF EXISTS rate_limit_write ON public.%I', t);
    EXECUTE format('CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write()', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['patient_intake_progress','intake_requests'] LOOP
    EXECUTE format('ALTER TABLE authz.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE authz.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON authz.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON authz.%I', t || '_audit', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()',
      t || '_audit', t);
  END LOOP;
END $$;

-- ── H-2 guard: only the reconcile RPC may change verification_status / reviewed_* on a patient-
--    reported row. Allergies and conditions keep their pre-existing patient self-write RLS, which
--    otherwise lets a patient mark their own row 'confirmed'. ─────────────────────────────────────
CREATE OR REPLACE FUNCTION authz.guard_reported_verification()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF OLD.asserter = 'patient'
     AND (NEW.verification_status IS DISTINCT FROM OLD.verification_status
          OR NEW.reviewed_by IS DISTINCT FROM OLD.reviewed_by
          OR NEW.reviewed_at IS DISTINCT FROM OLD.reviewed_at
          OR NEW.asserter IS DISTINCT FROM OLD.asserter)
     -- Only API callers are held: SECURITY DEFINER review RPCs run as their owner, as do migrations and fixtures.
     AND current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_reported_verification() FROM PUBLIC, anon, authenticated;
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['allergy_intolerances','conditions','patient_immunizations','medication_statements','procedures',
                           'family_member_history','social_history_entries','reproductive_history_entries','patient_access_needs'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS guard_reported_verification ON public.%I', t);
    EXECUTE format('CREATE TRIGGER guard_reported_verification BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.guard_reported_verification()', t);
  END LOOP;
END $$;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) Section schema and server-side validation. The JSON between the two $json$ quotes is the single
--     source of truth; WUMI-Platform's lib/health-history-schema.ts carries an identical copy and its
--     unit test fails if the two drift (it reads this file through WUMI_MIGRATIONS_DIR).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.intake_section_schema()
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = '' AS $schema$ SELECT $json$
{
  "about_you": {
    "answers": {
      "preferred_name": {
        "type": "text",
        "max": 80
      },
      "preferred_language": {
        "type": "enum",
        "values": [
          "urdu",
          "english",
          "punjabi",
          "sindhi",
          "pashto",
          "balochi",
          "saraiki",
          "other"
        ]
      },
      "city": {
        "type": "text",
        "max": 80
      },
      "marital_status": {
        "type": "enum",
        "values": [
          "single",
          "married",
          "divorced",
          "widowed",
          "prefer_not_to_say"
        ]
      }
    }
  },
  "emergency_contact": {
    "answers": {
      "none": {
        "type": "bool"
      },
      "name": {
        "type": "text",
        "min": 2,
        "max": 120
      },
      "phone": {
        "type": "phone"
      },
      "relation": {
        "type": "enum",
        "values": [
          "parent",
          "spouse",
          "sibling",
          "child",
          "friend",
          "other"
        ]
      }
    }
  },
  "allergies": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none_known",
          "unknown",
          "prefer_not_to_say"
        ]
      }
    },
    "items": {
      "max": 30,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "code_system": {
          "type": "text",
          "max": 200
        },
        "code_code": {
          "type": "text",
          "max": 64
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "category": {
          "type": "enum",
          "required": true,
          "values": [
            "medication",
            "food",
            "environment",
            "other"
          ]
        },
        "reaction": {
          "type": "enum",
          "values": [
            "rash",
            "swelling",
            "breathing_difficulty",
            "stomach_upset",
            "anaphylaxis",
            "other",
            "unknown"
          ]
        },
        "severity": {
          "type": "enum",
          "values": [
            "mild",
            "moderate",
            "severe",
            "unknown"
          ]
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "medications": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none",
          "unknown",
          "prefer_not_to_say"
        ]
      },
      "ramadan_fasting_intent": {
        "type": "enum",
        "values": [
          "yes",
          "no",
          "unsure"
        ]
      }
    },
    "items": {
      "max": 40,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "code_system": {
          "type": "text",
          "max": 200
        },
        "code_code": {
          "type": "text",
          "max": 64
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "strength": {
          "type": "text",
          "max": 60
        },
        "frequency": {
          "type": "enum",
          "required": true,
          "values": [
            "once_daily",
            "twice_daily",
            "three_times_daily",
            "four_times_daily",
            "as_needed",
            "weekly",
            "other",
            "unknown"
          ]
        },
        "started_year": {
          "type": "year"
        },
        "prescribed_by": {
          "type": "enum",
          "values": [
            "doctor",
            "pharmacist",
            "self",
            "unknown"
          ]
        },
        "adherence": {
          "type": "enum",
          "values": [
            "every_dose",
            "most_doses",
            "often_miss",
            "stopped",
            "unknown"
          ]
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "conditions": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none_known",
          "unknown",
          "prefer_not_to_say"
        ]
      },
      "hepatitis_exposures": {
        "type": "enum_array",
        "max": 8,
        "values": [
          "non_clinic_injection",
          "surgery_or_dental",
          "barber_shaving",
          "piercing_or_tattoo",
          "shared_toothbrush_or_miswak",
          "blood_transfusion",
          "none",
          "unknown"
        ]
      },
      "tb_household_contact_2y": {
        "type": "enum",
        "values": [
          "yes",
          "no",
          "unknown"
        ]
      },
      "protect": {
        "type": "bool"
      }
    },
    "items": {
      "max": 40,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "condition_key": {
          "type": "enum",
          "values": [
            "diabetes",
            "hypertension",
            "asthma",
            "hepatitis_b",
            "hepatitis_c",
            "tuberculosis",
            "thalassaemia_trait",
            "thyroid",
            "heart_disease",
            "kidney_disease",
            "mental_health",
            "other"
          ]
        },
        "code_system": {
          "type": "text",
          "max": 200
        },
        "code_code": {
          "type": "text",
          "max": 64
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "clinical_status": {
          "type": "enum",
          "values": [
            "active",
            "resolved",
            "unknown"
          ]
        },
        "onset_year": {
          "type": "year"
        },
        "controlled": {
          "type": "enum",
          "values": [
            "yes",
            "no",
            "unsure"
          ]
        },
        "treatment_completed": {
          "type": "enum",
          "values": [
            "yes",
            "no",
            "unknown"
          ]
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "procedures": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none",
          "unknown",
          "prefer_not_to_say"
        ]
      }
    },
    "items": {
      "max": 30,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "kind": {
          "type": "enum",
          "values": [
            "surgery",
            "procedure"
          ]
        },
        "code_system": {
          "type": "text",
          "max": 200
        },
        "code_code": {
          "type": "text",
          "max": 64
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "year": {
          "type": "year"
        },
        "facility_name": {
          "type": "text",
          "max": 120
        },
        "complications": {
          "type": "enum",
          "values": [
            "none",
            "yes",
            "unknown"
          ]
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "hospital_stays": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none",
          "unknown",
          "prefer_not_to_say"
        ]
      }
    },
    "items": {
      "max": 30,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "year": {
          "type": "year"
        },
        "facility_name": {
          "type": "text",
          "max": 120
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "family_history": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none_known",
          "unknown",
          "prefer_not_to_say"
        ]
      },
      "parents_related": {
        "type": "enum",
        "values": [
          "first_cousin",
          "second_cousin",
          "other_relative",
          "not_related",
          "unknown",
          "prefer_not_to_say"
        ]
      },
      "spouse_related": {
        "type": "enum",
        "values": [
          "first_cousin",
          "second_cousin",
          "other_relative",
          "not_related",
          "not_married",
          "unknown",
          "prefer_not_to_say"
        ]
      }
    },
    "items": {
      "max": 40,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "relationship": {
          "type": "enum",
          "required": true,
          "values": [
            "mother",
            "father",
            "sister",
            "brother",
            "son",
            "daughter",
            "grandparent",
            "aunt_uncle",
            "cousin",
            "other"
          ]
        },
        "condition_key": {
          "type": "enum",
          "values": [
            "diabetes",
            "hypertension",
            "heart_disease",
            "stroke",
            "cancer",
            "thalassaemia_trait",
            "thalassaemia_major",
            "hepatitis_b",
            "hepatitis_c",
            "tuberculosis",
            "mental_health",
            "kidney_disease",
            "asthma",
            "other"
          ]
        },
        "code_system": {
          "type": "text",
          "max": 200
        },
        "code_code": {
          "type": "text",
          "max": 64
        },
        "display": {
          "type": "text",
          "max": 200
        },
        "onset_age": {
          "type": "int",
          "min": 0,
          "max": 120
        },
        "deceased": {
          "type": "enum",
          "values": [
            "yes",
            "no",
            "unknown"
          ]
        },
        "note": {
          "type": "text",
          "max": 500
        }
      }
    }
  },
  "lifestyle": {
    "answers": {},
    "items": {
      "max": 8,
      "key_field": "item_key",
      "fields": {
        "item_key": {
          "type": "enum",
          "required": true,
          "values": [
            "tobacco_smoked",
            "smokeless_tobacco",
            "shisha",
            "alcohol",
            "physical_activity",
            "diet_pattern",
            "sleep",
            "occupation"
          ]
        },
        "answer": {
          "type": "enum",
          "required": true,
          "values": [
            "current",
            "former",
            "never",
            "unknown",
            "prefer_not_to_say"
          ]
        },
        "note": {
          "type": "text",
          "max": 300
        }
      },
      "variants": {
        "tobacco_smoked": {
          "per_day": {
            "type": "int",
            "min": 0,
            "max": 200
          },
          "years": {
            "type": "int",
            "min": 0,
            "max": 100
          }
        },
        "smokeless_tobacco": {
          "products": {
            "type": "enum_array",
            "max": 6,
            "values": [
              "naswar",
              "paan_with_tobacco",
              "paan_without_tobacco",
              "gutka_mainpuri",
              "chhalia_areca",
              "other"
            ]
          },
          "frequency": {
            "type": "enum",
            "values": [
              "daily",
              "weekly",
              "less_than_weekly"
            ]
          }
        },
        "shisha": {
          "frequency": {
            "type": "enum",
            "values": [
              "daily",
              "weekly",
              "less_than_weekly"
            ]
          }
        },
        "alcohol": {
          "frequency": {
            "type": "enum",
            "values": [
              "daily",
              "weekly",
              "monthly_or_less"
            ]
          }
        },
        "physical_activity": {
          "level": {
            "type": "enum",
            "values": [
              "inactive",
              "light",
              "moderate",
              "active"
            ]
          }
        },
        "diet_pattern": {
          "pattern": {
            "type": "enum",
            "values": [
              "mixed",
              "vegetarian",
              "low_salt",
              "diabetic",
              "other"
            ]
          }
        },
        "sleep": {
          "hours": {
            "type": "int",
            "min": 0,
            "max": 24
          }
        },
        "occupation": {
          "category": {
            "type": "enum",
            "values": [
              "student",
              "homemaker",
              "office",
              "manual_labour",
              "healthcare",
              "agriculture",
              "driver",
              "business",
              "unemployed",
              "retired",
              "other"
            ]
          }
        }
      }
    }
  },
  "womens_health": {
    "answers": {
      "applicable": {
        "type": "enum",
        "required": true,
        "values": [
          "yes",
          "no",
          "prefer_not_to_say"
        ]
      },
      "protect": {
        "type": "bool"
      }
    },
    "items": {
      "max": 6,
      "key_field": "item_key",
      "fields": {
        "item_key": {
          "type": "enum",
          "required": true,
          "values": [
            "pregnancy_status",
            "lmp",
            "gravida",
            "para",
            "contraception",
            "menopause"
          ]
        },
        "status": {
          "type": "enum",
          "required": true,
          "values": [
            "answered",
            "unknown",
            "prefer_not_to_say"
          ]
        }
      },
      "variants": {
        "pregnancy_status": {
          "value_code": {
            "type": "enum",
            "values": [
              "pregnant",
              "not_pregnant",
              "unsure"
            ]
          }
        },
        "lmp": {
          "value_date": {
            "type": "recent_date"
          }
        },
        "gravida": {
          "value_int": {
            "type": "int",
            "min": 0,
            "max": 30
          }
        },
        "para": {
          "value_int": {
            "type": "int",
            "min": 0,
            "max": 30
          }
        },
        "contraception": {
          "value_code": {
            "type": "enum",
            "values": [
              "none",
              "condom",
              "pill",
              "injection",
              "iud",
              "implant",
              "tubal_ligation",
              "natural",
              "other"
            ]
          }
        },
        "menopause": {
          "value_code": {
            "type": "enum",
            "values": [
              "yes",
              "no",
              "unsure"
            ]
          }
        }
      }
    }
  },
  "vaccinations": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none",
          "unknown",
          "prefer_not_to_say"
        ]
      },
      "hbv_doses": {
        "type": "enum",
        "values": [
          "0",
          "1",
          "2",
          "3_or_more",
          "unknown"
        ]
      }
    },
    "items": {
      "max": 30,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "vaccine_key": {
          "type": "enum",
          "required": true,
          "values": [
            "hepatitis_b",
            "covid_19",
            "tetanus",
            "influenza",
            "bcg",
            "polio",
            "measles",
            "typhoid",
            "hpv",
            "pneumococcal",
            "other"
          ]
        },
        "display": {
          "type": "text",
          "max": 120
        },
        "dose_number": {
          "type": "int",
          "min": 1,
          "max": 10
        },
        "date_precision": {
          "type": "enum",
          "required": true,
          "values": [
            "day",
            "year",
            "unknown"
          ]
        },
        "administered_on": {
          "type": "past_date"
        },
        "year": {
          "type": "year"
        }
      }
    }
  },
  "access_needs": {
    "answers": {
      "status": {
        "type": "enum",
        "required": true,
        "values": [
          "has_items",
          "none",
          "prefer_not_to_say"
        ]
      },
      "interpreter_needed": {
        "type": "enum",
        "values": [
          "yes",
          "no"
        ]
      },
      "interpreter_language": {
        "type": "enum",
        "values": [
          "urdu",
          "english",
          "punjabi",
          "sindhi",
          "pashto",
          "balochi",
          "saraiki",
          "sign_language",
          "other"
        ]
      }
    },
    "items": {
      "max": 10,
      "fields": {
        "id": {
          "type": "uuid"
        },
        "need_type": {
          "type": "enum",
          "required": true,
          "values": [
            "mobility",
            "hearing",
            "vision",
            "cognitive",
            "communication",
            "other"
          ]
        },
        "preferred_communication": {
          "type": "enum",
          "values": [
            "spoken",
            "written",
            "sign_language",
            "large_print",
            "easy_read"
          ]
        },
        "note": {
          "type": "text",
          "max": 300
        }
      }
    }
  },
  "care_preferences": {
    "answers": {
      "preferred_doctor_gender": {
        "type": "enum",
        "values": [
          "female",
          "male",
          "no_preference"
        ]
      },
      "preferred_language": {
        "type": "enum",
        "values": [
          "urdu",
          "english",
          "punjabi",
          "sindhi",
          "pashto",
          "balochi",
          "saraiki",
          "other"
        ]
      },
      "preferred_contact_channel": {
        "type": "enum",
        "values": [
          "whatsapp",
          "sms",
          "call",
          "email",
          "no_preference"
        ]
      }
    }
  },
  "documents": {
    "answers": {
      "uploaded_later": {
        "type": "bool"
      }
    }
  }
}
$json$::jsonb $schema$;
REVOKE ALL ON FUNCTION authz.intake_section_schema() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_bad(p_path text, p_code text DEFAULT 'invalid_section_payload')
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION '%', p_code USING ERRCODE = 'P0001', DETAIL = p_path;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_bad(text, text) FROM PUBLIC, anon, authenticated;

-- One field against its spec. NULL / JSON null means "not given" and is checked by the caller.
CREATE OR REPLACE FUNCTION authz.intake_check_field(p_path text, p_spec jsonb, p_value jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v_type text := p_spec->>'type';
  v_text text;
  v_num  numeric;
  v_date date;
  v_el   jsonb;
  v_seen text[] := '{}';
BEGIN
  IF p_value IS NULL OR jsonb_typeof(p_value) = 'null' THEN
    IF COALESCE((p_spec->>'required')::boolean, false) THEN PERFORM authz.intake_bad(p_path); END IF;
    RETURN;
  END IF;
  IF v_type IN ('text','enum','phone','uuid','past_date','recent_date') AND jsonb_typeof(p_value) <> 'string' THEN
    PERFORM authz.intake_bad(p_path);
  END IF;
  v_text := p_value #>> '{}';
  IF v_type = 'text' THEN
    IF length(btrim(v_text)) < COALESCE((p_spec->>'min')::int, 1) OR length(v_text) > (p_spec->>'max')::int THEN
      PERFORM authz.intake_bad(p_path);
    END IF;
  ELSIF v_type = 'enum' THEN
    IF NOT (p_spec->'values') ? v_text THEN PERFORM authz.intake_bad(p_path); END IF;
  ELSIF v_type = 'phone' THEN
    IF v_text !~ '^\+?[0-9][0-9 ()-]{6,19}$' THEN PERFORM authz.intake_bad(p_path); END IF;
  ELSIF v_type = 'uuid' THEN
    IF v_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN PERFORM authz.intake_bad(p_path); END IF;
  ELSIF v_type = 'bool' THEN
    IF jsonb_typeof(p_value) <> 'boolean' THEN PERFORM authz.intake_bad(p_path); END IF;
  ELSIF v_type IN ('int','year') THEN
    IF jsonb_typeof(p_value) <> 'number' THEN PERFORM authz.intake_bad(p_path); END IF;
    v_num := p_value::text::numeric;
    IF v_num <> trunc(v_num) THEN PERFORM authz.intake_bad(p_path); END IF;
    IF v_type = 'year' AND (v_num < 1900 OR v_num > extract(year FROM current_date)) THEN PERFORM authz.intake_bad(p_path); END IF;
    IF v_type = 'int' AND (v_num < (p_spec->>'min')::numeric OR v_num > (p_spec->>'max')::numeric) THEN
      PERFORM authz.intake_bad(p_path);
    END IF;
  ELSIF v_type IN ('past_date','recent_date') THEN
    IF v_text !~ '^\d{4}-\d{2}-\d{2}$' THEN PERFORM authz.intake_bad(p_path); END IF;
    BEGIN
      v_date := v_text::date;
    EXCEPTION WHEN others THEN
      PERFORM authz.intake_bad(p_path);
    END;
    IF v_date > current_date OR v_date < DATE '1900-01-01'
       OR (v_type = 'recent_date' AND v_date < current_date - 366) THEN
      PERFORM authz.intake_bad(p_path);
    END IF;
  ELSIF v_type = 'enum_array' THEN
    IF jsonb_typeof(p_value) <> 'array' OR jsonb_array_length(p_value) > (p_spec->>'max')::int THEN
      PERFORM authz.intake_bad(p_path);
    END IF;
    FOR v_el IN SELECT value FROM jsonb_array_elements(p_value) LOOP
      IF jsonb_typeof(v_el) <> 'string' OR NOT (p_spec->'values') ? (v_el #>> '{}') OR (v_el #>> '{}') = ANY (v_seen) THEN
        PERFORM authz.intake_bad(p_path);
      END IF;
      v_seen := v_seen || (v_el #>> '{}');
    END LOOP;
  ELSE
    PERFORM authz.intake_bad(p_path);
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_check_field(text, jsonb, jsonb) FROM PUBLIC, anon, authenticated;

-- Every key of p_obj must be in p_specs; every spec is checked (required ones must be present).
CREATE OR REPLACE FUNCTION authz.intake_check_object(p_path text, p_specs jsonb, p_obj jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE k text;
BEGIN
  IF p_obj IS NULL OR jsonb_typeof(p_obj) <> 'object' THEN PERFORM authz.intake_bad(p_path); END IF;
  FOR k IN SELECT jsonb_object_keys(p_obj) LOOP
    IF NOT p_specs ? k THEN PERFORM authz.intake_bad(p_path || '.' || k); END IF;
  END LOOP;
  FOR k IN SELECT jsonb_object_keys(p_specs) LOOP
    PERFORM authz.intake_check_field(p_path || '.' || k, p_specs->k, p_obj->k);
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_check_object(text, jsonb, jsonb) FROM PUBLIC, anon, authenticated;

-- Whole-payload validation: shape, field specs, then the cross-field rules (mirrored in the web
-- validator, health-history-schema.ts). Raises invalid_section / invalid_section_payload (DETAIL =
-- key path) / uncoded_entry_requires_description.
CREATE OR REPLACE FUNCTION authz.intake_validate(p_section text, p_payload jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  v_spec    jsonb := authz.intake_section_schema()->p_section;
  v_answers jsonb;
  v_items   jsonb;
  v_item    jsonb;
  v_fields  jsonb;
  v_key     text;
  v_keys    text[] := '{}';
  v_ids     text[] := '{}';
  v_status  text;
  i         int := 0;
  k         text;
BEGIN
  IF v_spec IS NULL THEN PERFORM authz.intake_bad('$', 'invalid_section'); END IF;
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN PERFORM authz.intake_bad('$'); END IF;
  FOR k IN SELECT jsonb_object_keys(p_payload) LOOP
    IF k NOT IN ('answers','items','complete') OR (k = 'items' AND NOT v_spec ? 'items') THEN
      PERFORM authz.intake_bad(k);
    END IF;
  END LOOP;
  IF p_payload ? 'complete' AND jsonb_typeof(p_payload->'complete') <> 'boolean' THEN PERFORM authz.intake_bad('complete'); END IF;

  v_answers := COALESCE(p_payload->'answers', '{}'::jsonb);
  PERFORM authz.intake_check_object('answers', v_spec->'answers', v_answers);
  v_status := v_answers->>'status';

  v_items := COALESCE(p_payload->'items', '[]'::jsonb);
  IF jsonb_typeof(v_items) <> 'array' THEN PERFORM authz.intake_bad('items'); END IF;
  IF v_spec ? 'items' AND jsonb_array_length(v_items) > (v_spec#>>'{items,max}')::int THEN PERFORM authz.intake_bad('items'); END IF;

  FOR v_item IN SELECT value FROM jsonb_array_elements(v_items) LOOP
    v_fields := v_spec#>'{items,fields}';
    IF v_spec ? 'items' AND v_spec->'items' ? 'key_field' THEN
      v_key := v_item->>(v_spec#>>'{items,key_field}');
      IF v_key IS NOT NULL AND v_spec#>'{items,variants}' ? v_key THEN
        v_fields := v_fields || (v_spec#>ARRAY['items','variants',v_key]);
      END IF;
      IF v_key = ANY (v_keys) THEN PERFORM authz.intake_bad(format('items[%s].%s', i, v_spec#>>'{items,key_field}')); END IF;
      v_keys := v_keys || v_key;
    END IF;
    PERFORM authz.intake_check_object(format('items[%s]', i), v_fields, v_item);

    IF v_item->>'id' IS NOT NULL THEN
      IF v_item->>'id' = ANY (v_ids) THEN PERFORM authz.intake_bad(format('items[%s].id', i)); END IF;
      v_ids := v_ids || (v_item->>'id');
    END IF;
    IF ((v_item->>'code_code') IS NULL) <> ((v_item->>'code_system') IS NULL) THEN PERFORM authz.intake_bad(format('items[%s].code_code', i)); END IF;
    IF v_fields ? 'display' AND NULLIF(btrim(v_item->>'display'), '') IS NULL
       AND NOT (p_section = 'vaccinations' AND v_item->>'vaccine_key' <> 'other') THEN
      IF v_item->>'code_code' IS NOT NULL THEN
        PERFORM authz.intake_bad(format('items[%s].display', i));
      ELSE
        PERFORM authz.intake_bad(format('items[%s].display', i), 'uncoded_entry_requires_description');
      END IF;
    END IF;
    IF p_section = 'vaccinations' AND (
         (v_item->>'date_precision' = 'day') <> (v_item->>'administered_on' IS NOT NULL)
      OR (v_item->>'date_precision' = 'year') <> (v_item->>'year' IS NOT NULL)) THEN
      PERFORM authz.intake_bad(format('items[%s].date_precision', i));
    END IF;
    IF p_section = 'womens_health' AND v_item->>'status' <> 'answered'
       AND COALESCE(v_item->>'value_code', v_item->>'value_int', v_item->>'value_date') IS NOT NULL THEN
      PERFORM authz.intake_bad(format('items[%s].status', i));
    END IF;
    IF p_section = 'conditions' AND v_item->>'treatment_completed' IS NOT NULL AND v_item->>'condition_key' IS DISTINCT FROM 'tuberculosis' THEN
      PERFORM authz.intake_bad(format('items[%s].treatment_completed', i));
    END IF;
    i := i + 1;
  END LOOP;

  -- Items belong with an explicit "yes, I have some" answer, and that answer needs at least one item.
  IF v_spec#>'{answers,status,values}' ? 'has_items' THEN
    IF (v_status = 'has_items') <> (jsonb_array_length(v_items) > 0) THEN PERFORM authz.intake_bad('answers.status'); END IF;
  END IF;
  IF p_section = 'womens_health' AND v_answers->>'applicable' <> 'yes' AND jsonb_array_length(v_items) > 0 THEN
    PERFORM authz.intake_bad('answers.applicable');
  END IF;
  IF p_section = 'emergency_contact' THEN
    IF COALESCE((v_answers->>'none')::boolean, false) THEN
      IF COALESCE(v_answers->>'name', v_answers->>'phone', v_answers->>'relation') IS NOT NULL THEN PERFORM authz.intake_bad('answers.none'); END IF;
    ELSIF v_answers->>'name' IS NULL OR v_answers->>'phone' IS NULL THEN
      PERFORM authz.intake_bad(CASE WHEN v_answers->>'name' IS NOT NULL THEN 'answers.phone' ELSE 'answers.name' END);
    END IF;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_validate(text, jsonb) FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) Who may act on a patient's intake, idempotency and progress rows
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.patient_immunizations ADD COLUMN IF NOT EXISTS intake_item_key text
  CHECK (intake_item_key IS NULL OR intake_item_key ~ '^[a-z_0-9]{2,40}$');

-- A front-desk or clinical member of p_facility_id may help with the intake of a patient who is
-- booked there (from 12 hours ago to 30 days ahead) or is in an open visit there. Never a global list.
CREATE OR REPLACE FUNCTION authz.intake_staff_link(p_root uuid, p_facility_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF p_root IS NULL OR p_facility_id IS NULL OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('patient.register', p_facility_id) IS NOT TRUE
         AND authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE) THEN
    RETURN false;
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.appointments a
    WHERE a.patient_id = ANY (public.patient_ids(p_root)) AND a.organization_id = p_facility_id
      AND a.status IN ('booked','arrived','checked-in')
      AND a.start_time >= now() - interval '12 hours' AND a.start_time < now() + interval '30 days'
  ) OR EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = ANY (public.patient_ids(p_root)) AND e.organization_id = p_facility_id
      AND e.status = 'in-progress'
  );
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_staff_link(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Resolves the chart (merge root) and how the caller relates to it: 'self', 'proxy' (active
-- family link, …0220) or 'staff_assisted' (intake_staff_link at one of the caller's facilities).
CREATE OR REPLACE FUNCTION authz.intake_actor(p_patient_id uuid, OUT root uuid, OUT mode text, OUT facility_id uuid)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF p_patient_id IS NULL THEN
    SELECT p.id INTO root FROM public.patients p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.created_at, p.id LIMIT 1;
  ELSIF EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
    root := public.patient_root(p_patient_id);
  END IF;
  IF root IS NULL THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF authz.is_patient_self(root) THEN mode := 'self'; RETURN; END IF;
  IF authz.is_patient_proxy(root) THEN mode := 'proxy'; RETURN; END IF;
  SELECT fm.facility_id INTO facility_id
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid AND fm.facility_id IS NOT NULL
    AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
    AND authz.intake_staff_link(root, fm.facility_id)
  ORDER BY fm.facility_id LIMIT 1;
  IF facility_id IS NOT NULL THEN mode := 'staff_assisted'; RETURN; END IF;
  RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_actor(uuid) FROM PUBLIC, anon, authenticated;

-- Idempotency on (auth.uid(), p_request_id), like authz.patient_booking_requests (…0241).
CREATE OR REPLACE FUNCTION authz.intake_replay(p_rpc text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row authz.intake_requests%ROWTYPE;
BEGIN
  IF p_request_id IS NULL THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('intake:' || v_uid || ':' || p_request_id, 0));
  SELECT * INTO v_row FROM authz.intake_requests r WHERE r.actor_uid = v_uid AND r.request_id = p_request_id;
  IF v_row.id IS NULL THEN RETURN NULL; END IF;
  IF v_row.rpc <> p_rpc THEN RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001'; END IF;
  RETURN v_row.response;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_replay(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_remember(p_rpc text, p_request_id uuid, p_response jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO authz.intake_requests (actor_uid, request_id, rpc, response)
  VALUES ((SELECT auth.uid()), p_request_id, p_rpc, p_response);
  RETURN p_response;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_remember(text, uuid, jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_progress_row(p_root uuid, p_section text)
RETURNS authz.patient_intake_progress LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_row authz.patient_intake_progress%ROWTYPE;
BEGIN
  INSERT INTO authz.patient_intake_progress (patient_id, section) VALUES (p_root, p_section)
  ON CONFLICT (patient_id, section) DO NOTHING;
  SELECT * INTO v_row FROM authz.patient_intake_progress g
  WHERE g.patient_id = p_root AND g.section = p_section FOR UPDATE;
  RETURN v_row;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_progress_row(uuid, text) FROM PUBLIC, anon, authenticated;

-- Sensitive answers go into the patient's Vault (…0055) when they can still open it themselves.
CREATE OR REPLACE FUNCTION authz.intake_protect(p_root uuid, p_resource_type text, p_resource_id uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.vault_pin v JOIN public.patients p ON p.user_id = v.user_id WHERE p.id = p_root) THEN
    INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
    VALUES (p_root, p_resource_type, p_resource_id)
    ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_protect(uuid, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_is_sensitive_condition(p_condition_key text, p_code_code text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  -- Mental health (ICD-10 chapter F) and HIV (B20–B24, Z21) default to protected.
  SELECT COALESCE(p_condition_key, '') = 'mental_health' OR COALESCE(p_code_code, '') ~ '^(F[0-9]|B2[0-4]|Z21)';
$$;
REVOKE ALL ON FUNCTION authz.intake_is_sensitive_condition(text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_note(p_text text)
RETURNS bytea LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN NULLIF(btrim(p_text), '') IS NULL THEN NULL ELSE authz.encrypt_phi(btrim(p_text)) END;
$$;
REVOKE ALL ON FUNCTION authz.intake_note(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_label(p_key text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE WHEN p_key IS NULL THEN NULL ELSE initcap(replace(p_key, '_', ' ')) END;
$$;
REVOKE ALL ON FUNCTION authz.intake_label(text) FROM PUBLIC, anon, authenticated;

-- Looks up a row the caller sent back by id: it must be this patient's own, still-unconfirmed
-- patient-reported row in this section. Anything else is a payload error, never a silent write.
CREATE OR REPLACE FUNCTION authz.intake_owned_row(p_table text, p_id text, p_root uuid, p_path text, p_filter text DEFAULT 'true')
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ok boolean;
BEGIN
  IF p_id IS NULL THEN RETURN NULL; END IF;
  EXECUTE format('SELECT EXISTS (SELECT 1 FROM public.%I t WHERE t.id = $1 AND t.patient_id = ANY ($2)
                   AND t.asserter = ''patient'' AND t.verification_status = ''unconfirmed'' AND (%s))', p_table, p_filter)
    INTO v_ok USING p_id::uuid, public.patient_ids(p_root);
  IF NOT v_ok THEN PERFORM authz.intake_bad(p_path); END IF;
  RETURN p_id::uuid;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_owned_row(text, text, uuid, text, text) FROM PUBLIC, anon, authenticated;

-- Removes the patient's own unconfirmed rows of a section that the new payload no longer lists.
-- Reviewed rows and Vault-protected rows are never removed by a section save.
CREATE OR REPLACE FUNCTION authz.intake_prune(p_table text, p_root uuid, p_keep uuid[], p_filter text, p_vault_type text)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  EXECUTE format('DELETE FROM public.%I t WHERE t.patient_id = ANY ($1) AND t.asserter = ''patient''
                   AND t.verification_status = ''unconfirmed'' AND NOT (t.id = ANY ($2)) AND (%s)
                   AND NOT EXISTS (SELECT 1 FROM public.vault_items v WHERE v.resource_type = $3 AND v.resource_id = t.id)',
                 p_table, p_filter)
    USING public.patient_ids(p_root), COALESCE(p_keep, '{}'::uuid[]), p_vault_type;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_prune(text, uuid, uuid[], text, text) FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) Section writers. The payload is already validated. Rows the payload names by id are updated,
--     new items are inserted, and unconfirmed rows the payload dropped are removed (intake_prune).
--     Every written fact is asserter='patient', verification_status='unconfirmed'.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.intake_write_section(p_root uuid, p_section text, p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid     uuid := (SELECT auth.uid());
  v_answers jsonb := COALESCE(p_payload->'answers', '{}'::jsonb);
  v_items   jsonb := COALESCE(p_payload->'items', '[]'::jsonb);
  v_protect boolean := COALESCE((v_answers->>'protect')::boolean, true);
  v_item    jsonb;
  v_id      uuid;
  v_keep    uuid[] := '{}';
  v_path    text;
  v_ext     jsonb;
  i         int := 0;
BEGIN
  FOR v_item IN SELECT value FROM jsonb_array_elements(v_items) LOOP
    v_path := format('items[%s].id', i);
    i := i + 1;
    IF p_section = 'allergies' THEN
      v_id := authz.intake_owned_row('allergy_intolerances', v_item->>'id', p_root, v_path);
      v_ext := jsonb_strip_nulls(jsonb_build_object('source', 'intake', 'category', v_item->>'category',
                 'reaction', v_item->>'reaction', 'severity', v_item->>'severity'));
      IF v_id IS NULL THEN
        INSERT INTO public.allergy_intolerances (patient_id, code_system, code_code, code_display, clinical_status,
          verification_status, asserter, recorder_user_id, note_cipher, fhir_extensions)
        VALUES (p_root, v_item->>'code_system', v_item->>'code_code', btrim(v_item->>'display'), 'active',
          'unconfirmed', 'patient', v_uid, authz.intake_note(v_item->>'note'), v_ext)
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.allergy_intolerances SET code_system = v_item->>'code_system', code_code = v_item->>'code_code',
          code_display = btrim(v_item->>'display'), note_cipher = authz.intake_note(v_item->>'note'),
          fhir_extensions = v_ext, recorder_user_id = v_uid, updated_at = now()
        WHERE id = v_id;
      END IF;

    ELSIF p_section = 'conditions' THEN
      v_id := authz.intake_owned_row('conditions', v_item->>'id', p_root, v_path,
                'code_system IS DISTINCT FROM ''urn:wumi:clinical-fact''');
      v_ext := jsonb_strip_nulls(jsonb_build_object('source', 'intake', 'condition_key', v_item->>'condition_key',
                 'controlled', v_item->>'controlled', 'treatment_completed', v_item->>'treatment_completed',
                 'onset_precision', CASE WHEN v_item ? 'onset_year' THEN 'year' END));
      IF v_id IS NULL THEN
        INSERT INTO public.conditions (patient_id, code_system, code_code, code_display, clinical_status,
          verification_status, asserter, recorder_user_id, onset_date, note_cipher, fhir_extensions)
        VALUES (p_root, v_item->>'code_system', v_item->>'code_code', btrim(v_item->>'display'),
          NULLIF(v_item->>'clinical_status', 'unknown'), 'unconfirmed', 'patient', v_uid,
          make_date((v_item->>'onset_year')::int, 1, 1), authz.intake_note(v_item->>'note'), v_ext)
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.conditions SET code_system = v_item->>'code_system', code_code = v_item->>'code_code',
          code_display = btrim(v_item->>'display'), clinical_status = NULLIF(v_item->>'clinical_status', 'unknown'),
          onset_date = make_date((v_item->>'onset_year')::int, 1, 1), note_cipher = authz.intake_note(v_item->>'note'),
          fhir_extensions = v_ext, recorder_user_id = v_uid, updated_at = now()
        WHERE id = v_id;
      END IF;
      IF v_protect AND authz.intake_is_sensitive_condition(v_item->>'condition_key', v_item->>'code_code') THEN
        PERFORM authz.intake_protect(p_root, 'condition', v_id);
      END IF;

    ELSIF p_section = 'medications' THEN
      v_id := authz.intake_owned_row('medication_statements', v_item->>'id', p_root, v_path);
      IF v_id IS NULL THEN
        INSERT INTO public.medication_statements (patient_id, code_system, code_code, display_name, strength, frequency,
          started_year, prescribed_by, adherence, status, asserter, recorded_by, note_cipher)
        VALUES (p_root, v_item->>'code_system', v_item->>'code_code', btrim(v_item->>'display'), v_item->>'strength',
          v_item->>'frequency', (v_item->>'started_year')::int, v_item->>'prescribed_by', v_item->>'adherence',
          CASE WHEN v_item->>'adherence' = 'stopped' THEN 'stopped' ELSE 'active' END, 'patient', v_uid,
          authz.intake_note(v_item->>'note'))
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.medication_statements SET code_system = v_item->>'code_system', code_code = v_item->>'code_code',
          display_name = btrim(v_item->>'display'), strength = v_item->>'strength', frequency = v_item->>'frequency',
          started_year = (v_item->>'started_year')::int, prescribed_by = v_item->>'prescribed_by',
          adherence = v_item->>'adherence', status = CASE WHEN v_item->>'adherence' = 'stopped' THEN 'stopped' ELSE 'active' END,
          note_cipher = authz.intake_note(v_item->>'note'), recorded_by = v_uid, version = version + 1, updated_at = now()
        WHERE id = v_id;
      END IF;

    ELSIF p_section IN ('procedures', 'hospital_stays') THEN
      v_id := authz.intake_owned_row('procedures', v_item->>'id', p_root, v_path,
                CASE p_section WHEN 'procedures' THEN 'category <> ''hospital_admission''' ELSE 'category = ''hospital_admission''' END);
      IF v_id IS NULL THEN
        INSERT INTO public.procedures (patient_id, category, code_system, code_code, display_name, performed_year,
          facility_name, complications, asserter, recorded_by, note_cipher)
        VALUES (p_root, CASE p_section WHEN 'hospital_stays' THEN 'hospital_admission' ELSE COALESCE(v_item->>'kind', 'surgery') END,
          v_item->>'code_system', v_item->>'code_code', btrim(v_item->>'display'), (v_item->>'year')::int,
          NULLIF(btrim(v_item->>'facility_name'), ''), v_item->>'complications', 'patient', v_uid, authz.intake_note(v_item->>'note'))
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.procedures SET
          category = CASE p_section WHEN 'hospital_stays' THEN 'hospital_admission' ELSE COALESCE(v_item->>'kind', 'surgery') END,
          code_system = v_item->>'code_system', code_code = v_item->>'code_code', display_name = btrim(v_item->>'display'),
          performed_year = (v_item->>'year')::int, facility_name = NULLIF(btrim(v_item->>'facility_name'), ''),
          complications = v_item->>'complications', note_cipher = authz.intake_note(v_item->>'note'),
          recorded_by = v_uid, version = version + 1, updated_at = now()
        WHERE id = v_id;
      END IF;

    ELSIF p_section = 'family_history' THEN
      v_id := authz.intake_owned_row('family_member_history', v_item->>'id', p_root, v_path);
      IF v_id IS NULL THEN
        INSERT INTO public.family_member_history (patient_id, relationship, condition_key, code_system, code_code,
          display_name, onset_age, deceased, asserter, recorded_by, note_cipher)
        VALUES (p_root, v_item->>'relationship', v_item->>'condition_key', v_item->>'code_system', v_item->>'code_code',
          btrim(v_item->>'display'), (v_item->>'onset_age')::int, v_item->>'deceased', 'patient', v_uid,
          authz.intake_note(v_item->>'note'))
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.family_member_history SET relationship = v_item->>'relationship', condition_key = v_item->>'condition_key',
          code_system = v_item->>'code_system', code_code = v_item->>'code_code', display_name = btrim(v_item->>'display'),
          onset_age = (v_item->>'onset_age')::int, deceased = v_item->>'deceased', note_cipher = authz.intake_note(v_item->>'note'),
          recorded_by = v_uid, version = version + 1, updated_at = now()
        WHERE id = v_id;
      END IF;

    ELSIF p_section = 'lifestyle' THEN
      INSERT INTO public.social_history_entries (patient_id, item_key, answer, detail, asserter, recorded_by, note_cipher)
      VALUES (p_root, v_item->>'item_key', v_item->>'answer', v_item - ARRAY['item_key','answer','note'], 'patient', v_uid,
        authz.intake_note(v_item->>'note'))
      ON CONFLICT (patient_id, item_key) WHERE asserter = 'patient' AND verification_status = 'unconfirmed'
      DO UPDATE SET answer = EXCLUDED.answer, detail = EXCLUDED.detail, note_cipher = EXCLUDED.note_cipher,
        recorded_by = EXCLUDED.recorded_by, version = public.social_history_entries.version + 1, updated_at = now()
      RETURNING id INTO v_id;

    ELSIF p_section = 'womens_health' THEN
      INSERT INTO public.reproductive_history_entries (patient_id, item_key, answer_status, value_code, value_int,
        value_date, asserter, recorded_by)
      VALUES (p_root, v_item->>'item_key', v_item->>'status', v_item->>'value_code', (v_item->>'value_int')::int,
        (v_item->>'value_date')::date, 'patient', v_uid)
      ON CONFLICT (patient_id, item_key) WHERE asserter = 'patient' AND verification_status = 'unconfirmed'
      DO UPDATE SET answer_status = EXCLUDED.answer_status, value_code = EXCLUDED.value_code, value_int = EXCLUDED.value_int,
        value_date = EXCLUDED.value_date, recorded_by = EXCLUDED.recorded_by,
        version = public.reproductive_history_entries.version + 1, updated_at = now()
      RETURNING id INTO v_id;
      IF v_protect THEN PERFORM authz.intake_protect(p_root, 'reproductive_history', v_id); END IF;

    ELSIF p_section = 'vaccinations' THEN
      v_id := authz.intake_owned_row('patient_immunizations', v_item->>'id', p_root, v_path);
      IF v_id IS NULL THEN
        INSERT INTO public.patient_immunizations (patient_id, facility_id, recorded_by, vaccine_code, vaccine_name,
          dose_number, administered_on, date_precision, asserter, verification_status, intake_item_key)
        VALUES (p_root, NULL, v_uid, 'uncoded',
          COALESCE(NULLIF(btrim(v_item->>'display'), ''), authz.intake_label(v_item->>'vaccine_key')),
          COALESCE((v_item->>'dose_number')::int, 1),
          CASE v_item->>'date_precision' WHEN 'day' THEN (v_item->>'administered_on')::date
                                         WHEN 'year' THEN make_date((v_item->>'year')::int, 1, 1) END,
          v_item->>'date_precision', 'patient', 'unconfirmed', v_item->>'vaccine_key')
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.patient_immunizations SET
          vaccine_name = COALESCE(NULLIF(btrim(v_item->>'display'), ''), authz.intake_label(v_item->>'vaccine_key')),
          dose_number = COALESCE((v_item->>'dose_number')::int, 1),
          administered_on = CASE v_item->>'date_precision' WHEN 'day' THEN (v_item->>'administered_on')::date
                                                           WHEN 'year' THEN make_date((v_item->>'year')::int, 1, 1) END,
          date_precision = v_item->>'date_precision', intake_item_key = v_item->>'vaccine_key',
          recorded_by = v_uid, updated_at = now()
        WHERE id = v_id;
      END IF;

    ELSIF p_section = 'access_needs' THEN
      v_id := authz.intake_owned_row('patient_access_needs', v_item->>'id', p_root, v_path);
      IF v_id IS NULL THEN
        INSERT INTO public.patient_access_needs (patient_id, need_type, preferred_communication, asserter, recorded_by, note_cipher)
        VALUES (p_root, v_item->>'need_type', v_item->>'preferred_communication', 'patient', v_uid, authz.intake_note(v_item->>'note'))
        RETURNING id INTO v_id;
      ELSE
        UPDATE public.patient_access_needs SET need_type = v_item->>'need_type',
          preferred_communication = v_item->>'preferred_communication', note_cipher = authz.intake_note(v_item->>'note'),
          recorded_by = v_uid, version = version + 1, updated_at = now()
        WHERE id = v_id;
      END IF;
    END IF;
    v_keep := v_keep || v_id;
  END LOOP;

  CASE p_section
    WHEN 'allergies' THEN PERFORM authz.intake_prune('allergy_intolerances', p_root, v_keep, 'true', 'allergy');
    WHEN 'conditions' THEN PERFORM authz.intake_prune('conditions', p_root, v_keep,
                                     'code_system IS DISTINCT FROM ''urn:wumi:clinical-fact''', 'condition');
    WHEN 'medications' THEN PERFORM authz.intake_prune('medication_statements', p_root, v_keep, 'true', '-');
    WHEN 'procedures' THEN PERFORM authz.intake_prune('procedures', p_root, v_keep, 'category <> ''hospital_admission''', '-');
    WHEN 'hospital_stays' THEN PERFORM authz.intake_prune('procedures', p_root, v_keep, 'category = ''hospital_admission''', '-');
    WHEN 'family_history' THEN PERFORM authz.intake_prune('family_member_history', p_root, v_keep, 'true', '-');
    WHEN 'lifestyle' THEN PERFORM authz.intake_prune('social_history_entries', p_root, v_keep, 'true', '-');
    WHEN 'womens_health' THEN PERFORM authz.intake_prune('reproductive_history_entries', p_root, v_keep, 'true', 'reproductive_history');
    WHEN 'vaccinations' THEN PERFORM authz.intake_prune('patient_immunizations', p_root, v_keep, 'true', '-');
    WHEN 'access_needs' THEN PERFORM authz.intake_prune('patient_access_needs', p_root, v_keep, 'true', '-');
    WHEN 'emergency_contact' THEN
      -- Same storage as api_update_emergency_contact: patients.fhir_extensions.emergency_contact.
      UPDATE public.patients SET
        fhir_extensions = CASE WHEN COALESCE((v_answers->>'none')::boolean, false)
          THEN COALESCE(fhir_extensions, '{}'::jsonb) - 'emergency_contact'
          ELSE jsonb_set(COALESCE(fhir_extensions, '{}'::jsonb), '{emergency_contact}',
                 jsonb_strip_nulls(jsonb_build_object('name', btrim(v_answers->>'name'), 'phone', btrim(v_answers->>'phone'),
                                                      'relation', v_answers->>'relation')), true) END,
        updated_at = clock_timestamp()
      WHERE id = p_root;
      v_answers := v_answers - ARRAY['name','phone'];   -- kept once, on the patient row
    ELSE NULL;
  END CASE;
  RETURN v_answers;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_write_section(uuid, text, jsonb) FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) Readers. One projection of every patient-reported row: the editable item (the same shape the
--     section payload takes), a plain-language summary for clinicians, and its review state.
--     Vault-protected rows (no live grant) carry no content at all.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.intake_reported_rows(p_root uuid)
RETURNS TABLE (section text, tbl text, row_id uuid, item jsonb, summary text, verification_status text,
               protected boolean, created_at timestamptz, reviewed_by uuid, reviewed_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ids uuid[] := public.patient_ids(p_root);
BEGIN
  RETURN QUERY
  SELECT 'allergies', 'allergy_intolerances', a.id,
    jsonb_strip_nulls(jsonb_build_object('id', a.id, 'code_system', a.code_system, 'code_code', a.code_code,
      'display', a.code_display, 'category', COALESCE(a.fhir_extensions->>'category', 'other'),
      'reaction', a.fhir_extensions->>'reaction', 'severity', a.fhir_extensions->>'severity',
      'note', authz.decrypt_phi(a.note_cipher))),
    concat_ws(' · ', a.code_display, authz.intake_label(a.fhir_extensions->>'reaction'), authz.intake_label(a.fhir_extensions->>'severity')),
    a.verification_status, false, a.created_at, a.reviewed_by, a.reviewed_at
  FROM public.allergy_intolerances a WHERE a.patient_id = ANY (v_ids) AND a.asserter = 'patient'
  UNION ALL
  SELECT 'conditions', 'conditions', c.id,
    CASE WHEN authz.is_vault_blocked('condition', c.id, c.patient_id) THEN NULL ELSE
    jsonb_strip_nulls(jsonb_build_object('id', c.id, 'condition_key', c.fhir_extensions->>'condition_key',
      'code_system', c.code_system, 'code_code', c.code_code, 'display', c.code_display,
      'clinical_status', COALESCE(c.clinical_status, 'unknown'), 'onset_year', extract(year FROM c.onset_date)::int,
      'controlled', c.fhir_extensions->>'controlled', 'treatment_completed', c.fhir_extensions->>'treatment_completed',
      'note', authz.decrypt_phi(c.note_cipher))) END,
    CASE WHEN authz.is_vault_blocked('condition', c.id, c.patient_id) THEN 'Protected by the patient'
      ELSE concat_ws(' · ', c.code_display, CASE WHEN c.onset_date IS NOT NULL THEN 'since ' || extract(year FROM c.onset_date)::int END,
        CASE c.fhir_extensions->>'controlled' WHEN 'yes' THEN 'controlled' WHEN 'no' THEN 'not controlled' END) END,
    c.verification_status, authz.is_vault_blocked('condition', c.id, c.patient_id), c.created_at, c.reviewed_by, c.reviewed_at
  FROM public.conditions c WHERE c.patient_id = ANY (v_ids) AND c.asserter = 'patient'
    AND c.code_system IS DISTINCT FROM 'urn:wumi:clinical-fact'
  UNION ALL
  SELECT 'medications', 'medication_statements', m.id,
    jsonb_strip_nulls(jsonb_build_object('id', m.id, 'code_system', m.code_system, 'code_code', m.code_code,
      'display', m.display_name, 'strength', m.strength, 'frequency', m.frequency, 'started_year', m.started_year,
      'prescribed_by', m.prescribed_by, 'adherence', m.adherence, 'note', authz.decrypt_phi(m.note_cipher))),
    concat_ws(' · ', concat_ws(' ', m.display_name, m.strength), authz.intake_label(m.frequency),
      CASE WHEN m.code_code IS NULL THEN 'not coded' END),
    m.verification_status, false, m.created_at, m.reviewed_by, m.reviewed_at
  FROM public.medication_statements m WHERE m.patient_id = ANY (v_ids) AND m.asserter = 'patient'
  UNION ALL
  SELECT CASE WHEN pr.category = 'hospital_admission' THEN 'hospital_stays' ELSE 'procedures' END, 'procedures', pr.id,
    jsonb_strip_nulls(jsonb_build_object('id', pr.id,
      'kind', CASE WHEN pr.category <> 'hospital_admission' THEN pr.category END,
      'code_system', pr.code_system, 'code_code', pr.code_code, 'display', pr.display_name, 'year', pr.performed_year,
      'facility_name', pr.facility_name,
      'complications', CASE WHEN pr.category <> 'hospital_admission' THEN pr.complications END,
      'note', authz.decrypt_phi(pr.note_cipher))),
    concat_ws(' · ', pr.display_name, pr.performed_year::text, pr.facility_name,
      CASE pr.complications WHEN 'yes' THEN 'had complications' END),
    pr.verification_status, false, pr.created_at, pr.reviewed_by, pr.reviewed_at
  FROM public.procedures pr WHERE pr.patient_id = ANY (v_ids) AND pr.asserter = 'patient'
  UNION ALL
  SELECT 'family_history', 'family_member_history', fh.id,
    jsonb_strip_nulls(jsonb_build_object('id', fh.id, 'relationship', fh.relationship, 'condition_key', fh.condition_key,
      'code_system', fh.code_system, 'code_code', fh.code_code, 'display', fh.display_name, 'onset_age', fh.onset_age,
      'deceased', fh.deceased, 'note', authz.decrypt_phi(fh.note_cipher))),
    concat_ws(' · ', authz.intake_label(fh.relationship) || ': ' || fh.display_name,
      CASE WHEN fh.onset_age IS NOT NULL THEN 'from age ' || fh.onset_age END),
    fh.verification_status, false, fh.created_at, fh.reviewed_by, fh.reviewed_at
  FROM public.family_member_history fh WHERE fh.patient_id = ANY (v_ids) AND fh.asserter = 'patient'
  UNION ALL
  SELECT 'lifestyle', 'social_history_entries', s.id,
    s.detail || jsonb_strip_nulls(jsonb_build_object('item_key', s.item_key, 'answer', s.answer, 'note', authz.decrypt_phi(s.note_cipher))),
    authz.intake_label(s.item_key) || ': ' || replace(s.answer, '_', ' ')
      || CASE WHEN s.detail <> '{}'::jsonb THEN ' (' || (SELECT string_agg(replace(CASE jsonb_typeof(d.value) WHEN 'array'
           THEN (SELECT string_agg(e, ', ') FROM jsonb_array_elements_text(d.value) e) ELSE d.value #>> '{}' END, '_', ' '), ', ')
           FROM jsonb_each(s.detail) d) || ')' ELSE '' END,
    s.verification_status, false, s.created_at, s.reviewed_by, s.reviewed_at
  FROM public.social_history_entries s WHERE s.patient_id = ANY (v_ids) AND s.asserter = 'patient'
  UNION ALL
  SELECT 'womens_health', 'reproductive_history_entries', r.id,
    CASE WHEN authz.is_vault_blocked('reproductive_history', r.id, r.patient_id) THEN NULL ELSE
    jsonb_strip_nulls(jsonb_build_object('item_key', r.item_key, 'status', r.answer_status, 'value_code', r.value_code,
      'value_int', r.value_int, 'value_date', r.value_date)) END,
    CASE WHEN authz.is_vault_blocked('reproductive_history', r.id, r.patient_id) THEN 'Protected by the patient'
      ELSE authz.intake_label(r.item_key) || ': ' || COALESCE(replace(r.value_code, '_', ' '), r.value_int::text,
           r.value_date::text, replace(r.answer_status, '_', ' ')) END,
    r.verification_status, authz.is_vault_blocked('reproductive_history', r.id, r.patient_id), r.created_at, r.reviewed_by, r.reviewed_at
  FROM public.reproductive_history_entries r WHERE r.patient_id = ANY (v_ids) AND r.asserter = 'patient'
  UNION ALL
  SELECT 'vaccinations', 'patient_immunizations', im.id,
    jsonb_strip_nulls(jsonb_build_object('id', im.id, 'vaccine_key', COALESCE(im.intake_item_key, 'other'),
      'display', im.vaccine_name, 'dose_number', im.dose_number, 'date_precision', im.date_precision,
      'administered_on', CASE WHEN im.date_precision = 'day' THEN im.administered_on::text END,
      'year', CASE WHEN im.date_precision = 'year' THEN extract(year FROM im.administered_on)::int END)),
    concat_ws(' · ', im.vaccine_name, 'dose ' || im.dose_number,
      CASE im.date_precision WHEN 'day' THEN im.administered_on::text WHEN 'year' THEN extract(year FROM im.administered_on)::int::text
        ELSE 'date not known' END),
    im.verification_status, false, im.created_at, im.reviewed_by, im.reviewed_at
  FROM public.patient_immunizations im WHERE im.patient_id = ANY (v_ids) AND im.asserter = 'patient'
  UNION ALL
  SELECT 'access_needs', 'patient_access_needs', n.id,
    jsonb_strip_nulls(jsonb_build_object('id', n.id, 'need_type', n.need_type,
      'preferred_communication', n.preferred_communication, 'note', authz.decrypt_phi(n.note_cipher))),
    concat_ws(' · ', authz.intake_label(n.need_type), authz.intake_label(n.preferred_communication)),
    n.verification_status, false, n.created_at, n.reviewed_by, n.reviewed_at
  FROM public.patient_access_needs n WHERE n.patient_id = ANY (v_ids) AND n.asserter = 'patient';
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_reported_rows(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.intake_sections_json(p_root uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_out jsonb;
BEGIN
  WITH keys(key, ord) AS (
    SELECT * FROM unnest(ARRAY['about_you','emergency_contact','allergies','medications','conditions','procedures',
      'hospital_stays','family_history','lifestyle','womens_health','vaccinations','access_needs','care_preferences',
      'documents','review']) WITH ORDINALITY
  ), rows AS (SELECT * FROM authz.intake_reported_rows(p_root))
  SELECT jsonb_agg(jsonb_build_object(
    'key', k.key,
    'status', COALESCE(g.status, 'not_started'),
    'version', COALESCE(g.version, 0),
    'updated_at', g.updated_at,
    'payload', jsonb_build_object(
      'answers', COALESCE(g.answers, '{}'::jsonb) || CASE WHEN k.key = 'emergency_contact' THEN
        COALESCE((SELECT jsonb_strip_nulls(jsonb_build_object('name', p.fhir_extensions#>>'{emergency_contact,name}',
          'phone', p.fhir_extensions#>>'{emergency_contact,phone}', 'relation', p.fhir_extensions#>>'{emergency_contact,relation}'))
          FROM public.patients p WHERE p.id = p_root), '{}'::jsonb) ELSE '{}'::jsonb END,
      'items', COALESCE((SELECT jsonb_agg(r.item ORDER BY r.created_at, r.row_id) FROM rows r
                 WHERE r.section = k.key AND r.verification_status = 'unconfirmed' AND NOT r.protected
                   AND NOT (k.key IN ('lifestyle','womens_health') AND EXISTS (
                     SELECT 1 FROM rows r2 WHERE r2.section = r.section AND r2.item->>'item_key' = r.item->>'item_key'
                       AND r2.created_at > r.created_at))), '[]'::jsonb)),
    'locked_items', COALESCE((SELECT jsonb_agg(jsonb_build_object('table', r.tbl, 'row_id', r.row_id, 'summary', r.summary,
                       'verification_status', r.verification_status, 'protected', r.protected) ORDER BY r.created_at)
                     FROM rows r WHERE r.section = k.key AND (r.verification_status <> 'unconfirmed' OR r.protected)), '[]'::jsonb)
  ) ORDER BY k.ord) INTO v_out
  FROM keys k LEFT JOIN authz.patient_intake_progress g ON g.patient_id = p_root AND g.section = k.key;
  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION authz.intake_sections_json(uuid) FROM PUBLIC, anon, authenticated;


-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) RPCs (WAVE13-CONTRACTS.md §3.2)
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_my_intake(p_patient_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_actor record;
  v_sub   public.patient_intake_submissions%ROWTYPE;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  SELECT * INTO v_actor FROM authz.intake_actor(p_patient_id);
  IF v_actor.mode NOT IN ('self', 'proxy') THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO v_sub FROM public.patient_intake_submissions s
  WHERE s.patient_id = v_actor.root ORDER BY s.submitted_at DESC, s.id DESC LIMIT 1;
  IF v_actor.mode = 'proxy' THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES ((SELECT auth.uid()), authz.current_role_at(NULL::uuid), 'patient_intake_progress', NULL, 'READ',
            jsonb_build_object('op', 'get_my_intake', 'patient_id', v_actor.root, 'proxy', true));
  END IF;
  RETURN jsonb_build_object('patient_id', v_actor.root, 'mode', v_sub.mode, 'submitted_at', v_sub.submitted_at,
    'share_with_future_providers', v_sub.share_with_future_providers, 'acting_as', v_actor.mode,
    'sections', authz.intake_sections_json(v_actor.root));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_get_patient_intake(p_patient_id uuid, p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid  uuid := (SELECT auth.uid());
  v_root uuid;
  v_sub  public.patient_intake_submissions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_root := public.patient_root(p_patient_id);
  IF NOT (authz.intake_staff_link(v_root, p_facility_id)
          OR (authz.has_facility_access(p_facility_id) AND authz.has_permission('encounter.write', p_facility_id)
              AND authz.has_patient_access(v_root, 'encounters'))) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_sub FROM public.patient_intake_submissions s
  WHERE s.patient_id = v_root ORDER BY s.submitted_at DESC, s.id DESC LIMIT 1;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'patient_intake_progress', NULL, 'READ',
          jsonb_build_object('op', 'get_patient_intake', 'patient_id', v_root, 'facility_id', p_facility_id));
  RETURN jsonb_build_object('patient_id', v_root, 'mode', v_sub.mode, 'submitted_at', v_sub.submitted_at,
    'share_with_future_providers', v_sub.share_with_future_providers,
    'sections', authz.intake_sections_json(v_root));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_save_intake_section(
  p_patient_id uuid, p_section text, p_payload jsonb, p_base_version int, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_actor   record;
  v_prior   jsonb;
  v_row     authz.patient_intake_progress%ROWTYPE;
  v_answers jsonb;
  v_status  text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('intake_write', 300, 3600);
  v_prior := authz.intake_replay('save_intake_section', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  SELECT * INTO v_actor FROM authz.intake_actor(p_patient_id);
  IF p_section IS NULL OR p_section = 'review' OR NOT authz.intake_section_schema() ? p_section THEN
    RAISE EXCEPTION 'invalid_section' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.intake_validate(p_section, p_payload);

  v_row := authz.intake_progress_row(v_actor.root, p_section);
  IF p_base_version IS NULL OR p_base_version <> v_row.version THEN
    RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
  END IF;

  BEGIN
    v_answers := authz.intake_write_section(v_actor.root, p_section, p_payload);
  EXCEPTION WHEN foreign_key_violation THEN
    -- a code that is not in public.codes (search, not free-type)
    RAISE EXCEPTION 'invalid_section_payload' USING ERRCODE = 'P0001', DETAIL = 'items.code_code';
  END;
  v_status := CASE WHEN COALESCE((p_payload->>'complete')::boolean, true) THEN 'completed' ELSE 'in_progress' END;
  UPDATE authz.patient_intake_progress g
  SET status = v_status, answers = v_answers, version = g.version + 1, updated_by = (SELECT auth.uid()), updated_at = now()
  WHERE g.id = v_row.id;
  RETURN authz.intake_remember('save_intake_section', p_request_id,
    jsonb_build_object('section', p_section, 'status', v_status, 'version', v_row.version + 1));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_set_intake_section_status(
  p_patient_id uuid, p_section text, p_status text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_actor record;
  v_prior jsonb;
  v_row   authz.patient_intake_progress%ROWTYPE;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('intake_write', 300, 3600);
  v_prior := authz.intake_replay('set_intake_section_status', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  SELECT * INTO v_actor FROM authz.intake_actor(p_patient_id);
  IF p_section IS NULL OR p_section = 'review' OR NOT authz.intake_section_schema() ? p_section THEN
    RAISE EXCEPTION 'invalid_section' USING ERRCODE = 'P0001';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('skipped', 'declined') THEN
    RAISE EXCEPTION 'invalid_status' USING ERRCODE = 'P0001';
  END IF;
  v_row := authz.intake_progress_row(v_actor.root, p_section);
  -- Skipping keeps whatever was already saved; only the section's status changes.
  UPDATE authz.patient_intake_progress g
  SET status = p_status, version = g.version + 1, updated_by = (SELECT auth.uid()), updated_at = now()
  WHERE g.id = v_row.id;
  RETURN authz.intake_remember('set_intake_section_status', p_request_id,
    jsonb_build_object('section', p_section, 'status', p_status));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_submit_intake(
  p_patient_id uuid, p_mode text, p_share_with_future_providers boolean, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_actor   record;
  v_prior   jsonb;
  v_pat     public.patients%ROWTYPE;
  v_summary jsonb;
  v_done    int;
  v_sub     public.patient_intake_submissions%ROWTYPE;
  v_row     authz.patient_intake_progress%ROWTYPE;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('intake_write', 300, 3600);
  v_prior := authz.intake_replay('submit_intake', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  SELECT * INTO v_actor FROM authz.intake_actor(p_patient_id);
  IF p_mode IS NULL OR p_mode <> v_actor.mode THEN RAISE EXCEPTION 'invalid_mode' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO v_pat FROM public.patients p WHERE p.id = v_actor.root;
  IF NULLIF(btrim(v_pat.given_name), '') IS NULL OR NULLIF(btrim(v_pat.family_name), '') IS NULL
     OR v_pat.birth_date IS NULL OR v_pat.gender IS NULL THEN
    RAISE EXCEPTION 'minimum_identity_required' USING ERRCODE = 'P0001';
  END IF;

  v_row := authz.intake_progress_row(v_actor.root, 'review');
  UPDATE authz.patient_intake_progress g SET status = 'completed', version = g.version + 1,
    updated_by = (SELECT auth.uid()), updated_at = now() WHERE g.id = v_row.id;

  -- Statuses and counts only: no free text, no answers (the table is readable by the patient and proxies).
  SELECT jsonb_build_object(
           'sections', COALESCE(jsonb_object_agg(g.section, g.status), '{}'::jsonb),
           'items', (SELECT COALESCE(jsonb_object_agg(x.section, x.n), '{}'::jsonb)
                     FROM (SELECT r.section, count(*) AS n FROM authz.intake_reported_rows(v_actor.root) r GROUP BY r.section) x)),
         count(*) FILTER (WHERE g.status = 'completed' AND g.section <> 'review')
    INTO v_summary, v_done
  FROM authz.patient_intake_progress g WHERE g.patient_id = v_actor.root;

  INSERT INTO public.patient_intake_submissions (patient_id, submitted_by, mode, facility_id, share_with_future_providers, section_summary)
  VALUES (v_actor.root, (SELECT auth.uid()), v_actor.mode, v_actor.facility_id, COALESCE(p_share_with_future_providers, true), v_summary)
  RETURNING * INTO v_sub;
  RETURN authz.intake_remember('submit_intake', p_request_id,
    jsonb_build_object('submission_id', v_sub.id, 'submitted_at', v_sub.submitted_at, 'sections_completed', v_done));
END;
$$;

-- Clinician review of one patient-reported row. confirm: new practitioner row (derived_from_reported_id),
-- optionally corrected, and the patient row marked confirmed. refute / entered_in_error: status only.
-- The patient's own clinical fields are never changed.
CREATE OR REPLACE FUNCTION public.api_reconcile_reported_fact(
  p_table text, p_row_id uuid, p_action text, p_correction jsonb, p_facility_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid     uuid := (SELECT auth.uid());
  v_prior   jsonb;
  v_row     jsonb;
  v_root    uuid;
  v_new     jsonb;
  v_new_id  uuid;
  v_status  text;
  v_disp    text;
  v_corr    jsonb := COALESCE(p_correction, '{}'::jsonb);
  k         text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  v_prior := authz.intake_replay('reconcile_reported_fact', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF p_table IS NULL OR p_table NOT IN ('allergy_intolerances','conditions','medication_statements','procedures',
       'family_member_history','social_history_entries','reproductive_history_entries','patient_immunizations','patient_access_needs') THEN
    RAISE EXCEPTION 'invalid_reconcile_table' USING ERRCODE = 'P0001';
  END IF;
  IF p_action IS NULL OR p_action NOT IN ('confirm','refute','entered_in_error') THEN
    RAISE EXCEPTION 'invalid_reconcile_action' USING ERRCODE = 'P0001';
  END IF;
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE t.id = $1 FOR UPDATE', p_table) INTO v_row USING p_row_id;
  IF v_row IS NULL THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  v_root := public.patient_root((v_row->>'patient_id')::uuid);
  IF authz.has_patient_access(v_root, 'encounters') IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_row->>'asserter' <> 'patient' THEN RAISE EXCEPTION 'not_patient_reported' USING ERRCODE = 'P0001'; END IF;
  IF v_row->>'verification_status' <> 'unconfirmed' THEN RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001'; END IF;

  IF p_action = 'confirm' THEN
    v_disp := CASE p_table WHEN 'allergy_intolerances' THEN 'code_display' WHEN 'conditions' THEN 'code_display'
                           WHEN 'patient_immunizations' THEN 'vaccine_name' ELSE 'display_name' END;
    FOR k IN SELECT jsonb_object_keys(v_corr) LOOP
      IF k NOT IN ('code_system','code_code','display','vaccine_code','administered_on')
         OR (k IN ('vaccine_code','administered_on') AND p_table <> 'patient_immunizations')
         OR (k IN ('code_system','code_code') AND p_table NOT IN ('allergy_intolerances','conditions',
               'medication_statements','procedures','family_member_history')) THEN
        RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
      END IF;
    END LOOP;
    v_new := v_row - ARRAY['id','created_at','updated_at','reviewed_by','reviewed_at','version']
      || (v_corr - 'display')
      || CASE WHEN v_corr ? 'display' THEN jsonb_build_object(v_disp, btrim(v_corr->>'display')) ELSE '{}'::jsonb END
      || jsonb_build_object('patient_id', v_root, 'asserter', 'practitioner', 'verification_status', 'confirmed',
                            'derived_from_reported_id', p_row_id)
      -- a note ciphertext is bound to its row (…0137): re-encrypt it for the new row
      || CASE WHEN v_row ? 'note_cipher' THEN jsonb_build_object('note_cipher',
           authz.encrypt_phi(authz.decrypt_phi((v_row->>'note_cipher')::bytea))) ELSE '{}'::jsonb END;
    IF p_table = 'allergy_intolerances' OR p_table = 'conditions' THEN
      v_new := v_new || jsonb_build_object('recorder_user_id', v_uid, 'recorded_date', now());
    ELSE
      v_new := v_new || jsonb_build_object('recorded_by', v_uid);
    END IF;
    IF p_table = 'patient_immunizations' THEN
      v_new := v_new || jsonb_build_object('facility_id', p_facility_id,
        'date_precision', CASE WHEN v_corr ? 'administered_on' THEN 'day' ELSE v_row->>'date_precision' END);
      IF v_new->>'administered_on' IS NULL THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
    END IF;
    BEGIN
      EXECUTE format('INSERT INTO public.%I SELECT * FROM jsonb_populate_record(NULL::public.%I, $1 || jsonb_build_object(''id'', gen_random_uuid(), ''version'', 1, ''created_at'', now(), ''updated_at'', now())) RETURNING id',
                     p_table, p_table)
        INTO v_new_id USING v_new;
    EXCEPTION WHEN foreign_key_violation OR check_violation OR invalid_datetime_format OR datetime_field_overflow THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
    v_status := 'confirmed';
  ELSE
    v_status := CASE p_action WHEN 'refute' THEN 'refuted' ELSE 'entered-in-error' END;
  END IF;
  EXECUTE format('UPDATE public.%I SET verification_status = $1, reviewed_by = $2, reviewed_at = now() WHERE id = $3', p_table)
    USING v_status, v_uid, p_row_id;

  RETURN authz.intake_remember('reconcile_reported_fact', p_request_id,
    jsonb_strip_nulls(jsonb_build_object('action', p_action, 'practitioner_row_id', v_new_id)));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_patient_reported_history(
  p_patient_id uuid, p_facility_id uuid, p_since timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_root   uuid;
  v_since  timestamptz;
  v_shared boolean;
  v_out    jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id)
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE
         AND authz.has_permission('staff.view', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_root := public.patient_root(p_patient_id);
  IF authz.has_patient_access(v_root, 'encounters') IS NOT TRUE AND NOT authz.intake_staff_link(v_root, p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- "Don't share my intake by default": only a team treating the patient right now (open visit here) sees it.
  SELECT s.share_with_future_providers INTO v_shared FROM public.patient_intake_submissions s
  WHERE s.patient_id = v_root ORDER BY s.submitted_at DESC, s.id DESC LIMIT 1;
  IF v_shared IS FALSE AND NOT EXISTS (
       SELECT 1 FROM public.encounters e WHERE e.patient_id = ANY (public.patient_ids(v_root))
         AND e.organization_id = p_facility_id AND e.status = 'in-progress') THEN
    RETURN jsonb_build_object('shared', false, 'sections', '[]'::jsonb);
  END IF;

  v_since := COALESCE(p_since, (SELECT max(COALESCE(e.period_end, e.period_start)) FROM public.encounters e
             WHERE e.patient_id = ANY (public.patient_ids(v_root)) AND e.organization_id = p_facility_id
               AND e.status = 'finished'));

  WITH rows AS (SELECT * FROM authz.intake_reported_rows(v_root)),
  secs AS (
    SELECT r.section, jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'table', r.tbl, 'row_id', r.row_id, 'summary', r.summary, 'verification_status', r.verification_status,
      'protected', r.protected,
      'new_since_last_visit', v_since IS NULL OR r.created_at > v_since,
      'confirmed_by', CASE WHEN r.reviewed_by IS NOT NULL THEN COALESCE(
          NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''), NULLIF(btrim(prof.display_name), ''), 'Clinic staff') END,
      'confirmed_at', r.reviewed_at)) ORDER BY r.created_at DESC) AS items
    FROM rows r
    LEFT JOIN public.practitioners pr ON pr.user_id = r.reviewed_by
    LEFT JOIN public.profiles prof ON prof.id = r.reviewed_by
    WHERE r.verification_status <> 'entered-in-error'
    GROUP BY r.section
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object('key', g.section, 'answers', g.answers,
           'items', COALESCE(s.items, '[]'::jsonb))
           ORDER BY array_position(ARRAY['allergies','medications','conditions','procedures','hospital_stays','family_history',
             'lifestyle','womens_health','vaccinations','access_needs','care_preferences','about_you'], g.section)), '[]'::jsonb)
    INTO v_out
  FROM (SELECT DISTINCT ON (x.section) x.section, x.answers FROM (
          SELECT g.section, g.answers FROM authz.patient_intake_progress g WHERE g.patient_id = v_root
            AND g.section NOT IN ('emergency_contact','documents','review')
          UNION ALL SELECT r.section, '{}'::jsonb FROM rows r) x
        ORDER BY x.section, (x.answers = '{}'::jsonb)) g
  LEFT JOIN secs s ON s.section = g.section;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'patient_intake_progress', NULL, 'READ',
          jsonb_build_object('op', 'list_patient_reported_history', 'patient_id', v_root, 'facility_id', p_facility_id));
  RETURN jsonb_build_object('shared', true, 'sections', v_out);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_deferred_intakes(p_facility_id uuid, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_limit    int := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_after_ts timestamptz;
  v_after_id uuid;
  v_deferred uuid[];
  v_items    jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('patient.register', p_facility_id) IS NOT TRUE
         AND authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_cursor IS NOT NULL THEN
    BEGIN
      v_after_ts := split_part(p_cursor, '|', 1)::timestamptz;
      v_after_id := split_part(p_cursor, '|', 2)::uuid;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.intake_candidates (patient_id uuid, appointment_id uuid, start_time timestamptz,
    arrived boolean, arrived_at timestamptz) ON COMMIT DROP;
  TRUNCATE pg_temp.intake_candidates;
  INSERT INTO pg_temp.intake_candidates
  SELECT DISTINCT ON (root) root, a.id, a.start_time, a.status IN ('arrived','checked-in'),
         CASE WHEN a.status IN ('arrived','checked-in') THEN a.updated_at END
  FROM public.appointments a
  CROSS JOIN LATERAL (SELECT public.patient_root(a.patient_id) AS root) r
  WHERE a.organization_id = p_facility_id AND a.status IN ('booked','arrived','checked-in')
    AND a.start_time >= now() - interval '12 hours' AND a.start_time < now() + interval '7 days'
    AND NOT EXISTS (SELECT 1 FROM public.patient_intake_submissions s WHERE s.patient_id = r.root)
  ORDER BY root, (a.status IN ('arrived','checked-in')) DESC, a.start_time;

  -- When Track 1's onboarding state exists, only patients who chose "my doctor will help me" are listed.
  IF to_regclass('authz.patient_onboarding_state') IS NOT NULL THEN
    EXECUTE 'SELECT COALESCE(array_agg(s.patient_id), ''{}'') FROM authz.patient_onboarding_state s
             WHERE s.path = ''defer_to_clinician'' AND s.patient_id IN (SELECT patient_id FROM pg_temp.intake_candidates)'
      INTO v_deferred;
    DELETE FROM pg_temp.intake_candidates c WHERE NOT (c.patient_id = ANY (v_deferred));
  END IF;

  SELECT COALESCE(jsonb_agg(x.j ORDER BY x.start_time, x.patient_id), '[]'::jsonb) INTO v_items FROM (
    SELECT c.start_time, c.patient_id, jsonb_strip_nulls(jsonb_build_object(
      'patient_id', c.patient_id, 'app_id', p.app_id,
      'display_name', NULLIF(btrim(concat_ws(' ', p.given_name, p.family_name)), ''),
      'appointment_id', c.appointment_id, 'appointment_start', c.start_time, 'arrived_at', c.arrived_at,
      'intake_progress_pct', (SELECT (100 * count(*) FILTER (WHERE g.status IN ('completed','skipped','declined')) / 14)::int
                              FROM authz.patient_intake_progress g WHERE g.patient_id = c.patient_id AND g.section <> 'review'))) AS j
    FROM pg_temp.intake_candidates c JOIN public.patients p ON p.id = c.patient_id
    WHERE v_after_ts IS NULL OR (c.start_time, c.patient_id) > (v_after_ts, v_after_id)
    ORDER BY c.start_time, c.patient_id LIMIT v_limit + 1) x;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'patient_intake_progress', NULL, 'READ',
          jsonb_build_object('op', 'list_deferred_intakes', 'facility_id', p_facility_id,
                             'returned', LEAST(jsonb_array_length(v_items), v_limit)));
  RETURN jsonb_build_object(
    'items', CASE WHEN jsonb_array_length(v_items) > v_limit THEN v_items - v_limit ELSE v_items END,
    'next_cursor', CASE WHEN jsonb_array_length(v_items) > v_limit
      THEN (v_items->(v_limit - 1)->>'appointment_start') || '|' || (v_items->(v_limit - 1)->>'patient_id') END);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.api_get_my_intake(uuid)',
    'public.api_get_patient_intake(uuid, uuid)',
    'public.api_save_intake_section(uuid, text, jsonb, int, uuid)',
    'public.api_set_intake_section_status(uuid, text, text, uuid)',
    'public.api_submit_intake(uuid, text, boolean, uuid)',
    'public.api_reconcile_reported_fact(text, uuid, text, jsonb, uuid, uuid)',
    'public.api_list_patient_reported_history(uuid, uuid, timestamptz)',
    'public.api_list_deferred_intakes(uuid, text, int)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;
