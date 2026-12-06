-- Wave 13 · Track 6 — Lab discovery and patient lab booking (LX01–LX05).
--
-- Patients find verified Wumi labs, see each lab's published test menu (preparation, turnaround and
-- price where the lab publishes them), and book a lab visit or home sample collection, either from a
-- doctor's existing order or, where the lab director and the global switch allow it, on their own.
-- A confirmed booking hands off to the existing accession RPC (…0253) exactly once.
--
-- Depends on: …0042/…0241 (patients, proxy relationships), …0079 (lab order claim), …0207
-- (organizations), …0211 (critical results), …0253 (analyzer policy, specimens, accession).
-- Starts with the frozen wave-13 prelude (WAVE13-CONTRACTS.md §2), byte-for-byte.
-- No test codes, prices, labs or areas are seeded. Both T6 flags start off.

-- ── wave-13 prelude v1 (frozen in WAVE13-CONTRACTS.md §2; do not edit in a track) ──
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

-- ═══════════════════════════════════════════════════════════════════════════════════════════
-- T6 body. Contract: WAVE13-CONTRACTS.md §3.6, §6 (flags lab_self_order, lab_patient_booking).
-- ═══════════════════════════════════════════════════════════════════════════════════════════

-- ── 0. Flags (only T6's own rows) and permissions ─────────────────────────────────────────
INSERT INTO authz.feature_flags (key, enabled, description) VALUES
  ('lab_self_order', false,
   'Global kill switch for patient self-ordered lab tests. Each test also needs the lab director opt-in.'),
  ('lab_patient_booking', false,
   'Patients can book a lab visit or home sample collection from a doctor order or the lab directory.')
ON CONFLICT (key) DO NOTHING;

INSERT INTO authz.permissions (permission, description) VALUES
  ('lab.menu.manage', 'Publish the lab test menu, prices, preparation, self-order opt-in and home collection areas'),
  ('lab.booking.manage', 'See, confirm or decline patient lab bookings and start accession from them')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('lab_admin', 'lab.menu.manage'),
  ('lab_admin', 'lab.booking.manage'),
  ('lab_technician', 'lab.booking.manage')
ON CONFLICT (role, permission) DO NOTHING;

-- ── 1. Tables ─────────────────────────────────────────────────────────────────────────────
-- One row per test per lab. The code is a FK to public.codes (no invented codes, H-4) and the
-- offering can only be listed while the same lab holds an approved, unretired analyzer policy.
CREATE TABLE public.lab_test_offerings (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id               uuid NOT NULL REFERENCES public.facilities(id),
  loinc_system              text NOT NULL DEFAULT 'http://loinc.org' CHECK (loinc_system = 'http://loinc.org'),
  loinc_code                text NOT NULL,
  patient_name              text NOT NULL CHECK (length(btrim(patient_name)) BETWEEN 2 AND 120),
  specimen                  text NOT NULL CHECK (length(btrim(specimen)) BETWEEN 2 AND 80),
  preparation               text CHECK (preparation IS NULL OR length(btrim(preparation)) BETWEEN 3 AND 600),
  turnaround_hours          integer CHECK (turnaround_hours IS NULL OR turnaround_hours BETWEEN 1 AND 2160),
  price_minor               bigint CHECK (price_minor IS NULL OR price_minor BETWEEN 0 AND 100000000),
  currency                  text NOT NULL DEFAULT 'PKR' CHECK (currency ~ '^[A-Z]{3}$'),
  home_collection_available boolean NOT NULL DEFAULT false,
  requires_order            text NOT NULL DEFAULT 'always' CHECK (requires_order IN ('always', 'never', 'lab_policy')),
  -- Per-lab, per-test director opt-in (D-6). Only a test that never needs an order can be self-ordered.
  self_order_enabled        boolean NOT NULL DEFAULT false CHECK (NOT self_order_enabled OR requires_order = 'never'),
  publish_status            text NOT NULL DEFAULT 'draft' CHECK (publish_status IN ('draft', 'published', 'retired')),
  published_at              timestamptz,
  version                   integer NOT NULL DEFAULT 1 CHECK (version >= 1),
  created_by                uuid REFERENCES auth.users(id),
  updated_by                uuid REFERENCES auth.users(id),
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (loinc_system, loinc_code) REFERENCES public.codes(system, code),
  UNIQUE (facility_id, loinc_system, loinc_code)
);
CREATE INDEX lab_test_offerings_listed ON public.lab_test_offerings (loinc_code) WHERE publish_status = 'published';

CREATE TABLE public.lab_home_collection_areas (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  city        text NOT NULL CHECK (length(btrim(city)) BETWEEN 2 AND 80),
  areas       text[] NOT NULL DEFAULT '{}' CHECK (cardinality(areas) <= 100),
  fee_minor   bigint NOT NULL DEFAULT 0 CHECK (fee_minor BETWEEN 0 AND 10000000),
  currency    text NOT NULL DEFAULT 'PKR' CHECK (currency ~ '^[A-Z]{3}$'),
  hours       text CHECK (hours IS NULL OR length(btrim(hours)) BETWEEN 3 AND 120),
  created_by  uuid REFERENCES auth.users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (facility_id, city)
);

CREATE TABLE public.lab_bookings (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id),
  facility_id              uuid NOT NULL REFERENCES public.facilities(id),
  service_request_id       uuid REFERENCES public.service_requests(id),
  -- Snapshot: [{ offering_id, loinc_code, name, specimen, price_minor, currency, service_request_id, claimed_by_booking }]
  offerings                jsonb NOT NULL CHECK (jsonb_typeof(offerings) = 'array' AND jsonb_array_length(offerings) BETWEEN 1 AND 10),
  self_ordered             boolean NOT NULL,
  mode                     text NOT NULL CHECK (mode IN ('walk_in', 'home_collection')),
  slot_start               timestamptz NOT NULL,
  address_cipher           bytea,
  home_collection_fee_minor bigint CHECK (home_collection_fee_minor IS NULL OR home_collection_fee_minor >= 0),
  status                   text NOT NULL DEFAULT 'requested'
                             CHECK (status IN ('requested', 'confirmed', 'collected', 'cancelled', 'no_show')),
  status_reason            text CHECK (status_reason IS NULL OR status_reason IN (
                             'cannot_attend', 'booked_elsewhere', 'no_longer_needed', 'slot_unavailable',
                             'area_not_served', 'test_unavailable', 'order_problem', 'other')),
  decided_by               uuid REFERENCES auth.users(id),
  decided_at               timestamptz,
  specimen_ids             uuid[],
  accessioned_at           timestamptz,
  accession_request_id     uuid,
  booked_by                uuid NOT NULL REFERENCES auth.users(id),
  request_id               uuid NOT NULL,
  version                  integer NOT NULL DEFAULT 1,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  UNIQUE (booked_by, request_id),
  CHECK ((mode = 'home_collection') = (address_cipher IS NOT NULL)),
  CHECK (self_ordered = (service_request_id IS NULL)),
  CHECK ((status = 'collected') = (accessioned_at IS NOT NULL))
);
CREATE INDEX lab_bookings_facility_status ON public.lab_bookings (facility_id, status, slot_start);
CREATE INDEX lab_bookings_patient ON public.lab_bookings (patient_id, created_at DESC);
-- One live booking per doctor order.
CREATE UNIQUE INDEX lab_bookings_one_live_per_order ON public.lab_bookings (service_request_id)
  WHERE service_request_id IS NOT NULL AND status IN ('requested', 'confirmed');

-- Idempotency receipts for the T6 writes (pattern: authz.patient_booking_requests, …0241).
CREATE TABLE authz.lab_request_receipts (
  actor_uid  uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  op         text NOT NULL,
  digest     text NOT NULL,
  result     jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor_uid, request_id)
);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['lab_test_offerings', 'lab_home_collection_areas', 'lab_bookings'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()', t || '_audit', t);
    EXECUTE format('CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write()', t);
  END LOOP;
END $$;
ALTER TABLE authz.lab_request_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.lab_request_receipts FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.lab_request_receipts FROM PUBLIC, anon, authenticated, service_role;

-- ── 2. Internal helpers (not callable by clients) ─────────────────────────────────────────
-- shortcut: the slug is derived from name + id because the facility profile table is T4's
-- (facility_public_profiles.slug); switch this one function to that column after integration.
CREATE FUNCTION authz.lab_public_slug(p_name text, p_id uuid)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT COALESCE(NULLIF(btrim(left(regexp_replace(lower(COALESCE(p_name, '')), '[^a-z0-9]+', '-', 'g'), 60), '-'), ''), 'lab')
         || '-' || right(replace(p_id::text, '-', ''), 8);
$$;

-- An offering is listed only while: published, the lab is an active 'lab' facility of a verified
-- organization (a suspended organization disappears at once, H-7), and the lab holds an approved,
-- in-force, unretired analyzer policy for that LOINC code.
CREATE FUNCTION authz.lab_listed_offerings()
RETURNS SETOF public.lab_test_offerings LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT o.*
  FROM public.lab_test_offerings o
  JOIN public.facilities f ON f.id = o.facility_id AND f.type = 'lab' AND f.status = 'active'
  JOIN public.organizations g ON g.id = f.organization_id AND g.verification_status = 'verified'
  WHERE o.publish_status = 'published'
    AND EXISTS (
      SELECT 1 FROM authz.lab_analyzer_policies p
      WHERE p.facility_id = o.facility_id AND p.loinc_system = o.loinc_system AND p.loinc_code = o.loinc_code
        AND p.approved_at IS NOT NULL AND p.retired_at IS NULL AND p.effective_from <= now());
$$;

CREATE FUNCTION authz.lab_can_act_for_patient(p_patient_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT authz.is_active((SELECT auth.uid())) IS TRUE AND EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = p_patient_id AND p.merged_into IS NULL AND (
      p.user_id = (SELECT auth.uid()) OR EXISTS (
        SELECT 1 FROM public.patient_relationships r
        WHERE r.patient_id = p.id AND r.proxy_user_id = (SELECT auth.uid()) AND r.status = 'active')));
$$;

-- Returns the stored result of an earlier identical call, NULL for a new request, and refuses a
-- reused request id with a different payload. Takes the per-request advisory lock first.
CREATE FUNCTION authz.lab_receipt_get(p_op text, p_request_id uuid, p_digest text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v authz.lab_request_receipts;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('lab-receipt:' || (SELECT auth.uid()) || ':' || p_request_id, 0));
  SELECT * INTO v FROM authz.lab_request_receipts r WHERE r.actor_uid = (SELECT auth.uid()) AND r.request_id = p_request_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF v.op <> p_op OR v.digest <> p_digest THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;
  RETURN v.result || jsonb_build_object('replayed', true);
END;
$$;

CREATE FUNCTION authz.lab_receipt_put(p_op text, p_request_id uuid, p_digest text, p_result jsonb)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO authz.lab_request_receipts (actor_uid, request_id, op, digest, result)
  VALUES ((SELECT auth.uid()), p_request_id, p_op, p_digest, p_result);
  SELECT p_result;
$$;

CREATE FUNCTION authz.lab_digest(p jsonb)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT encode(extensions.digest(convert_to(p::text, 'UTF8'), 'sha256'), 'hex');
$$;

-- Content-free notice to every current lab member of a facility.
CREATE FUNCTION authz.lab_notify_staff(p_facility_id uuid, p_kind text, p_booking_id uuid, p_title text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
  SELECT DISTINCT fm.user_id, p_kind, 'lab_booking', p_booking_id, p_title
  FROM public.facility_memberships fm
  WHERE fm.facility_id = p_facility_id AND fm.role IN ('lab_admin', 'lab_technician')
    AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now());
$$;

-- Give a doctor order back to the pool when a booking that claimed it ends without a specimen.
CREATE FUNCTION authz.lab_release_booking_claims(p_booking public.lab_bookings)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_item jsonb;
BEGIN
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_booking.offerings) LOOP
    IF (v_item->>'claimed_by_booking')::boolean IS TRUE AND v_item->>'service_request_id' IS NOT NULL THEN
      IF p_booking.self_ordered THEN
        UPDATE public.service_requests SET status = 'revoked', updated_at = now()
        WHERE id = (v_item->>'service_request_id')::uuid AND status = 'active'
          AND NOT EXISTS (SELECT 1 FROM authz.lab_specimens s WHERE s.service_request_id = (v_item->>'service_request_id')::uuid);
      ELSE
        UPDATE public.service_requests SET accepted_by = NULL, accepted_by_org = NULL, accepted_at = NULL, updated_at = now()
        WHERE id = (v_item->>'service_request_id')::uuid AND accepted_by_org = p_booking.facility_id
          AND NOT EXISTS (SELECT 1 FROM authz.lab_specimens s WHERE s.service_request_id = (v_item->>'service_request_id')::uuid);
      END IF;
    END IF;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_public_slug(text, uuid), authz.lab_listed_offerings(),
  authz.lab_can_act_for_patient(uuid), authz.lab_receipt_get(text, uuid, text),
  authz.lab_receipt_put(text, uuid, text, jsonb), authz.lab_digest(jsonb),
  authz.lab_notify_staff(uuid, text, uuid, text), authz.lab_release_booking_claims(public.lab_bookings)
  FROM PUBLIC, anon, authenticated;

-- ── 3. Public directory reads (anon + authenticated; server-rendered pages only) ──────────
CREATE FUNCTION public.api_public_search_labs(
  p_query text DEFAULT NULL, p_city text DEFAULT NULL, p_home_collection boolean DEFAULT NULL,
  p_test_code text DEFAULT NULL, p_cursor text DEFAULT NULL, p_limit integer DEFAULT 20, p_client_key text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_open boolean := (SELECT auth.uid()) IS NOT NULL OR authz.feature_enabled('public_directory');
  v_limit integer := COALESCE(p_limit, 20);
  v_offset integer;
  v_q text := NULLIF(btrim(COALESCE(p_query, '')), '');
  v_city text := NULLIF(btrim(COALESCE(p_city, '')), '');
  v_pat text;
  v_items jsonb;
  v_count integer;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    PERFORM authz.rate_limit_public('public_lab_search', p_client_key, 120, 60, 3000);
  ELSE
    PERFORM authz.rate_limit('public_lab_search', 600, 3600);
  END IF;
  IF v_limit NOT BETWEEN 1 AND 50 OR length(COALESCE(v_q, '')) > 80 OR length(COALESCE(v_city, '')) > 80
     OR (p_cursor IS NOT NULL AND p_cursor !~ '^[0-9]{1,5}$')
     OR (p_test_code IS NOT NULL AND p_test_code !~ '^[0-9]{1,7}-[0-9]$') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  -- Signed-out visitors see listings only once the public directory is switched on (flag owned by T4).
  IF NOT v_open THEN
    RETURN jsonb_build_object('items', '[]'::jsonb, 'next_cursor', NULL, 'directory_open', false);
  END IF;
  -- shortcut: an offset cursor; fine while labs number in the hundreds, switch to keyset if that grows.
  v_offset := COALESCE(p_cursor::integer, 0);
  v_pat := '%' || replace(replace(replace(COALESCE(v_q, ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';

  WITH matched AS (
    SELECT o.facility_id, count(*) AS n
    FROM authz.lab_listed_offerings() o
    LEFT JOIN public.codes c ON c.system = o.loinc_system AND c.code = o.loinc_code
    WHERE (p_test_code IS NULL OR o.loinc_code = p_test_code)
      AND (p_home_collection IS NOT TRUE OR o.home_collection_available)
      AND (v_q IS NULL OR o.patient_name ILIKE v_pat OR c.display ILIKE v_pat OR o.loinc_code = v_q
           OR EXISTS (SELECT 1 FROM public.facilities f2 WHERE f2.id = o.facility_id AND f2.name ILIKE v_pat))
    GROUP BY o.facility_id
  ), labs AS (
    SELECT f.id, f.name, f.address, m.n, g.verified_at
    FROM matched m
    JOIN public.facilities f ON f.id = m.facility_id
    JOIN public.organizations g ON g.id = f.organization_id
    WHERE (v_city IS NULL OR f.address->>'city' ILIKE v_city
           OR EXISTS (SELECT 1 FROM public.lab_home_collection_areas a WHERE a.facility_id = f.id AND a.city ILIKE v_city))
      AND (p_home_collection IS NOT TRUE OR EXISTS (
            SELECT 1 FROM public.lab_home_collection_areas a WHERE a.facility_id = f.id
              AND (v_city IS NULL OR a.city ILIKE v_city)))
  ), page AS (
    SELECT * FROM labs ORDER BY (v_city IS NOT NULL AND address->>'city' ILIKE v_city) DESC, name, id
    OFFSET v_offset LIMIT v_limit + 1
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'slug', authz.lab_public_slug(p.name, p.id),
           'name', p.name,
           'area', p.address->>'area',
           'city', p.address->>'city',
           'home_collection', EXISTS (SELECT 1 FROM public.lab_home_collection_areas a WHERE a.facility_id = p.id),
           'tests_matched', p.n,
           'verification', jsonb_build_object('registered_facility', true, 'verified_on', p.verified_at::date))
         ORDER BY (v_city IS NOT NULL AND p.address->>'city' ILIKE v_city) DESC, p.name, p.id), '[]'::jsonb),
         count(*)
    INTO v_items, v_count
  FROM page p;

  IF v_count > v_limit THEN
    v_items := v_items - v_limit;
  END IF;
  RETURN jsonb_build_object('items', v_items,
    'next_cursor', CASE WHEN v_count > v_limit THEN (v_offset + v_limit)::text END,
    'directory_open', true);
END;
$$;

CREATE FUNCTION public.api_public_get_lab(p_slug text, p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_fac public.facilities;
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    PERFORM authz.rate_limit_public('public_lab_profile', p_client_key, 120, 60, 3000);
  ELSE
    PERFORM authz.rate_limit('public_lab_profile', 600, 3600);
  END IF;
  IF p_slug IS NULL OR p_slug !~ '^[a-z0-9-]{3,80}$'
     OR ((SELECT auth.uid()) IS NULL AND NOT authz.feature_enabled('public_directory')) THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;
  -- shortcut: matches the derived slug by scanning listed labs; index it once slugs move to T4's table.
  SELECT f.* INTO v_fac FROM public.facilities f
  WHERE f.id IN (SELECT o.facility_id FROM authz.lab_listed_offerings() o)
    AND authz.lab_public_slug(f.name, f.id) = p_slug
  LIMIT 1;
  IF v_fac.id IS NULL THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;

  SELECT jsonb_build_object(
    'facility_id', v_fac.id,
    'slug', p_slug,
    'name', v_fac.name,
    'address', jsonb_build_object('area', v_fac.address->>'area', 'city', v_fac.address->>'city',
                                  'province', v_fac.address->>'province'),
    -- shortcut: opening hours live on T4's facility profile; null until that lands.
    'hours', NULL,
    'verification', (SELECT jsonb_build_object('registered_facility', true, 'verified_on', g.verified_at::date)
                     FROM public.organizations g WHERE g.id = v_fac.organization_id),
    'home_collection_areas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('city', a.city, 'areas', to_jsonb(a.areas), 'fee_minor', a.fee_minor,
                                          'currency', a.currency, 'hours', a.hours) ORDER BY a.city)
      FROM public.lab_home_collection_areas a WHERE a.facility_id = v_fac.id), '[]'::jsonb),
    'offerings', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'offering_id', o.id, 'name', o.patient_name, 'loinc_code', o.loinc_code, 'specimen', o.specimen,
               'preparation', o.preparation, 'turnaround_hours', o.turnaround_hours,
               'price_minor', o.price_minor, 'currency', CASE WHEN o.price_minor IS NOT NULL THEN o.currency END,
               'home_collection', o.home_collection_available, 'requires_order', o.requires_order,
               'self_order_available', o.self_order_enabled AND authz.feature_enabled('lab_self_order'))
             ORDER BY o.patient_name)
      FROM authz.lab_listed_offerings() o WHERE o.facility_id = v_fac.id), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END;
$$;

-- ── 4. Lab admin: menu and home collection areas ──────────────────────────────────────────
CREATE FUNCTION public.api_lab_get_menu(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.booking.manage');
  PERFORM authz.rate_limit('lab_menu_read', 600, 3600);
  RETURN jsonb_build_object(
    'can_manage', authz.has_permission('lab.menu.manage', p_facility_id),
    'listed', EXISTS (SELECT 1 FROM authz.lab_listed_offerings() o WHERE o.facility_id = p_facility_id),
    'slug', (SELECT authz.lab_public_slug(f.name, f.id) FROM public.facilities f WHERE f.id = p_facility_id),
    'organization_verified', EXISTS (SELECT 1 FROM public.facilities f JOIN public.organizations g ON g.id = f.organization_id
                                     WHERE f.id = p_facility_id AND g.verification_status = 'verified'),
    'self_order_switch_on', authz.feature_enabled('lab_self_order'),
    'patient_booking_switch_on', authz.feature_enabled('lab_patient_booking'),
    'offerings', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'offering_id', o.id, 'loinc_code', o.loinc_code, 'code_display', c.display, 'name', o.patient_name,
        'specimen', o.specimen, 'preparation', o.preparation, 'turnaround_hours', o.turnaround_hours,
        'price_minor', o.price_minor, 'currency', o.currency, 'home_collection_available', o.home_collection_available,
        'requires_order', o.requires_order, 'self_order_enabled', o.self_order_enabled,
        'publish_status', o.publish_status, 'version', o.version,
        'listed', EXISTS (SELECT 1 FROM authz.lab_listed_offerings() l WHERE l.id = o.id)) ORDER BY o.patient_name)
      FROM public.lab_test_offerings o JOIN public.codes c ON c.system = o.loinc_system AND c.code = o.loinc_code
      WHERE o.facility_id = p_facility_id), '[]'::jsonb),
    'approved_tests', COALESCE((
      SELECT jsonb_agg(DISTINCT jsonb_build_object('loinc_code', p.loinc_code, 'display', c.display))
      FROM authz.lab_analyzer_policies p JOIN public.codes c ON c.system = p.loinc_system AND c.code = p.loinc_code
      WHERE p.facility_id = p_facility_id AND p.approved_at IS NOT NULL AND p.retired_at IS NULL), '[]'::jsonb),
    'home_collection_areas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('city', a.city, 'areas', to_jsonb(a.areas), 'fee_minor', a.fee_minor,
                                          'currency', a.currency, 'hours', a.hours) ORDER BY a.city)
      FROM public.lab_home_collection_areas a WHERE a.facility_id = p_facility_id), '[]'::jsonb));
END;
$$;

CREATE FUNCTION public.api_upsert_lab_offering(
  p_facility_id uuid, p_payload jsonb, p_base_version integer, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_prior jsonb;
  v_row public.lab_test_offerings;
  v_id uuid;
  v_code text;
  v_name text; v_specimen text; v_prep text; v_tat integer; v_price bigint; v_currency text;
  v_home boolean; v_requires text; v_self boolean; v_status text;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.menu.manage');
  IF p_request_id IS NULL OR p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object'
     OR NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id AND f.type = 'lab') THEN
    RAISE EXCEPTION 'invalid_offering_field' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_facility_id, p_payload, p_base_version));
  v_prior := authz.lab_receipt_get('upsert_lab_offering', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  BEGIN
    v_id       := NULLIF(p_payload->>'offering_id', '')::uuid;
    v_code     := btrim(p_payload->>'loinc_code');
    v_name     := NULLIF(btrim(p_payload->>'name'), '');
    v_specimen := NULLIF(btrim(p_payload->>'specimen'), '');
    v_prep     := NULLIF(btrim(COALESCE(p_payload->>'preparation', '')), '');
    v_tat      := NULLIF(p_payload->>'turnaround_hours', '')::integer;
    v_price    := NULLIF(p_payload->>'price_minor', '')::bigint;
    v_currency := COALESCE(NULLIF(upper(btrim(p_payload->>'currency')), ''), 'PKR');
    v_home     := COALESCE((p_payload->>'home_collection_available')::boolean, false);
    v_requires := COALESCE(NULLIF(p_payload->>'requires_order', ''), 'always');
    v_self     := COALESCE((p_payload->>'self_order_enabled')::boolean, false);
    v_status   := COALESCE(NULLIF(p_payload->>'publish_status', ''), 'draft');
  EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'invalid_offering_field' USING ERRCODE = 'P0001';
  END;
  IF v_name IS NULL OR length(v_name) > 120 OR length(v_name) < 2
     OR v_specimen IS NULL OR length(v_specimen) NOT BETWEEN 2 AND 80
     OR length(COALESCE(v_prep, 'xxx')) NOT BETWEEN 3 AND 600
     OR (v_tat IS NOT NULL AND v_tat NOT BETWEEN 1 AND 2160)
     OR (v_price IS NOT NULL AND v_price NOT BETWEEN 0 AND 100000000)
     OR v_currency !~ '^[A-Z]{3}$'
     OR v_requires NOT IN ('always', 'never', 'lab_policy')
     OR (v_self AND v_requires <> 'never')
     OR v_status NOT IN ('draft', 'published', 'retired') THEN
    RAISE EXCEPTION 'invalid_offering_field' USING ERRCODE = 'P0001';
  END IF;

  IF v_id IS NULL THEN
    IF v_code IS NULL OR NOT EXISTS (SELECT 1 FROM public.codes c WHERE c.system = 'http://loinc.org' AND c.code = v_code)
       OR COALESCE(p_base_version, 0) <> 0 THEN
      RAISE EXCEPTION 'invalid_offering_field' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM public.lab_test_offerings o WHERE o.facility_id = p_facility_id AND o.loinc_code = v_code) THEN
      RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT o.* INTO v_row FROM public.lab_test_offerings o WHERE o.id = v_id AND o.facility_id = p_facility_id FOR UPDATE;
    IF v_row.id IS NULL OR (v_code IS NOT NULL AND v_code <> v_row.loinc_code) THEN
      RAISE EXCEPTION 'invalid_offering_field' USING ERRCODE = 'P0001';
    END IF;
    IF p_base_version IS DISTINCT FROM v_row.version THEN
      RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
    END IF;
    v_code := v_row.loinc_code;
  END IF;

  IF v_status = 'published' AND NOT EXISTS (
       SELECT 1 FROM authz.lab_analyzer_policies p
       WHERE p.facility_id = p_facility_id AND p.loinc_code = v_code
         AND p.approved_at IS NOT NULL AND p.retired_at IS NULL) THEN
    RAISE EXCEPTION 'no_approved_analyzer_policy' USING ERRCODE = 'P0001';
  END IF;

  IF v_id IS NULL THEN
    INSERT INTO public.lab_test_offerings (facility_id, loinc_code, patient_name, specimen, preparation, turnaround_hours,
      price_minor, currency, home_collection_available, requires_order, self_order_enabled, publish_status, published_at,
      created_by, updated_by)
    VALUES (p_facility_id, v_code, v_name, v_specimen, v_prep, v_tat, v_price, v_currency, v_home, v_requires, v_self,
      v_status, CASE WHEN v_status = 'published' THEN now() END, v_uid, v_uid)
    RETURNING * INTO v_row;
  ELSE
    UPDATE public.lab_test_offerings SET patient_name = v_name, specimen = v_specimen, preparation = v_prep,
      turnaround_hours = v_tat, price_minor = v_price, currency = v_currency, home_collection_available = v_home,
      requires_order = v_requires, self_order_enabled = v_self, publish_status = v_status,
      published_at = CASE WHEN v_status = 'published' THEN COALESCE(published_at, now()) END,
      version = version + 1, updated_by = v_uid, updated_at = now()
    WHERE id = v_row.id
    RETURNING * INTO v_row;
  END IF;

  RETURN authz.lab_receipt_put('upsert_lab_offering', p_request_id, v_digest,
    jsonb_build_object('offering_id', v_row.id, 'version', v_row.version, 'publish_status', v_row.publish_status));
END;
$$;

CREATE FUNCTION public.api_set_lab_home_collection_areas(p_facility_id uuid, p_areas jsonb, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_digest text;
  v_prior jsonb;
  v_item jsonb;
  v_count integer := 0;
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.menu.manage');
  IF p_request_id IS NULL OR p_areas IS NULL OR jsonb_typeof(p_areas) <> 'array' OR jsonb_array_length(p_areas) > 50 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_facility_id, p_areas));
  v_prior := authz.lab_receipt_get('set_lab_home_collection_areas', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  DELETE FROM public.lab_home_collection_areas WHERE facility_id = p_facility_id;
  BEGIN
    FOR v_item IN SELECT value FROM jsonb_array_elements(p_areas) LOOP
      IF jsonb_typeof(v_item) <> 'object' OR jsonb_typeof(COALESCE(v_item->'areas', '[]'::jsonb)) <> 'array' THEN
        RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
      END IF;
      INSERT INTO public.lab_home_collection_areas (facility_id, city, areas, fee_minor, currency, hours, created_by)
      VALUES (p_facility_id, btrim(v_item->>'city'),
        ARRAY(SELECT btrim(a) FROM jsonb_array_elements_text(COALESCE(v_item->'areas', '[]'::jsonb)) a
              WHERE length(btrim(a)) BETWEEN 2 AND 80),
        COALESCE(NULLIF(v_item->>'fee_minor', '')::bigint, 0),
        COALESCE(NULLIF(upper(btrim(v_item->>'currency')), ''), 'PKR'),
        NULLIF(btrim(COALESCE(v_item->>'hours', '')), ''),
        (SELECT auth.uid()));
      v_count := v_count + 1;
    END LOOP;
  EXCEPTION WHEN check_violation OR not_null_violation OR unique_violation OR invalid_text_representation
            OR numeric_value_out_of_range THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END;
  RETURN authz.lab_receipt_put('set_lab_home_collection_areas', p_request_id, v_digest, jsonb_build_object('count', v_count));
END;
$$;

-- ── 5. Patient: pending orders, book, cancel, my bookings ─────────────────────────────────
CREATE FUNCTION public.api_list_my_pending_lab_orders(p_patient_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_patient uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('patient_lab_orders', 300, 3600);
  v_patient := COALESCE(p_patient_id, (SELECT p.id FROM public.patients p
                                        WHERE p.user_id = (SELECT auth.uid()) AND p.merged_into IS NULL));
  IF v_patient IS NULL THEN
    RETURN jsonb_build_object('items', '[]'::jsonb);
  END IF;
  IF NOT authz.lab_can_act_for_patient(v_patient) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('patient_id', v_patient, 'items', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'service_request_id', sr.id,
      'test_display', COALESCE(sr.code_display, c.display),
      'loinc_code', CASE WHEN sr.code_system = 'http://loinc.org' THEN sr.code_code END,
      'ordered_by', NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''),
      'ordered_at', sr.authored_on,
      'priority', sr.priority,
      'target_lab', (SELECT jsonb_build_object('slug', authz.lab_public_slug(f.name, f.id), 'name', f.name, 'facility_id', f.id)
                     FROM public.service_request_targets t JOIN public.facilities f ON f.id = t.target_id
                     WHERE t.service_request_id = sr.id AND t.target_type = 'lab' AND sr.visibility_scope <> 'global'
                     ORDER BY f.name LIMIT 1),
      'booking', (SELECT jsonb_build_object('booking_id', b.id, 'status', b.status)
                  FROM public.lab_bookings b WHERE b.service_request_id = sr.id AND b.status IN ('requested', 'confirmed')))
      ORDER BY sr.authored_on DESC)
    FROM public.service_requests sr
    LEFT JOIN public.codes c ON c.system = sr.code_system AND c.code = sr.code_code
    LEFT JOIN public.practitioners pr ON pr.id = sr.requester_id
    WHERE sr.patient_id = v_patient AND sr.fulfillment_actor = 'lab' AND sr.status = 'active'
      AND COALESCE(sr.fhir_extensions->>'wumi_origin', '') <> 'patient_self_order'
      AND NOT EXISTS (SELECT 1 FROM authz.lab_specimens s WHERE s.service_request_id = sr.id)), '[]'::jsonb));
END;
$$;

CREATE FUNCTION public.api_book_lab_visit(
  p_patient_id uuid, p_facility_id uuid, p_offering_ids uuid[], p_service_request_id uuid,
  p_mode text, p_slot_start timestamptz, p_address jsonb, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_prior jsonb;
  v_sr public.service_requests;
  v_ids uuid[];
  v_items jsonb;
  v_n integer;
  v_area public.lab_home_collection_areas;
  v_addr jsonb;
  v_id uuid := gen_random_uuid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_patient_id IS NULL OR NOT authz.lab_can_act_for_patient(p_patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT authz.feature_enabled('lab_patient_booking') THEN
    RAISE EXCEPTION 'feature_disabled' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_facility_id IS NULL OR p_mode IS NULL OR p_mode NOT IN ('walk_in', 'home_collection')
     OR p_slot_start IS NULL OR NOT isfinite(p_slot_start)
     OR p_slot_start < now() - interval '5 minutes' OR p_slot_start > now() + interval '30 days'
     OR cardinality(COALESCE(p_offering_ids, '{}')) > 10 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_patient_id, p_facility_id, p_offering_ids, p_service_request_id,
                                                 p_mode, p_slot_start, p_address));
  v_prior := authz.lab_receipt_get('book_lab_visit', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  IF NOT EXISTS (SELECT 1 FROM authz.lab_listed_offerings() o WHERE o.facility_id = p_facility_id) THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF p_service_request_id IS NOT NULL THEN
    -- A doctor's order: it must be this patient's, still open, not yet collected, and takeable by this lab.
    SELECT sr.* INTO v_sr FROM public.service_requests sr
    WHERE sr.id = p_service_request_id AND sr.patient_id = p_patient_id AND sr.fulfillment_actor = 'lab'
      AND sr.status = 'active' AND (sr.accepted_by_org IS NULL OR sr.accepted_by_org = p_facility_id)
      AND (sr.visibility_scope = 'global' OR EXISTS (
            SELECT 1 FROM public.service_request_targets t
            WHERE t.service_request_id = sr.id AND t.target_type = 'lab' AND t.target_id = p_facility_id))
      AND NOT EXISTS (SELECT 1 FROM authz.lab_specimens s WHERE s.service_request_id = sr.id);
    IF v_sr.id IS NULL THEN
      RAISE EXCEPTION 'order_not_bookable' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM public.lab_bookings b WHERE b.service_request_id = v_sr.id AND b.status IN ('requested', 'confirmed')) THEN
      RAISE EXCEPTION 'order_already_booked' USING ERRCODE = 'P0001';
    END IF;
    SELECT array_agg(o.id) INTO v_ids FROM authz.lab_listed_offerings() o
    WHERE o.facility_id = p_facility_id AND o.loinc_system = v_sr.code_system AND o.loinc_code = v_sr.code_code;
    IF v_ids IS NULL THEN
      RAISE EXCEPTION 'test_not_offered' USING ERRCODE = 'P0001';
    END IF;
    IF cardinality(COALESCE(p_offering_ids, '{}')) > 0 AND p_offering_ids::uuid[] <> v_ids THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT array_agg(DISTINCT x) INTO v_ids FROM unnest(p_offering_ids) x;
    IF v_ids IS NULL THEN
      RAISE EXCEPTION 'order_required' USING ERRCODE = 'P0001';
    END IF;
    SELECT count(*) INTO v_n FROM authz.lab_listed_offerings() o WHERE o.facility_id = p_facility_id AND o.id = ANY (v_ids);
    IF v_n <> cardinality(v_ids) THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    -- No doctor's order: only tests that never need one, and only when the lab director and the
    -- global switch both allow self-ordering (D-6).
    IF EXISTS (SELECT 1 FROM public.lab_test_offerings o WHERE o.id = ANY (v_ids) AND o.requires_order <> 'never') THEN
      RAISE EXCEPTION 'order_required' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.feature_enabled('lab_self_order')
       OR EXISTS (SELECT 1 FROM public.lab_test_offerings o WHERE o.id = ANY (v_ids) AND NOT o.self_order_enabled) THEN
      RAISE EXCEPTION 'self_order_disabled' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_mode = 'home_collection' THEN
    IF p_address IS NULL OR jsonb_typeof(p_address) <> 'object'
       OR length(btrim(COALESCE(p_address->>'line1', ''))) NOT BETWEEN 5 AND 200
       OR length(btrim(COALESCE(p_address->>'city', ''))) NOT BETWEEN 2 AND 80
       OR length(btrim(COALESCE(p_address->>'contact_phone', ''))) NOT BETWEEN 7 AND 20 THEN
      RAISE EXCEPTION 'address_required' USING ERRCODE = 'P0001';
    END IF;
    SELECT a.* INTO v_area FROM public.lab_home_collection_areas a
    WHERE a.facility_id = p_facility_id AND lower(a.city) = lower(btrim(p_address->>'city'))
      AND (cardinality(a.areas) = 0 OR EXISTS (SELECT 1 FROM unnest(a.areas) x WHERE lower(x) = lower(btrim(COALESCE(p_address->>'area', '')))));
    IF v_area.id IS NULL
       OR EXISTS (SELECT 1 FROM public.lab_test_offerings o WHERE o.id = ANY (v_ids) AND NOT o.home_collection_available) THEN
      RAISE EXCEPTION 'home_collection_unavailable' USING ERRCODE = 'P0001';
    END IF;
    v_addr := jsonb_build_object('line1', btrim(p_address->>'line1'), 'area', NULLIF(btrim(COALESCE(p_address->>'area', '')), ''),
      'city', btrim(p_address->>'city'), 'landmark', NULLIF(left(btrim(COALESCE(p_address->>'landmark', '')), 120), ''),
      'contact_phone', btrim(p_address->>'contact_phone'));
  ELSIF p_address IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT jsonb_agg(jsonb_build_object('offering_id', o.id, 'loinc_code', o.loinc_code, 'name', o.patient_name,
           'specimen', o.specimen, 'price_minor', o.price_minor, 'currency', o.currency,
           'service_request_id', v_sr.id, 'claimed_by_booking', false) ORDER BY o.patient_name)
    INTO v_items
  FROM public.lab_test_offerings o WHERE o.id = ANY (v_ids);

  INSERT INTO public.lab_bookings (id, patient_id, facility_id, service_request_id, offerings, self_ordered, mode,
    slot_start, address_cipher, home_collection_fee_minor, booked_by, request_id)
  VALUES (v_id, p_patient_id, p_facility_id, v_sr.id, v_items, v_sr.id IS NULL, p_mode, p_slot_start,
    CASE WHEN v_addr IS NOT NULL THEN authz.encrypt_phi_bound(v_addr::text, 'lab_booking_address:' || v_id) END,
    v_area.fee_minor, v_uid, p_request_id);

  PERFORM authz.lab_notify_staff(p_facility_id, 'lab_booking_requested', v_id, 'New lab booking request');
  RETURN authz.lab_receipt_put('book_lab_visit', p_request_id, v_digest,
    jsonb_build_object('booking_id', v_id, 'status', 'requested'));
END;
$$;

CREATE FUNCTION public.api_cancel_lab_booking(p_booking_id uuid, p_reason text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_b public.lab_bookings;
  v_digest text;
  v_prior jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_booking_id IS NULL OR p_request_id IS NULL
     OR COALESCE(p_reason, 'other') NOT IN ('cannot_attend', 'booked_elsewhere', 'no_longer_needed', 'other') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT b.* INTO v_b FROM public.lab_bookings b WHERE b.id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL OR NOT authz.lab_can_act_for_patient(v_b.patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_booking_id, p_reason));
  v_prior := authz.lab_receipt_get('cancel_lab_booking', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF v_b.status NOT IN ('requested', 'confirmed') THEN
    RAISE EXCEPTION 'booking_not_cancellable' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.lab_bookings SET status = 'cancelled', status_reason = COALESCE(p_reason, 'other'),
    decided_by = (SELECT auth.uid()), decided_at = now(), version = version + 1, updated_at = now()
  WHERE id = v_b.id;
  PERFORM authz.lab_release_booking_claims(v_b);
  IF v_b.status = 'confirmed' THEN
    PERFORM authz.lab_notify_staff(v_b.facility_id, 'lab_booking_cancelled', v_b.id, 'A lab booking was cancelled');
  END IF;
  RETURN authz.lab_receipt_put('cancel_lab_booking', p_request_id, v_digest, jsonb_build_object('status', 'cancelled'));
END;
$$;

CREATE FUNCTION public.api_list_my_lab_bookings(p_patient_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_patient uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('patient_lab_bookings', 300, 3600);
  v_patient := COALESCE(p_patient_id, (SELECT p.id FROM public.patients p
                                        WHERE p.user_id = (SELECT auth.uid()) AND p.merged_into IS NULL));
  IF v_patient IS NULL THEN
    RETURN jsonb_build_object('items', '[]'::jsonb, 'booking_open', authz.feature_enabled('lab_patient_booking'));
  END IF;
  IF NOT authz.lab_can_act_for_patient(v_patient) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('patient_id', v_patient, 'booking_open', authz.feature_enabled('lab_patient_booking'),
    'items', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'booking_id', b.id, 'status', b.status, 'status_reason', b.status_reason, 'mode', b.mode,
      'slot_start', b.slot_start, 'created_at', b.created_at, 'self_ordered', b.self_ordered,
      'home_collection_fee_minor', b.home_collection_fee_minor,
      'lab', jsonb_build_object('name', f.name, 'slug', authz.lab_public_slug(f.name, f.id), 'timezone', f.timezone),
      'tests', (SELECT jsonb_agg(jsonb_build_object('name', i->>'name', 'specimen', i->>'specimen',
                  'price_minor', (i->>'price_minor')::bigint, 'currency', i->>'currency',
                  'result', (SELECT jsonb_build_object('status', dr.status, 'issued_at', dr.issued_at)
                             FROM public.diagnostic_reports dr
                             WHERE dr.service_request_id = (i->>'service_request_id')::uuid
                               AND dr.status IN ('final', 'amended', 'corrected')
                             ORDER BY dr.issued_at DESC NULLS LAST LIMIT 1)))
                FROM jsonb_array_elements(b.offerings) i),
      -- A released critical value on a test with no ordering doctor: the patient is told to seek care
      -- (no interpretation). On a doctor's order, the doctor owns the call-back (…0211).
      'needs_prompt_care', b.self_ordered AND EXISTS (
        SELECT 1 FROM public.lab_critical_alerts a, jsonb_array_elements(b.offerings) i
        WHERE a.service_request_id = (i->>'service_request_id')::uuid)) ORDER BY b.slot_start DESC)
    FROM public.lab_bookings b JOIN public.facilities f ON f.id = b.facility_id
    WHERE b.patient_id = v_patient), '[]'::jsonb));
END;
$$;

-- ── 6. Lab staff: bookings, confirm, accession hand-off ───────────────────────────────────
CREATE FUNCTION public.api_lab_list_bookings(
  p_facility_id uuid, p_status text DEFAULT NULL, p_cursor text DEFAULT NULL, p_limit integer DEFAULT 50
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_limit integer := COALESCE(p_limit, 50);
  v_offset integer;
  v_items jsonb;
  v_count integer;
  v_rows uuid[];
BEGIN
  PERFORM authz.require_lab_governance_access(p_facility_id, 'lab.booking.manage');
  PERFORM authz.rate_limit('lab_booking_read', 600, 3600);
  IF v_limit NOT BETWEEN 1 AND 100 OR (p_cursor IS NOT NULL AND p_cursor !~ '^[0-9]{1,5}$')
     OR (p_status IS NOT NULL AND p_status NOT IN ('requested', 'confirmed', 'collected', 'cancelled', 'no_show')) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_offset := COALESCE(p_cursor::integer, 0);

  WITH page AS (
    SELECT b.* FROM public.lab_bookings b
    WHERE b.facility_id = p_facility_id AND (p_status IS NULL OR b.status = p_status)
    ORDER BY CASE WHEN b.status IN ('requested', 'confirmed') THEN 0 ELSE 1 END, b.slot_start, b.id
    OFFSET v_offset LIMIT v_limit + 1
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'booking_id', b.id, 'status', b.status, 'status_reason', b.status_reason, 'mode', b.mode,
      'slot_start', b.slot_start, 'created_at', b.created_at, 'self_ordered', b.self_ordered,
      'version', b.version, 'accessioned', b.accessioned_at IS NOT NULL, 'specimen_ids', to_jsonb(b.specimen_ids),
      'patient', jsonb_build_object('display_name', NULLIF(btrim(concat_ws(' ', p.given_name, p.family_name)), ''),
                                    'app_id', p.app_id, 'birth_year', extract(year FROM p.birth_date)::int),
      'tests', (SELECT jsonb_agg(jsonb_build_object('name', i->>'name', 'loinc_code', i->>'loinc_code', 'specimen', i->>'specimen'))
                FROM jsonb_array_elements(b.offerings) i),
      'order', CASE WHEN b.service_request_id IS NOT NULL THEN jsonb_build_object('service_request_id', b.service_request_id,
                 'ordered_by', (SELECT NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), '')
                                FROM public.service_requests sr JOIN public.practitioners pr ON pr.id = sr.requester_id
                                WHERE sr.id = b.service_request_id)) END,
      -- The home address is decrypted only for this lab, only while the visit is still ahead.
      'address', CASE WHEN b.mode = 'home_collection' AND b.status IN ('requested', 'confirmed')
                   THEN authz.decrypt_phi_bound(b.address_cipher, 'lab_booking_address:' || b.id)::jsonb END)
      ORDER BY CASE WHEN b.status IN ('requested', 'confirmed') THEN 0 ELSE 1 END, b.slot_start, b.id), '[]'::jsonb),
    count(*),
    array_agg(b.id) FILTER (WHERE b.mode = 'home_collection' AND b.status IN ('requested', 'confirmed'))
  INTO v_items, v_count, v_rows
  FROM page b JOIN public.patients p ON p.id = b.patient_id;

  IF v_rows IS NOT NULL THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    SELECT (SELECT auth.uid()), authz.current_role_at(p_facility_id), 'lab_bookings', r, 'READ',
           jsonb_build_object('op', 'lab_booking_address_read')
    FROM unnest(v_rows) r;
  END IF;
  IF v_count > v_limit THEN
    v_items := v_items - v_limit;
  END IF;
  RETURN jsonb_build_object('items', v_items,
    'next_cursor', CASE WHEN v_count > v_limit THEN (v_offset + v_limit)::text END);
END;
$$;

CREATE FUNCTION public.api_lab_confirm_booking(p_booking_id uuid, p_decision text, p_reason text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_b public.lab_bookings;
  v_digest text;
  v_prior jsonb;
  v_items jsonb := '[]'::jsonb;
  v_item jsonb;
  v_sr uuid;
  v_claim jsonb;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT b.* INTO v_b FROM public.lab_bookings b WHERE b.id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.require_lab_governance_access(v_b.facility_id, 'lab.booking.manage');
  IF p_request_id IS NULL OR p_decision IS NULL OR p_decision NOT IN ('confirm', 'decline', 'no_show') THEN
    RAISE EXCEPTION 'invalid_decision' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision = 'decline' AND COALESCE(p_reason, '') NOT IN
       ('slot_unavailable', 'area_not_served', 'test_unavailable', 'order_problem', 'other') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_booking_id, p_decision, p_reason));
  v_prior := authz.lab_receipt_get('lab_confirm_booking', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF (p_decision IN ('confirm', 'decline') AND v_b.status <> 'requested')
     OR (p_decision = 'no_show' AND v_b.status <> 'confirmed') THEN
    RAISE EXCEPTION 'booking_not_pending' USING ERRCODE = 'P0001';
  END IF;

  IF p_decision = 'confirm' THEN
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_b.offerings) LOOP
      IF v_b.self_ordered THEN
        -- A self-ordered test gets its own order, already held by this lab, so the existing
        -- accession, report and critical-result paths apply unchanged (…0211, …0253).
        INSERT INTO public.service_requests (patient_id, organization_id, status, intent, code_system, code_code,
          code_display, priority, fulfillment_actor, accepted_by, accepted_by_org, accepted_at, visibility_scope, fhir_extensions)
        SELECT v_b.patient_id, v_b.facility_id, 'active', 'order', 'http://loinc.org', v_item->>'loinc_code',
          c.display, 'routine', 'lab', v_uid, v_b.facility_id, now(), 'named',
          jsonb_build_object('wumi_origin', 'patient_self_order', 'lab_booking_id', v_b.id)
        FROM public.codes c WHERE c.system = 'http://loinc.org' AND c.code = v_item->>'loinc_code'
        RETURNING id INTO v_sr;
        v_item := v_item || jsonb_build_object('service_request_id', v_sr, 'claimed_by_booking', true);
      ELSE
        IF NOT EXISTS (SELECT 1 FROM public.service_requests sr WHERE sr.id = v_b.service_request_id
                         AND sr.status = 'active' AND sr.accepted_by_org = v_b.facility_id) THEN
          v_claim := public.api_accept_service_request_unbudgeted(v_b.service_request_id, v_b.facility_id);
          IF (v_claim->>'claimed')::boolean IS NOT TRUE THEN
            RAISE EXCEPTION 'order_not_bookable' USING ERRCODE = 'P0001';
          END IF;
          v_item := v_item || jsonb_build_object('claimed_by_booking', true);
        END IF;
      END IF;
      v_items := v_items || jsonb_build_array(v_item);
    END LOOP;
    v_status := 'confirmed';
    UPDATE public.lab_bookings SET status = v_status, offerings = v_items, decided_by = v_uid, decided_at = now(),
      version = version + 1, updated_at = now() WHERE id = v_b.id;
  ELSE
    v_status := CASE p_decision WHEN 'decline' THEN 'cancelled' ELSE 'no_show' END;
    UPDATE public.lab_bookings SET status = v_status, status_reason = CASE WHEN p_decision = 'decline' THEN p_reason END,
      decided_by = v_uid, decided_at = now(), version = version + 1, updated_at = now() WHERE id = v_b.id;
    PERFORM authz.lab_release_booking_claims(v_b);
  END IF;

  INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
  VALUES (v_b.booked_by, 'lab_booking_' || v_status, 'lab_booking', v_b.id,
          CASE v_status WHEN 'confirmed' THEN 'Your lab booking is confirmed'
                        WHEN 'cancelled' THEN 'The lab could not take your booking'
                        ELSE 'Your lab visit was marked as missed' END);
  RETURN authz.lab_receipt_put('lab_confirm_booking', p_request_id, v_digest, jsonb_build_object('status', v_status));
END;
$$;

CREATE FUNCTION public.api_lab_start_accession_from_booking(p_booking_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_b public.lab_bookings;
  v_item jsonb;
  v_res jsonb;
  v_ids uuid[] := '{}';
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT b.* INTO v_b FROM public.lab_bookings b WHERE b.id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.require_lab_governance_access(v_b.facility_id, 'lab.booking.manage');
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF v_b.accessioned_at IS NOT NULL THEN
    IF v_b.accession_request_id = p_request_id THEN
      RETURN jsonb_build_object('specimen_ids', to_jsonb(v_b.specimen_ids), 'replayed', true);
    END IF;
    RAISE EXCEPTION 'already_accessioned' USING ERRCODE = 'P0001';
  END IF;
  IF v_b.status <> 'confirmed' THEN
    RAISE EXCEPTION 'booking_not_confirmed' USING ERRCODE = 'P0001';
  END IF;

  -- One specimen per test, through the existing accession RPC (its own checks, rate limit and
  -- idempotency on a request id derived from the booking, so nothing is entered twice).
  FOR v_item IN SELECT value FROM jsonb_array_elements(v_b.offerings) ORDER BY value->>'offering_id' LOOP
    v_res := public.api_accession_lab_specimen(
      v_b.facility_id, (v_item->>'service_request_id')::uuid,
      'WB' || upper(left(md5(v_b.id::text || ':' || (v_item->>'offering_id')), 12)),
      v_item->>'specimen', now(),
      md5('lab_booking_accession:' || v_b.id || ':' || (v_item->>'offering_id'))::uuid);
    v_ids := v_ids || (v_res->>'specimen_id')::uuid;
  END LOOP;

  UPDATE public.lab_bookings SET status = 'collected', specimen_ids = v_ids, accessioned_at = now(),
    accession_request_id = p_request_id, version = version + 1, updated_at = now()
  WHERE id = v_b.id;
  RETURN jsonb_build_object('specimen_ids', to_jsonb(v_ids), 'replayed', false);
END;
$$;

-- ── 7. Critical results on self-ordered tests ─────────────────────────────────────────────
-- The existing path (…0211) already raises the alert at the lab (the order's organization) and
-- escalates it there. With no ordering doctor, the patient is also told, content-free, to seek care.
CREATE FUNCTION authz.notify_patient_self_ordered_critical()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
  SELECT p.user_id, 'lab_result_needs_care', 'lab_booking',
         (sr.fhir_extensions->>'lab_booking_id')::uuid,
         'A lab result needs prompt medical attention. Contact a doctor today.'
  FROM public.service_requests sr JOIN public.patients p ON p.id = sr.patient_id
  WHERE sr.id = NEW.service_request_id AND sr.fhir_extensions->>'wumi_origin' = 'patient_self_order'
    AND p.user_id IS NOT NULL;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.notify_patient_self_ordered_critical() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER trg_lab_critical_alerts_self_order_notice
  AFTER INSERT ON public.lab_critical_alerts
  FOR EACH ROW EXECUTE FUNCTION authz.notify_patient_self_ordered_critical();

-- ── 8. Grants ─────────────────────────────────────────────────────────────────────────────
REVOKE ALL ON FUNCTION
  public.api_public_search_labs(text, text, boolean, text, text, integer, text),
  public.api_public_get_lab(text, text),
  public.api_lab_get_menu(uuid),
  public.api_upsert_lab_offering(uuid, jsonb, integer, uuid),
  public.api_set_lab_home_collection_areas(uuid, jsonb, uuid),
  public.api_list_my_pending_lab_orders(uuid),
  public.api_book_lab_visit(uuid, uuid, uuid[], uuid, text, timestamptz, jsonb, uuid),
  public.api_cancel_lab_booking(uuid, text, uuid),
  public.api_list_my_lab_bookings(uuid),
  public.api_lab_list_bookings(uuid, text, text, integer),
  public.api_lab_confirm_booking(uuid, text, text, uuid),
  public.api_lab_start_accession_from_booking(uuid, uuid)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.api_public_search_labs(text, text, boolean, text, text, integer, text),
  public.api_public_get_lab(text, text)
TO anon, authenticated;
GRANT EXECUTE ON FUNCTION
  public.api_lab_get_menu(uuid),
  public.api_upsert_lab_offering(uuid, jsonb, integer, uuid),
  public.api_set_lab_home_collection_areas(uuid, jsonb, uuid),
  public.api_list_my_pending_lab_orders(uuid),
  public.api_book_lab_visit(uuid, uuid, uuid[], uuid, text, timestamptz, jsonb, uuid),
  public.api_cancel_lab_booking(uuid, text, uuid),
  public.api_list_my_lab_bookings(uuid),
  public.api_lab_list_bookings(uuid, text, text, integer),
  public.api_lab_confirm_booking(uuid, text, text, uuid),
  public.api_lab_start_accession_from_booking(uuid, uuid)
TO authenticated;
