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
-- WAVE 13 · TRACK 4 · Public care directory and profiles
-- Contract: WAVE13-CONTRACTS.md §3.4 (frozen 2026-12-07). Master prompt §9.
--
-- What this adds
--   • public.facility_public_profiles: the opt-in public face of a clinic or hospital.
--   • Anon-callable reads (api_public_search_care, api_public_get_practitioner,
--     api_public_get_facility, api_public_get_slots, api_public_directory_sitemap) that return
--     ONLY allow-listed, non-PHI keys for listings that are published AND verified AND active.
--   • Super-admin moderation (api_list_directory_moderation, api_publish_listing) on aal2,
--     with an append-only moderation log and recorded licence evidence for facilities.
--   • Facility-admin editing (api_get_my_facility_public_profile, api_update_facility_public_profile,
--     api_submit_facility_for_publication).
--
-- Reads Track 3's tables (public.practitioner_profiles, authz.practitioner_verification_requests,
-- public.organizations.kind) ONLY inside plpgsql bodies, which bind at call time. This migration
-- therefore applies with or without …000263; the RPCs need 263 at run time (as integrated).
--
-- Honesty rules built in (H-7, RESEARCH Q6): no ratings, no AI or paid ranking, no patient data,
-- no staff personal contact details. Order = availability bucket, then area/city match, then
-- name. Listing text is screened for PMDC Code of Ethics reg. 31 claims ("best", "No. 1", cure
-- guarantees, success rates). A suspended or expired practitioner, a suspended organization or
-- an inactive facility drops out on the very next request because every read re-checks it.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ── 1. Flags (T4 rows only) ─────────────────────────────────────────────────────────────────
INSERT INTO authz.feature_flags (key, enabled, description) VALUES
  ('public_directory', false,
   'Public care directory pages and anon directory reads. Off = pages say Coming soon and are noindex.'),
  -- Founder decision D-5 is pending. Off (today) = a fee shows unless the practitioner hid it.
  -- On = a fee shows only when the practitioner explicitly chose to show it (show_fee = true).
  ('directory_fees_opt_in_only', false,
   'Directory fees: off = shown unless hidden (D-5 contract default); on = shown only after explicit opt-in.')
ON CONFLICT (key) DO NOTHING;

-- ── 2. Permission for facility admins ───────────────────────────────────────────────────────
INSERT INTO authz.permissions (permission, description) VALUES
  ('directory.profile.manage', 'Edit and submit the facility public directory profile')
ON CONFLICT (permission) DO NOTHING;
INSERT INTO authz.role_permissions (role, permission) VALUES
  ('clinic_admin', 'directory.profile.manage'),
  ('hospital_admin', 'directory.profile.manage'),
  ('lab_admin', 'directory.profile.manage')
ON CONFLICT (role, permission) DO NOTHING;

-- ── 3. Facility public profile ──────────────────────────────────────────────────────────────
-- Free text here is public by design (the facility chose to publish it) and holds no PHI, so it
-- is stored plain rather than through authz.encrypt_phi; it is screened and moderated instead.
CREATE TABLE public.facility_public_profiles (
  facility_id       uuid PRIMARY KEY REFERENCES public.facilities(id) ON DELETE CASCADE,
  id                uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE, -- authz.audit_row() keys on NEW.id
  slug              text NOT NULL UNIQUE
                    CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' AND length(slug) BETWEEN 3 AND 80),
  description       text CHECK (description IS NULL OR length(description) <= 1200),
  photos            text[] NOT NULL DEFAULT '{}' CHECK (cardinality(photos) <= 6),
  services          jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(services) = 'array'),
  hours             jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(hours) = 'object'),
  map_pin           jsonb CHECK (map_pin IS NULL OR jsonb_typeof(map_pin) = 'object'),
  appointment_phone text CHECK (appointment_phone IS NULL OR appointment_phone ~ '^\+92[0-9]{9,10}$'),
  departments       jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(departments) = 'array'),
  publish_status    text NOT NULL DEFAULT 'draft'
                    CHECK (publish_status IN ('draft', 'pending_review', 'published', 'unpublished', 'suspended')),
  submitted_at      timestamptz,
  published_at      timestamptz,
  version           int NOT NULL DEFAULT 1 CHECK (version >= 1),
  updated_by        uuid REFERENCES auth.users(id),
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_facility_public_profiles_status ON public.facility_public_profiles (publish_status, submitted_at);
ALTER TABLE public.facility_public_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.facility_public_profiles FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.facility_public_profiles FROM PUBLIC, anon, authenticated;
CREATE TRIGGER facility_public_profiles_audit AFTER INSERT OR UPDATE OR DELETE ON public.facility_public_profiles
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.facility_public_profiles
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- ── 4. Moderation log (append-only) and write-idempotency ledger ────────────────────────────
CREATE TABLE authz.directory_moderation_events (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  listing_kind text NOT NULL CHECK (listing_kind IN ('practitioner', 'facility')),
  listing_id   uuid NOT NULL,
  decision     text NOT NULL CHECK (decision IN ('publish', 'unpublish', 'reject')),
  from_status  text NOT NULL,
  to_status    text NOT NULL,
  reason       text CHECK (reason IS NULL OR length(reason) BETWEEN 3 AND 500),
  evidence     jsonb NOT NULL DEFAULT '{}'::jsonb,
  actor_uid    uuid NOT NULL REFERENCES auth.users(id),
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_directory_moderation_events_listing ON authz.directory_moderation_events (listing_kind, listing_id, created_at DESC);
ALTER TABLE authz.directory_moderation_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.directory_moderation_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.directory_moderation_events FROM PUBLIC, anon, authenticated;
CREATE TRIGGER directory_moderation_events_audit AFTER INSERT OR UPDATE OR DELETE ON authz.directory_moderation_events
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.directory_refuse_change()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'append_only' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_refuse_change() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER directory_moderation_events_append_only BEFORE UPDATE OR DELETE ON authz.directory_moderation_events
  FOR EACH ROW EXECUTE FUNCTION authz.directory_refuse_change();

-- Replays of a write with the same (caller, p_request_id) return the first result unchanged.
-- Unaudited like public.rate_limit_counters: it holds request ids and result echoes, no content.
CREATE TABLE authz.directory_write_requests (
  actor_uid  uuid NOT NULL,
  request_id uuid NOT NULL,
  operation  text NOT NULL,
  result     jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor_uid, request_id)
);
ALTER TABLE authz.directory_write_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.directory_write_requests FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.directory_write_requests FROM PUBLIC, anon, authenticated;

-- ── 5. Internal helpers (authz, never granted to clients) ───────────────────────────────────
CREATE FUNCTION authz.directory_replay(p_operation text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row authz.directory_write_requests%ROWTYPE;
BEGIN
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('directory-write:' || v_uid || ':' || p_request_id, 0));
  SELECT * INTO v_row FROM authz.directory_write_requests r
   WHERE r.actor_uid = v_uid AND r.request_id = p_request_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF v_row.operation <> p_operation THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'request_id_reused';
  END IF;
  RETURN v_row.result;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_replay(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.directory_remember(p_operation text, p_request_id uuid, p_result jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  INSERT INTO authz.directory_write_requests (actor_uid, request_id, operation, result)
  VALUES ((SELECT auth.uid()), p_request_id, p_operation, p_result);
  RETURN p_result;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_remember(text, uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- Super-admin (global membership) on an aal2 session. Contract codes: not_authorized, aal2_required.
CREATE FUNCTION authz.directory_require_moderator()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF authz.is_active(v_uid) IS NOT TRUE OR NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid AND fm.facility_id IS NULL AND fm.role = 'super_admin'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') <> 'aal2' THEN
    RAISE EXCEPTION 'aal2_required' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_require_moderator() FROM PUBLIC, anon, authenticated;

-- PMDC Code of Ethics reg. 31 screen: quality claims, comparisons and cure guarantees (RESEARCH Q6).
-- shortcut: an English word list; Urdu copy and paraphrases pass it, so moderation stays the real gate.
CREATE FUNCTION authz.directory_has_prohibited_claim(p_text text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT COALESCE(lower(p_text), '') ~ (
    '(\mbest\M|\mno\.? ?1\M|\mnumber one\M|#1|\mtop[- ]rated\M|\mtop[- ]ranked\M|\mleading\M'
    || '|\mguarantee[sd]?\M|\mguaranteed\M|100 ?%|\msuccess rates?\M|\mcure rates?\M|\mcheapest\M'
    || '|\mfinest\M|\mworld[- ]class\M|\maward[- ]winning\M|\mmost trusted\M|\munmatched\M|\munrivall?ed\M'
    || '|\mpermanent cure\M|\mmiracle\M)'
  );
$$;
REVOKE ALL ON FUNCTION authz.directory_has_prohibited_claim(text) FROM PUBLIC, anon, authenticated;

-- A facility can be listed: active, an appointment-taking type the directory covers, and (if it
-- belongs to an organization) that organization is verified. Suspension of either hides it.
CREATE FUNCTION authz.directory_facility_ok(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.facilities f
    LEFT JOIN public.organizations o ON o.id = f.organization_id
    WHERE f.id = p_facility_id AND f.status = 'active'
      AND (f.organization_id IS NULL OR o.verification_status = 'verified')
  );
$$;
REVOKE ALL ON FUNCTION authz.directory_facility_ok(uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.directory_facility_listable(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.facility_public_profiles fp
    JOIN public.facilities f ON f.id = fp.facility_id
    WHERE fp.facility_id = p_facility_id AND fp.publish_status = 'published'
      AND f.type IN ('clinic', 'dental', 'hospital')
  ) AND authz.directory_facility_ok(p_facility_id);
$$;
REVOKE ALL ON FUNCTION authz.directory_facility_listable(uuid) FROM PUBLIC, anon, authenticated;

-- The practitioner's current approved, unexpired verification (Track 3), newest first.
CREATE FUNCTION authz.directory_practitioner_verification(p_practitioner_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v jsonb;
BEGIN
  SELECT jsonb_build_object('practice_type', vr.practice_type, 'pmdc_registration_no', vr.pmdc_registration_no,
                            'verified_on', (vr.decided_at AT TIME ZONE 'Asia/Karachi')::date,
                            'expires_at', vr.expires_at)
    INTO v
  FROM public.practitioners pr
  JOIN authz.practitioner_verification_requests vr ON vr.user_id = pr.user_id
  WHERE pr.id = p_practitioner_id AND vr.status = 'approved'
    -- expires_at is the register validity DATE (Track 3): valid through that day, Pakistan time
    AND (vr.expires_at IS NULL OR vr.expires_at >= (now() AT TIME ZONE 'Asia/Karachi')::date)
  ORDER BY vr.decided_at DESC NULLS LAST
  LIMIT 1;
  RETURN v;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_practitioner_verification(uuid) FROM PUBLIC, anon, authenticated;

-- Everything except the publish state: an active practitioner on an active account with an
-- approved, unexpired PMDC verification. Moderation needs this half on its own.
CREATE FUNCTION authz.directory_practitioner_verified(p_practitioner_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.practitioners pr
    WHERE pr.id = p_practitioner_id AND pr.active AND authz.is_active(pr.user_id) IS TRUE
  ) AND authz.directory_practitioner_verification(p_practitioner_id) IS NOT NULL;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_practitioner_verified(uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.directory_practitioner_listable(p_practitioner_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.practitioner_profiles pp
    WHERE pp.practitioner_id = p_practitioner_id AND pp.publish_status = 'published'
  ) AND authz.directory_practitioner_verified(p_practitioner_id);
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_practitioner_listable(uuid) FROM PUBLIC, anon, authenticated;

-- Facilities where a practitioner can be booked today: active published hours there, the
-- facility takes appointments and passes directory_facility_ok. Solo practice first, then name.
CREATE FUNCTION authz.directory_booking_facilities(p_practitioner_id uuid)
RETURNS TABLE (facility_id uuid, name text, area text, city text, province text, zone text,
               solo boolean, listed boolean, slug text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN QUERY
  SELECT f.id, f.name, NULLIF(btrim(f.address ->> 'area'), ''), NULLIF(btrim(f.address ->> 'city'), ''),
         NULLIF(btrim(f.address ->> 'province'), ''), f.timezone,
         COALESCE(o.kind = 'solo_practice', false),
         authz.directory_facility_listable(f.id), fp.slug
  FROM public.facilities f
  LEFT JOIN public.organizations o ON o.id = f.organization_id
  LEFT JOIN public.facility_public_profiles fp ON fp.facility_id = f.id
  WHERE f.booking_mode IN ('appointments', 'both')
    AND authz.directory_facility_ok(f.id)
    AND authz.practitioner_takes_appointments(p_practitioner_id, f.id)
  ORDER BY COALESCE(o.kind = 'solo_practice', false) DESC, f.name, f.id;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_booking_facilities(uuid) FROM PUBLIC, anon, authenticated;

-- Free slots for one practitioner at one facility on one local date. Mirrors
-- api_get_available_slots_unbudgeted (same grid, bookable and past gates, same overlap rule)
-- but returns only untaken windows and nothing about the bookings themselves.
CREATE FUNCTION authz.directory_free_slots(p_practitioner_id uuid, p_facility_id uuid, p_date date)
RETURNS TABLE (slot_start timestamptz, slot_end timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_zone text := authz.facility_zone(p_facility_id);
  v_start timestamp;
  v_n int;
  v_inst timestamptz;
  v_end timestamptz;
  w record;
BEGIN
  FOR w IN SELECT * FROM authz.resolve_day_rules(p_practitioner_id, p_facility_id, p_date) LOOP
    v_start := (p_date + w.win_start)::timestamp;
    v_n := floor(EXTRACT(EPOCH FROM ((p_date + w.win_end)::timestamp - v_start)) / (w.win_slot_minutes * 60.0))::int;
    FOR v_k IN 0 .. v_n - 1 LOOP
      v_inst := (v_start + ((v_k * w.win_slot_minutes) || ' minutes')::interval) AT TIME ZONE v_zone;
      v_end := v_inst + (w.win_slot_minutes || ' minutes')::interval;
      CONTINUE WHEN NOT authz.is_bookable_window(p_practitioner_id, p_facility_id, v_inst, v_end);
      CONTINUE WHEN authz.is_past_window(v_inst);
      CONTINUE WHEN EXISTS (
        SELECT 1 FROM public.appointments a
        WHERE a.practitioner_id = p_practitioner_id AND NOT a.is_overbook
          AND a.status IN ('booked', 'arrived', 'fulfilled')
          AND a.start_time IS NOT NULL AND a.end_time IS NOT NULL
          AND tstzrange(a.start_time, a.end_time, '[)') && tstzrange(v_inst, v_end, '[)'));
      slot_start := v_inst;
      slot_end := v_end;
      RETURN NEXT;
    END LOOP;
  END LOOP;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_free_slots(uuid, uuid, date) FROM PUBLIC, anon, authenticated;

-- Next free slot within 14 local days, optionally at one facility.
-- shortcut: computed per request (14 days x facilities x slots); add a cached next-slot column
-- refreshed by the automation worker once listings reach the hundreds.
CREATE FUNCTION authz.directory_next_slot(p_practitioner_id uuid, p_facility_id uuid DEFAULT NULL)
RETURNS timestamptz LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_best timestamptz;
  v_found timestamptz;
  f record;
BEGIN
  FOR d IN 0 .. 13 LOOP
    FOR f IN SELECT bf.facility_id, bf.zone FROM authz.directory_booking_facilities(p_practitioner_id) bf
             WHERE p_facility_id IS NULL OR bf.facility_id = p_facility_id LOOP
      SELECT min(s.slot_start) INTO v_found
      FROM authz.directory_free_slots(p_practitioner_id, f.facility_id, (now() AT TIME ZONE f.zone)::date + d) s;
      IF v_found IS NOT NULL AND (v_best IS NULL OR v_found < v_best) THEN v_best := v_found; END IF;
    END LOOP;
    IF v_best IS NOT NULL THEN RETURN v_best; END IF;
  END LOOP;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_next_slot(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Coarse bucket in Pakistan time: today, tomorrow, this_week (2-6 days), later (7-13), null.
CREATE FUNCTION authz.directory_slot_bucket(p_at timestamptz)
RETURNS text LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT CASE
    WHEN p_at IS NULL THEN NULL
    WHEN (p_at AT TIME ZONE 'Asia/Karachi')::date - (now() AT TIME ZONE 'Asia/Karachi')::date <= 0 THEN 'today'
    WHEN (p_at AT TIME ZONE 'Asia/Karachi')::date - (now() AT TIME ZONE 'Asia/Karachi')::date = 1 THEN 'tomorrow'
    WHEN (p_at AT TIME ZONE 'Asia/Karachi')::date - (now() AT TIME ZONE 'Asia/Karachi')::date <= 6 THEN 'this_week'
    ELSE 'later'
  END;
$$;
REVOKE ALL ON FUNCTION authz.directory_slot_bucket(timestamptz) FROM PUBLIC, anon, authenticated;

-- Public photo URL relative to the Supabase project URL; only well-formed directory-public paths.
CREATE FUNCTION authz.directory_photo_url(p_path text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE WHEN p_path ~ '^(practitioners|facilities)/[0-9a-f-]{36}/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$'
              THEN '/storage/v1/object/public/directory-public/' || p_path END;
$$;
REVOKE ALL ON FUNCTION authz.directory_photo_url(text) FROM PUBLIC, anon, authenticated;

-- The one card shape (contract §3.4: exactly these keys) for a practitioner.
CREATE FUNCTION authz.directory_practitioner_card(p_practitioner_id uuid, p_next timestamptz)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_ver jsonb := authz.directory_practitioner_verification(p_practitioner_id);
  v_fee_opt_in boolean := authz.feature_enabled('directory_fees_opt_in_only');
  v_card jsonb;
BEGIN
  SELECT jsonb_build_object(
    'kind', CASE WHEN v_ver ->> 'practice_type' = 'dental' THEN 'dentist' ELSE 'doctor' END,
    'slug', pp.slug,
    'display_name', pp.display_name,
    'title', pp.title,
    'photo_url', authz.directory_photo_url(pp.photo_path),
    'specialties', COALESCE((
       SELECT jsonb_agg(jsonb_build_object('code', s.code, 'display', s.display) ORDER BY ps.is_primary DESC, s.display)
       FROM public.practitioner_specialties ps JOIN public.specialties s ON s.code = ps.specialty_code AND s.active
       WHERE ps.practitioner_id = p_practitioner_id), '[]'::jsonb),
    'practice_name', bf.name,
    'area', bf.area,
    'city', bf.city,
    'fee', CASE WHEN pp.fee_minor IS NOT NULL AND pp.fee_currency IS NOT NULL
                 AND COALESCE(pp.show_fee, NOT v_fee_opt_in)
                THEN jsonb_build_object('amount_minor', pp.fee_minor, 'currency', pp.fee_currency) END,
    'consultation_modes', to_jsonb(COALESCE(pp.consultation_modes, '{}'::text[])),
    'languages', to_jsonb(COALESCE(pp.languages, '{}'::text[])),
    'next_available', authz.directory_slot_bucket(p_next),
    'verification', CASE WHEN v_ver IS NOT NULL THEN jsonb_build_object(
                      'pmdc_verified', true,
                      'pmdc_registration_no', v_ver ->> 'pmdc_registration_no',
                      'verified_on', v_ver -> 'verified_on') END,
    'practice_label', CASE WHEN bf.solo THEN 'solo_practice' END)
  INTO v_card
  FROM public.practitioner_profiles pp
  LEFT JOIN LATERAL (SELECT * FROM authz.directory_booking_facilities(p_practitioner_id) LIMIT 1) bf ON true
  WHERE pp.practitioner_id = p_practitioner_id;
  RETURN v_card;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_practitioner_card(uuid, timestamptz) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.directory_facility_card(p_facility_id uuid, p_next timestamptz)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'kind', CASE WHEN f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END,
    'slug', fp.slug,
    'display_name', f.name,
    'title', NULL,
    'photo_url', authz.directory_photo_url(fp.photos[1]),
    'specialties', COALESCE((
       SELECT jsonb_agg(DISTINCT jsonb_build_object('code', s.code, 'display', s.display))
       FROM public.practitioner_availability pa
       JOIN public.practitioner_specialties ps ON ps.practitioner_id = pa.practitioner_id
       JOIN public.specialties s ON s.code = ps.specialty_code AND s.active
       WHERE pa.organization_id = f.id AND pa.active
         AND authz.directory_practitioner_listable(pa.practitioner_id)), '[]'::jsonb),
    'practice_name', NULL,
    'area', NULLIF(btrim(f.address ->> 'area'), ''),
    'city', NULLIF(btrim(f.address ->> 'city'), ''),
    'fee', NULL,
    'consultation_modes', '["in_person"]'::jsonb,
    'languages', '[]'::jsonb,
    'next_available', authz.directory_slot_bucket(p_next),
    'verification', NULL,
    'practice_label', NULL)
  FROM public.facilities f JOIN public.facility_public_profiles fp ON fp.facility_id = f.id
  WHERE f.id = p_facility_id;
$$;
REVOKE ALL ON FUNCTION authz.directory_facility_card(uuid, timestamptz) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.directory_public_gate(p_bucket text, p_client_key text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT authz.feature_enabled('public_directory') THEN
    RAISE EXCEPTION 'feature_disabled' USING ERRCODE = 'P0001';
  END IF;
  -- Signed-out callers are limited here (by hashed client key plus a global ceiling); signed-in
  -- callers are limited by authz.rate_limit in each RPC body, which the …0158 coverage gate checks.
  IF (SELECT auth.uid()) IS NULL THEN
    PERFORM authz.rate_limit_public(p_bucket, p_client_key, 120, 60, 3000);
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_public_gate(text, text) FROM PUBLIC, anon, authenticated;

-- ── 6. Public reads (anon + authenticated) ──────────────────────────────────────────────────
CREATE FUNCTION public.api_public_search_care(
  p_query text DEFAULT NULL, p_specialty_code text DEFAULT NULL, p_city text DEFAULT NULL,
  p_kind text DEFAULT NULL, p_mode text DEFAULT NULL, p_gender text DEFAULT NULL,
  p_language text DEFAULT NULL, p_available_within_days int DEFAULT NULL,
  p_cursor text DEFAULT NULL, p_limit int DEFAULT 20, p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_q text := lower(btrim(COALESCE(p_query, '')));
  v_city text := lower(btrim(COALESCE(p_city, '')));
  v_lang text := lower(btrim(COALESCE(p_language, '')));
  v_like text;
  v_offset int := 0;
  v_limit int := COALESCE(p_limit, 20);
  v_rows jsonb;
  v_total int;
BEGIN
  PERFORM authz.directory_public_gate('public_directory_search', p_client_key);
  IF (SELECT auth.uid()) IS NOT NULL THEN PERFORM authz.rate_limit('public_directory_search', 120, 60); END IF;

  IF length(v_q) = 1 OR length(v_q) > 80 OR length(v_city) > 60 OR length(v_lang) > 40
     OR (p_kind IS NOT NULL AND p_kind NOT IN ('doctor', 'dentist', 'clinic', 'hospital'))
     OR (p_mode IS NOT NULL AND p_mode NOT IN ('in_person', 'video'))
     OR (p_gender IS NOT NULL AND p_gender NOT IN ('female', 'male'))
     OR (p_available_within_days IS NOT NULL AND p_available_within_days NOT BETWEEN 0 AND 13)
     OR (p_specialty_code IS NOT NULL AND p_specialty_code !~ '^[a-z0-9]+(-[a-z0-9]+)*$')
     OR v_limit NOT BETWEEN 1 AND 50
     OR (p_cursor IS NOT NULL AND p_cursor !~ '^[0-9]{1,4}$') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_offset := COALESCE(p_cursor::int, 0);
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  WITH prac AS (
    SELECT pr.id, pp.display_name, pp.slug,
           authz.directory_practitioner_verification(pr.id) ->> 'practice_type' AS practice_type
    FROM public.practitioners pr
    JOIN public.practitioner_profiles pp ON pp.practitioner_id = pr.id
    WHERE pp.publish_status = 'published'
      AND (p_gender IS NULL OR pp.gender = p_gender)
      AND (v_lang = '' OR EXISTS (SELECT 1 FROM unnest(pp.languages) l WHERE lower(l) = v_lang))
      AND (p_mode IS NULL OR p_mode = ANY (pp.consultation_modes))
      AND (p_specialty_code IS NULL OR EXISTS (SELECT 1 FROM public.practitioner_specialties ps
                                               WHERE ps.practitioner_id = pr.id AND ps.specialty_code = p_specialty_code))
      AND authz.directory_practitioner_listable(pr.id)
  ), prac_rows AS (
    SELECT p.id, p.display_name, p.slug,
           CASE WHEN p.practice_type = 'dental' THEN 'dentist' ELSE 'doctor' END AS kind,
           -- 0 = the place typed is the practice's area, 1 = its city (contract: city/area match)
           -- (a verified, published practitioner with no hours yet still lists when no place is given)
           CASE WHEN v_city = '' THEN 1 ELSE
           (SELECT min(CASE WHEN lower(bf.area) = v_city THEN 0 ELSE 1 END)
              FROM authz.directory_booking_facilities(p.id) bf
             WHERE lower(bf.area) = v_city OR lower(bf.city) = v_city) END AS place_rank,
           (SELECT bool_or(v_q = '' OR lower(bf.name) LIKE v_like ESCAPE '\')
              FROM authz.directory_booking_facilities(p.id) bf) AS place_name_hit
    FROM prac p
  ), prac_hits AS (
    SELECT r.*, authz.directory_next_slot(r.id) AS next_at
    FROM prac_rows r
    WHERE (p_kind IS NULL OR r.kind = p_kind)
      AND r.place_rank IS NOT NULL
      AND (v_q = '' OR lower(r.display_name) LIKE v_like ESCAPE '\' OR r.place_name_hit
           OR EXISTS (SELECT 1 FROM public.practitioner_specialties ps JOIN public.specialties s ON s.code = ps.specialty_code
                      WHERE ps.practitioner_id = r.id
                        AND (lower(s.display) LIKE v_like ESCAPE '\'
                             OR EXISTS (SELECT 1 FROM unnest(s.aliases) a WHERE a LIKE v_like ESCAPE '\'))))
  ), fac_hits AS (
    SELECT f.id, f.name AS display_name, fp.slug,
           CASE WHEN f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END AS kind,
           CASE WHEN lower(f.address ->> 'area') = v_city THEN 0 ELSE 1 END AS place_rank,
           (SELECT min(authz.directory_next_slot(pa.practitioner_id, f.id))
              FROM (SELECT DISTINCT pa2.practitioner_id FROM public.practitioner_availability pa2
                    WHERE pa2.organization_id = f.id AND pa2.active) pa
             WHERE authz.directory_practitioner_listable(pa.practitioner_id)) AS next_at
    FROM public.facility_public_profiles fp
    JOIN public.facilities f ON f.id = fp.facility_id
    WHERE fp.publish_status = 'published'
      AND p_gender IS NULL AND v_lang = '' AND (p_mode IS NULL OR p_mode = 'in_person')
      AND (p_kind IS NULL OR p_kind = CASE WHEN f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END)
      AND (v_city = '' OR lower(f.address ->> 'area') = v_city OR lower(f.address ->> 'city') = v_city)
      AND authz.directory_facility_listable(f.id)
      AND (v_q = '' OR lower(f.name) LIKE v_like ESCAPE '\'
           OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(fp.services) sv WHERE lower(sv) LIKE v_like ESCAPE '\')
           OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(fp.departments) dp WHERE lower(dp) LIKE v_like ESCAPE '\'))
      AND (p_specialty_code IS NULL OR EXISTS (
            SELECT 1 FROM public.practitioner_availability pa JOIN public.practitioner_specialties ps ON ps.practitioner_id = pa.practitioner_id
            WHERE pa.organization_id = f.id AND pa.active AND ps.specialty_code = p_specialty_code
              AND authz.directory_practitioner_listable(pa.practitioner_id)))
  ), all_hits AS (
    SELECT 'practitioner' AS src, id, display_name, slug, place_rank, next_at FROM prac_hits
    UNION ALL
    SELECT 'facility', id, display_name, slug, place_rank, next_at FROM fac_hits
  ), ranked AS (
    SELECT h.*, row_number() OVER (ORDER BY
             CASE authz.directory_slot_bucket(h.next_at) WHEN 'today' THEN 0 WHEN 'tomorrow' THEN 1
                  WHEN 'this_week' THEN 2 WHEN 'later' THEN 3 ELSE 4 END,
             h.place_rank, lower(h.display_name), h.slug) AS rn
    FROM all_hits h
    WHERE p_available_within_days IS NULL
       OR (h.next_at IS NOT NULL AND (h.next_at AT TIME ZONE 'Asia/Karachi')::date
                                     - (now() AT TIME ZONE 'Asia/Karachi')::date <= p_available_within_days)
  )
  SELECT (SELECT count(*) FROM ranked)::int,
         COALESCE((SELECT jsonb_agg(CASE WHEN r.src = 'practitioner'
                                         THEN authz.directory_practitioner_card(r.id, r.next_at)
                                         ELSE authz.directory_facility_card(r.id, r.next_at) END ORDER BY r.rn)
                   FROM ranked r WHERE r.rn > v_offset AND r.rn <= v_offset + v_limit), '[]'::jsonb)
    INTO v_total, v_rows;

  RETURN jsonb_build_object('items', v_rows,
    'next_cursor', CASE WHEN v_total > v_offset + v_limit AND v_offset + v_limit <= 9999
                        THEN (v_offset + v_limit)::text END);
END;
$$;
REVOKE ALL ON FUNCTION public.api_public_search_care(text, text, text, text, text, text, text, int, text, int, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_public_search_care(text, text, text, text, text, text, text, int, text, int, text) TO anon, authenticated;

CREATE FUNCTION public.api_public_get_practitioner(p_slug text, p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid;
  v_card jsonb;
  v_extra jsonb;
BEGIN
  PERFORM authz.directory_public_gate('public_directory_profile', p_client_key);
  IF (SELECT auth.uid()) IS NOT NULL THEN PERFORM authz.rate_limit('public_directory_profile', 120, 60); END IF;
  SELECT pp.practitioner_id INTO v_id FROM public.practitioner_profiles pp
   WHERE pp.slug = lower(btrim(COALESCE(p_slug, ''))) AND pp.publish_status = 'published';
  IF v_id IS NULL OR NOT authz.directory_practitioner_listable(v_id) THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;

  v_card := authz.directory_practitioner_card(v_id, authz.directory_next_slot(v_id));
  SELECT jsonb_build_object(
    'bio', pp.bio,
    'qualifications', COALESCE((
       SELECT jsonb_agg(jsonb_build_object('degree', q ->> 'degree', 'institution', q ->> 'institution',
                                           'year', q -> 'year'))
       FROM jsonb_array_elements(CASE WHEN jsonb_typeof(pp.qualifications) = 'array' THEN pp.qualifications ELSE '[]' END) q),
       '[]'::jsonb),
    'affiliations', COALESCE((
       SELECT jsonb_agg(jsonb_build_object('kind', CASE WHEN f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END,
                                           'slug', bf.slug, 'name', bf.name, 'area', bf.area, 'city', bf.city))
       FROM authz.directory_booking_facilities(v_id) bf JOIN public.facilities f ON f.id = bf.facility_id
       WHERE bf.listed), '[]'::jsonb),
    'years_in_practice', pp.years_in_practice,
    -- facility_ids is the contract key; facilities (name and place) is additive so the booking
    -- page can label the choice without a second, authenticated lookup.
    'booking', jsonb_build_object(
       'practitioner_id', v_id,
       'facility_ids', COALESCE((SELECT jsonb_agg(bf.facility_id) FROM authz.directory_booking_facilities(v_id) bf), '[]'::jsonb),
       'facilities', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', bf.facility_id, 'name', bf.name,
                                                                    'area', bf.area, 'city', bf.city, 'slug', bf.slug))
                               FROM authz.directory_booking_facilities(v_id) bf), '[]'::jsonb)))
  INTO v_extra
  FROM public.practitioner_profiles pp WHERE pp.practitioner_id = v_id;
  RETURN v_card || v_extra;
END;
$$;
REVOKE ALL ON FUNCTION public.api_public_get_practitioner(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_public_get_practitioner(text, text) TO anon, authenticated;

CREATE FUNCTION public.api_public_get_facility(p_slug text, p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_fp public.facility_public_profiles%ROWTYPE;
  v_f public.facilities%ROWTYPE;
  v jsonb;
BEGIN
  PERFORM authz.directory_public_gate('public_directory_profile', p_client_key);
  IF (SELECT auth.uid()) IS NOT NULL THEN PERFORM authz.rate_limit('public_directory_profile', 120, 60); END IF;
  SELECT * INTO v_fp FROM public.facility_public_profiles fp
   WHERE fp.slug = lower(btrim(COALESCE(p_slug, ''))) AND fp.publish_status = 'published';
  IF NOT FOUND OR NOT authz.directory_facility_listable(v_fp.facility_id) THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_f FROM public.facilities WHERE id = v_fp.facility_id;

  v := jsonb_build_object(
    'kind', CASE WHEN v_f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END,
    'slug', v_fp.slug,
    'name', v_f.name,
    'description', v_fp.description,
    'photos', COALESCE((SELECT jsonb_agg(u) FROM unnest(v_fp.photos) p, authz.directory_photo_url(p) u WHERE u IS NOT NULL), '[]'::jsonb),
    'services', v_fp.services,
    'hours', v_fp.hours,
    'address', jsonb_build_object('area', NULLIF(btrim(v_f.address ->> 'area'), ''),
                                  'city', NULLIF(btrim(v_f.address ->> 'city'), ''),
                                  'province', NULLIF(btrim(v_f.address ->> 'province'), '')),
    'practitioners', COALESCE((
       SELECT jsonb_agg(authz.directory_practitioner_card(p.practitioner_id, authz.directory_next_slot(p.practitioner_id))
                        ORDER BY p.display_name)
       FROM (SELECT DISTINCT pa.practitioner_id, pp.display_name
               FROM public.practitioner_availability pa
               JOIN public.practitioner_profiles pp ON pp.practitioner_id = pa.practitioner_id
              WHERE pa.organization_id = v_f.id AND pa.active) p
       WHERE authz.directory_practitioner_listable(p.practitioner_id)
         AND EXISTS (SELECT 1 FROM authz.directory_booking_facilities(p.practitioner_id) bf WHERE bf.facility_id = v_f.id)),
       '[]'::jsonb));
  IF v_fp.map_pin IS NOT NULL THEN v := v || jsonb_build_object('map_pin', v_fp.map_pin); END IF;
  IF v_fp.appointment_phone IS NOT NULL THEN v := v || jsonb_build_object('appointment_phone', v_fp.appointment_phone); END IF;
  IF v_f.type = 'hospital' AND jsonb_array_length(v_fp.departments) > 0 THEN
    v := v || jsonb_build_object('departments', v_fp.departments);
  END IF;
  RETURN v;
END;
$$;
REVOKE ALL ON FUNCTION public.api_public_get_facility(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_public_get_facility(text, text) TO anon, authenticated;

CREATE FUNCTION public.api_public_get_slots(
  p_practitioner_id uuid, p_facility_id uuid, p_from date, p_to date, p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_today date := (now() AT TIME ZONE 'Asia/Karachi')::date;
  v_days jsonb := '[]'::jsonb;
BEGIN
  PERFORM authz.directory_public_gate('public_directory_slots', p_client_key);
  IF (SELECT auth.uid()) IS NOT NULL THEN PERFORM authz.rate_limit('public_directory_slots', 120, 60); END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 13
     OR p_from < v_today - 1 OR p_to > v_today + 90 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_practitioner_id IS NULL OR p_facility_id IS NULL
     OR NOT authz.directory_practitioner_listable(p_practitioner_id)
     OR NOT EXISTS (SELECT 1 FROM authz.directory_booking_facilities(p_practitioner_id) bf
                    WHERE bf.facility_id = p_facility_id) THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;

  FOR d IN 0 .. (p_to - p_from) LOOP
    v_days := v_days || jsonb_build_array(jsonb_build_object(
      'date', p_from + d,
      'slots', COALESCE((SELECT jsonb_agg(jsonb_build_object('start', s.slot_start, 'end', s.slot_end) ORDER BY s.slot_start)
                         FROM authz.directory_free_slots(p_practitioner_id, p_facility_id, p_from + d) s), '[]'::jsonb)));
  END LOOP;
  RETURN jsonb_build_object('days', v_days);
END;
$$;
REVOKE ALL ON FUNCTION public.api_public_get_slots(uuid, uuid, date, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_public_get_slots(uuid, uuid, date, date, text) TO anon, authenticated;

-- Additive to §3.4: published slugs for sitemap.xml (only what the public RPCs would serve).
CREATE FUNCTION public.api_public_directory_sitemap(p_client_key text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.directory_public_gate('public_directory_sitemap', p_client_key);
  IF (SELECT auth.uid()) IS NOT NULL THEN PERFORM authz.rate_limit('public_directory_sitemap', 120, 60); END IF;
  RETURN jsonb_build_object('items', COALESCE((
    SELECT jsonb_agg(x ORDER BY x ->> 'kind', x ->> 'slug') FROM (
      SELECT jsonb_build_object('kind', CASE WHEN authz.directory_practitioner_verification(pp.practitioner_id) ->> 'practice_type' = 'dental'
                                             THEN 'dentist' ELSE 'doctor' END,
                                'slug', pp.slug, 'updated_at', pp.updated_at) AS x
      FROM public.practitioner_profiles pp
      WHERE pp.publish_status = 'published' AND authz.directory_practitioner_listable(pp.practitioner_id)
      UNION ALL
      SELECT jsonb_build_object('kind', CASE WHEN f.type = 'hospital' THEN 'hospital' ELSE 'clinic' END,
                                'slug', fp.slug, 'updated_at', fp.updated_at)
      FROM public.facility_public_profiles fp JOIN public.facilities f ON f.id = fp.facility_id
      WHERE fp.publish_status = 'published' AND authz.directory_facility_listable(fp.facility_id)
      LIMIT 5000) s), '[]'::jsonb));
END;
$$;
REVOKE ALL ON FUNCTION public.api_public_directory_sitemap(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_public_directory_sitemap(text) TO anon, authenticated;

-- ── 7. Moderation (super-admin, aal2) ───────────────────────────────────────────────────────
CREATE FUNCTION public.api_list_directory_moderation(
  p_status text DEFAULT 'pending_review', p_kind text DEFAULT NULL, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_offset int;
  v_limit int := COALESCE(p_limit, 25);
  v_items jsonb;
  v_total int;
BEGIN
  PERFORM authz.directory_require_moderator();
  PERFORM authz.rate_limit('directory_moderation_read', 300, 3600);
  IF COALESCE(p_status, '') NOT IN ('draft', 'pending_review', 'published', 'unpublished', 'suspended')
     OR (p_kind IS NOT NULL AND p_kind NOT IN ('practitioner', 'facility'))
     OR v_limit NOT BETWEEN 1 AND 100 OR (p_cursor IS NOT NULL AND p_cursor !~ '^[0-9]{1,5}$') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_offset := COALESCE(p_cursor::int, 0);

  WITH rows AS (
    SELECT 'practitioner' AS kind, pp.practitioner_id AS id, pp.display_name AS name, pp.updated_at AS submitted_at,
           jsonb_build_object(
             'slug', pp.slug,
             'verified', authz.directory_practitioner_verified(pp.practitioner_id),
             'verification', authz.directory_practitioner_verification(pp.practitioner_id),
             'specialties', COALESCE((SELECT jsonb_agg(s.display ORDER BY ps.is_primary DESC, s.display)
                                      FROM public.practitioner_specialties ps JOIN public.specialties s ON s.code = ps.specialty_code
                                      WHERE ps.practitioner_id = pp.practitioner_id), '[]'::jsonb),
             'last_decision', (SELECT jsonb_build_object('decision', e.decision, 'reason', e.reason, 'at', e.created_at)
                               FROM authz.directory_moderation_events e
                               WHERE e.listing_kind = 'practitioner' AND e.listing_id = pp.practitioner_id
                               ORDER BY e.created_at DESC LIMIT 1)) AS summary
    FROM public.practitioner_profiles pp
    WHERE pp.publish_status = p_status AND (p_kind IS NULL OR p_kind = 'practitioner')
    UNION ALL
    SELECT 'facility', fp.facility_id, f.name, COALESCE(fp.submitted_at, fp.updated_at),
           jsonb_build_object(
             'slug', fp.slug, 'facility_type', f.type, 'facility_status', f.status,
             'organization_status', o.verification_status,
             'city', NULLIF(btrim(f.address ->> 'city'), ''),
             'eligible', authz.directory_facility_ok(f.id),
             'licence_on_record', EXISTS (SELECT 1 FROM authz.directory_moderation_events e
                                          WHERE e.listing_kind = 'facility' AND e.listing_id = f.id AND e.decision = 'publish'),
             'last_decision', (SELECT jsonb_build_object('decision', e.decision, 'reason', e.reason, 'at', e.created_at)
                               FROM authz.directory_moderation_events e
                               WHERE e.listing_kind = 'facility' AND e.listing_id = f.id
                               ORDER BY e.created_at DESC LIMIT 1))
    FROM public.facility_public_profiles fp
    JOIN public.facilities f ON f.id = fp.facility_id
    LEFT JOIN public.organizations o ON o.id = f.organization_id
    WHERE fp.publish_status = p_status AND (p_kind IS NULL OR p_kind = 'facility')
  ), ordered AS (
    SELECT r.*, row_number() OVER (ORDER BY r.submitted_at, r.id) AS rn FROM rows r
  )
  SELECT (SELECT count(*) FROM ordered)::int,
         COALESCE((SELECT jsonb_agg(jsonb_build_object('kind', o.kind, 'id', o.id, 'name', o.name,
                                                       'submitted_at', o.submitted_at, 'verification_summary', o.summary)
                                    ORDER BY o.rn)
                   FROM ordered o WHERE o.rn > v_offset AND o.rn <= v_offset + v_limit), '[]'::jsonb)
    INTO v_total, v_items;
  RETURN jsonb_build_object('items', v_items,
                            'next_cursor', CASE WHEN v_total > v_offset + v_limit THEN (v_offset + v_limit)::text END);
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_directory_moderation(text, text, text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_directory_moderation(text, text, text, int) TO authenticated;

CREATE FUNCTION public.api_publish_listing(
  p_kind text, p_id uuid, p_decision text, p_reason text, p_evidence jsonb, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := authz.directory_require_moderator();
  v_prior jsonb;
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_from text;
  v_to text;
  v_owner uuid;
  v_evidence jsonb := COALESCE(p_evidence, '{}'::jsonb);
  v_checked date;
BEGIN
  IF p_kind NOT IN ('practitioner', 'facility') OR p_id IS NULL
     OR COALESCE(p_decision, '') NOT IN ('publish', 'unpublish', 'reject')
     OR jsonb_typeof(v_evidence) <> 'object' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_prior := authz.directory_replay('publish_listing', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  IF p_decision IN ('unpublish', 'reject') AND (v_reason IS NULL OR length(v_reason) < 3) THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF length(v_reason) > 500 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_kind = 'practitioner' THEN
    SELECT pp.publish_status, pr.user_id INTO v_from, v_owner
    FROM public.practitioner_profiles pp JOIN public.practitioners pr ON pr.id = pp.practitioner_id
    WHERE pp.practitioner_id = p_id FOR UPDATE OF pp;
  ELSE
    SELECT fp.publish_status INTO v_from FROM public.facility_public_profiles fp
    WHERE fp.facility_id = p_id FOR UPDATE;
  END IF;
  IF v_from IS NULL THEN
    RAISE EXCEPTION 'listing_not_found' USING ERRCODE = 'P0001';
  END IF;
  -- A moderator never decides on their own listing (or a facility they work at).
  IF v_owner = v_uid OR (p_kind = 'facility' AND EXISTS (
       SELECT 1 FROM public.facility_memberships fm WHERE fm.user_id = v_uid AND fm.facility_id = p_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_to := CASE
    WHEN p_decision = 'publish'   AND v_from IN ('pending_review', 'unpublished') THEN 'published'
    WHEN p_decision = 'unpublish' AND v_from IN ('published', 'pending_review') THEN 'unpublished'
    WHEN p_decision = 'reject'    AND v_from = 'pending_review' THEN 'draft'
  END;
  IF v_to IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'illegal_listing_transition';
  END IF;

  IF p_decision = 'publish' AND p_kind = 'practitioner' AND NOT authz.directory_practitioner_verified(p_id) THEN
    RAISE EXCEPTION 'practitioner_not_verified' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision = 'publish' AND p_kind = 'facility' THEN
    -- RESEARCH Q5: a provincial licence must be checked by a person; organization approval records none (G-012).
    BEGIN
      v_checked := (v_evidence ->> 'checked_on')::date;
    EXCEPTION WHEN OTHERS THEN v_checked := NULL;
    END;
    IF length(btrim(COALESCE(v_evidence ->> 'licence_authority', ''))) NOT BETWEEN 2 AND 120
       OR length(btrim(COALESCE(v_evidence ->> 'licence_number', ''))) NOT BETWEEN 1 AND 60
       OR v_checked IS NULL OR v_checked > (now() AT TIME ZONE 'Asia/Karachi')::date
       OR v_checked < (now() AT TIME ZONE 'Asia/Karachi')::date - 365
       OR (v_evidence ->> 'attestation') IS DISTINCT FROM 'true'
       OR (v_evidence ? 'register_url' AND COALESCE(v_evidence ->> 'register_url', '') !~ '^https://[^\s]{4,300}$') THEN
      RAISE EXCEPTION 'evidence_required' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.directory_facility_ok(p_id) THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'facility_not_active_or_unverified';
    END IF;
    v_evidence := jsonb_build_object('licence_authority', btrim(v_evidence ->> 'licence_authority'),
                                     'licence_number', btrim(v_evidence ->> 'licence_number'),
                                     'checked_on', v_checked, 'attestation', true)
                  || CASE WHEN v_evidence ? 'register_url' THEN jsonb_build_object('register_url', v_evidence ->> 'register_url') ELSE '{}'::jsonb END;
  ELSIF p_kind = 'practitioner' THEN
    v_evidence := '{}'::jsonb; -- the PMDC evidence lives on the Track 3 verification request
  END IF;

  IF p_kind = 'practitioner' THEN
    UPDATE public.practitioner_profiles
       SET publish_status = v_to,
           published_at = CASE WHEN v_to = 'published' THEN now() ELSE published_at END,
           version = version + 1, updated_at = now()
     WHERE practitioner_id = p_id;
  ELSE
    UPDATE public.facility_public_profiles
       SET publish_status = v_to,
           published_at = CASE WHEN v_to = 'published' THEN now() ELSE published_at END,
           version = version + 1, updated_at = now(), updated_by = v_uid
     WHERE facility_id = p_id;
  END IF;

  INSERT INTO authz.directory_moderation_events (listing_kind, listing_id, decision, from_status, to_status, reason, evidence, actor_uid)
  VALUES (p_kind, p_id, p_decision, v_from, v_to, v_reason, v_evidence, v_uid);

  RETURN authz.directory_remember('publish_listing', p_request_id, jsonb_build_object('publish_status', v_to));
END;
$$;
REVOKE ALL ON FUNCTION public.api_publish_listing(text, uuid, text, text, jsonb, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_publish_listing(text, uuid, text, text, jsonb, uuid) TO authenticated;

-- ── 8. Facility admins: read, edit, submit ──────────────────────────────────────────────────
CREATE FUNCTION authz.directory_require_facility_editor(p_facility_id uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_facility_id IS NULL OR authz.is_active(v_uid) IS NOT TRUE
     OR NOT authz.has_permission('directory.profile.manage', p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_require_facility_editor(uuid) FROM PUBLIC, anon, authenticated;

-- Additive to §3.4: the settings page needs the current values and the last moderator note.
CREATE FUNCTION public.api_get_my_facility_public_profile(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_f public.facilities%ROWTYPE;
  v_fp public.facility_public_profiles%ROWTYPE;
BEGIN
  PERFORM authz.directory_require_facility_editor(p_facility_id);
  PERFORM authz.rate_limit('directory_profile_read', 300, 3600);
  SELECT * INTO v_f FROM public.facilities WHERE id = p_facility_id;
  SELECT * INTO v_fp FROM public.facility_public_profiles WHERE facility_id = p_facility_id;
  RETURN jsonb_build_object(
    'facility', jsonb_build_object('id', v_f.id, 'name', v_f.name, 'type', v_f.type,
                                   'address', COALESCE(v_f.address, '{}'::jsonb) - 'map_pin',
                                   'eligible', authz.directory_facility_ok(v_f.id)),
    'profile', CASE WHEN v_fp.facility_id IS NULL THEN NULL ELSE jsonb_build_object(
      'slug', v_fp.slug, 'description', v_fp.description, 'photos', to_jsonb(v_fp.photos),
      'services', v_fp.services, 'hours', v_fp.hours, 'map_pin', v_fp.map_pin,
      'appointment_phone', v_fp.appointment_phone, 'departments', v_fp.departments,
      'publish_status', v_fp.publish_status, 'published_at', v_fp.published_at,
      'submitted_at', v_fp.submitted_at, 'version', v_fp.version) END,
    'last_decision', (SELECT jsonb_build_object('decision', e.decision, 'reason', e.reason, 'at', e.created_at)
                      FROM authz.directory_moderation_events e
                      WHERE e.listing_kind = 'facility' AND e.listing_id = p_facility_id
                      ORDER BY e.created_at DESC LIMIT 1));
END;
$$;
REVOKE ALL ON FUNCTION public.api_get_my_facility_public_profile(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_facility_public_profile(uuid) TO authenticated;

CREATE FUNCTION authz.directory_clean_text_list(p_value jsonb, p_max int)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE
  v_out jsonb := '[]'::jsonb;
  v_item jsonb;
  v_text text;
BEGIN
  IF p_value IS NULL OR jsonb_typeof(p_value) <> 'array' OR jsonb_array_length(p_value) > p_max THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_value) LOOP
    IF jsonb_typeof(v_item) <> 'string' THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    v_text := regexp_replace(btrim(v_item #>> '{}'), '\s+', ' ', 'g');
    IF length(v_text) NOT BETWEEN 2 AND 80 THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    IF authz.directory_has_prohibited_claim(v_text) THEN
      RAISE EXCEPTION 'prohibited_claim' USING ERRCODE = 'P0001';
    END IF;
    IF NOT v_out @> jsonb_build_array(v_text) THEN v_out := v_out || jsonb_build_array(v_text); END IF;
  END LOOP;
  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION authz.directory_clean_text_list(jsonb, int) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_update_facility_public_profile(
  p_facility_id uuid, p_payload jsonb, p_base_version int, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := authz.directory_require_facility_editor(p_facility_id);
  v_prior jsonb;
  v_f public.facilities%ROWTYPE;
  v_fp public.facility_public_profiles%ROWTYPE;
  v_exists boolean;
  v_key text;
  v_slug text;
  v_desc text;
  v_photos text[];
  v_services jsonb;
  v_departments jsonb;
  v_hours jsonb := '{}'::jsonb;
  v_day text;
  v_span jsonb;
  v_pin jsonb;
  v_phone text;
  v_addr jsonb;
  v_status text;
  v_n int := 2;
BEGIN
  IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' OR p_base_version IS NULL THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_prior := authz.directory_replay('update_facility_public_profile', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;

  FOR v_key IN SELECT jsonb_object_keys(p_payload) LOOP
    IF v_key NOT IN ('slug', 'description', 'photos', 'services', 'hours', 'address', 'map_pin',
                     'appointment_phone', 'departments') THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = v_key;
    END IF;
  END LOOP;

  SELECT * INTO v_f FROM public.facilities WHERE id = p_facility_id FOR UPDATE;
  SELECT * INTO v_fp FROM public.facility_public_profiles WHERE facility_id = p_facility_id FOR UPDATE;
  v_exists := FOUND;
  IF (v_exists AND v_fp.version <> p_base_version) OR (NOT v_exists AND p_base_version <> 0) THEN
    RAISE EXCEPTION 'version_conflict' USING ERRCODE = 'P0001';
  END IF;

  -- slug: settable until the first publication, then stable (canonical URLs never move).
  v_slug := v_fp.slug;
  IF p_payload ? 'slug' AND (NOT v_exists OR v_fp.published_at IS NULL) THEN
    v_slug := lower(btrim(COALESCE(p_payload ->> 'slug', '')));
  END IF;
  IF v_slug IS NULL OR v_slug = '' THEN
    v_slug := btrim(regexp_replace(lower(v_f.name || ' ' || COALESCE(v_f.address ->> 'city', '')), '[^a-z0-9]+', '-', 'g'), '-');
    v_slug := left(v_slug, 72);
    IF length(v_slug) < 3 THEN v_slug := 'clinic-' || left(replace(p_facility_id::text, '-', ''), 8); END IF;
    WHILE EXISTS (SELECT 1 FROM public.facility_public_profiles WHERE slug = v_slug AND facility_id <> p_facility_id) LOOP
      v_slug := regexp_replace(v_slug, '-[0-9]+$', '') || '-' || v_n;
      v_n := v_n + 1;
    END LOOP;
  END IF;
  IF v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' OR length(v_slug) NOT BETWEEN 3 AND 80 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'slug';
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_public_profiles WHERE slug = v_slug AND facility_id <> p_facility_id) THEN
    RAISE EXCEPTION 'slug_taken' USING ERRCODE = 'P0001';
  END IF;

  v_desc := CASE WHEN p_payload ? 'description' THEN NULLIF(btrim(p_payload ->> 'description'), '') ELSE v_fp.description END;
  IF length(v_desc) > 1200 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'description';
  END IF;
  IF authz.directory_has_prohibited_claim(v_desc) THEN
    RAISE EXCEPTION 'prohibited_claim' USING ERRCODE = 'P0001';
  END IF;

  v_photos := COALESCE(v_fp.photos, '{}');
  IF p_payload ? 'photos' THEN
    IF jsonb_typeof(p_payload -> 'photos') <> 'array' OR jsonb_array_length(p_payload -> 'photos') > 6 OR EXISTS (
         SELECT 1 FROM jsonb_array_elements(p_payload -> 'photos') ph
         WHERE jsonb_typeof(ph) <> 'string'
            OR (ph #>> '{}') !~ ('^facilities/' || p_facility_id::text || '/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$')) THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'photos';
    END IF;
    SELECT COALESCE(array_agg(ph), '{}') INTO v_photos FROM jsonb_array_elements_text(p_payload -> 'photos') ph;
  END IF;

  v_services := CASE WHEN p_payload ? 'services' THEN authz.directory_clean_text_list(p_payload -> 'services', 40)
                     ELSE COALESCE(v_fp.services, '[]'::jsonb) END;
  v_departments := CASE WHEN p_payload ? 'departments' THEN authz.directory_clean_text_list(p_payload -> 'departments', 40)
                        ELSE COALESCE(v_fp.departments, '[]'::jsonb) END;
  IF jsonb_array_length(v_departments) > 0 AND v_f.type <> 'hospital' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'departments';
  END IF;

  IF p_payload ? 'hours' THEN
    IF jsonb_typeof(p_payload -> 'hours') <> 'object' THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'hours';
    END IF;
    FOR v_day IN SELECT jsonb_object_keys(p_payload -> 'hours') LOOP
      IF v_day NOT IN ('mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun')
         OR jsonb_typeof(p_payload -> 'hours' -> v_day) <> 'array'
         OR jsonb_array_length(p_payload -> 'hours' -> v_day) > 3 THEN
        RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'hours';
      END IF;
      FOR v_span IN SELECT * FROM jsonb_array_elements(p_payload -> 'hours' -> v_day) LOOP
        IF COALESCE(v_span ->> 'open', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
           OR COALESCE(v_span ->> 'close', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
           OR (v_span ->> 'open') >= (v_span ->> 'close') THEN
          RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'hours';
        END IF;
      END LOOP;
      IF jsonb_array_length(p_payload -> 'hours' -> v_day) > 0 THEN
        v_hours := v_hours || jsonb_build_object(v_day, (
          SELECT jsonb_agg(jsonb_build_object('open', s ->> 'open', 'close', s ->> 'close') ORDER BY s ->> 'open')
          FROM jsonb_array_elements(p_payload -> 'hours' -> v_day) s));
      END IF;
    END LOOP;
  ELSE
    v_hours := COALESCE(v_fp.hours, '{}'::jsonb);
  END IF;

  v_pin := CASE WHEN p_payload ? 'map_pin' THEN p_payload -> 'map_pin' ELSE v_fp.map_pin END;
  IF v_pin = 'null'::jsonb THEN v_pin := NULL; END IF;
  IF v_pin IS NOT NULL AND (jsonb_typeof(v_pin) <> 'object' OR jsonb_typeof(v_pin -> 'lat') <> 'number'
       OR jsonb_typeof(v_pin -> 'lng') <> 'number'
       OR (v_pin ->> 'lat')::numeric NOT BETWEEN 23 AND 38 OR (v_pin ->> 'lng')::numeric NOT BETWEEN 60 AND 78) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'map_pin';
  END IF;
  IF v_pin IS NOT NULL THEN
    v_pin := jsonb_build_object('lat', round((v_pin ->> 'lat')::numeric, 6), 'lng', round((v_pin ->> 'lng')::numeric, 6));
  END IF;

  -- Appointment line only when the facility opts in by entering one (H-7: no staff personal numbers).
  v_phone := CASE WHEN p_payload ? 'appointment_phone'
                  THEN NULLIF(regexp_replace(COALESCE(p_payload ->> 'appointment_phone', ''), '[\s()-]', '', 'g'), '')
                  ELSE v_fp.appointment_phone END;
  IF v_phone ~ '^0[0-9]{9,10}$' THEN v_phone := '+92' || substr(v_phone, 2); END IF;
  IF v_phone IS NOT NULL AND v_phone !~ '^\+92[0-9]{9,10}$' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'appointment_phone';
  END IF;

  IF p_payload ? 'address' THEN
    v_addr := p_payload -> 'address';
    IF jsonb_typeof(v_addr) <> 'object' OR EXISTS (
         SELECT 1 FROM jsonb_each(v_addr) e
         WHERE e.key NOT IN ('line1', 'area', 'city', 'province')
            OR jsonb_typeof(e.value) NOT IN ('string', 'null') OR length(e.value #>> '{}') > 120)
       OR length(btrim(COALESCE(v_addr ->> 'city', ''))) < 2
       OR (NULLIF(btrim(COALESCE(v_addr ->> 'province', '')), '') IS NOT NULL AND btrim(v_addr ->> 'province') NOT IN (
            'Punjab', 'Sindh', 'Khyber Pakhtunkhwa', 'Balochistan', 'Islamabad Capital Territory',
            'Gilgit-Baltistan', 'Azad Jammu and Kashmir')) THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001', DETAIL = 'address';
    END IF;
    UPDATE public.facilities
       SET address = COALESCE(address, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
             'line1', NULLIF(btrim(v_addr ->> 'line1'), ''), 'area', NULLIF(btrim(v_addr ->> 'area'), ''),
             'city', btrim(v_addr ->> 'city'), 'province', NULLIF(btrim(v_addr ->> 'province'), '')))
           - (SELECT COALESCE(array_agg(k), '{}') FROM unnest(ARRAY['line1', 'area', 'province']) k
              WHERE NULLIF(btrim(COALESCE(v_addr ->> k, '')), '') IS NULL)
     WHERE id = p_facility_id;
  END IF;

  -- Moderated content: an edit to a live listing takes it back to review before it shows again.
  v_status := CASE WHEN NOT v_exists THEN 'draft'
                   WHEN v_fp.publish_status = 'published' THEN 'pending_review'
                   ELSE v_fp.publish_status END;

  IF v_exists THEN
    UPDATE public.facility_public_profiles
       SET slug = v_slug, description = v_desc, photos = v_photos, services = v_services, hours = v_hours,
           map_pin = v_pin, appointment_phone = v_phone, departments = v_departments,
           publish_status = v_status,
           submitted_at = CASE WHEN v_status = 'pending_review' AND v_fp.publish_status = 'published' THEN now() ELSE submitted_at END,
           version = version + 1, updated_by = v_uid, updated_at = now()
     WHERE facility_id = p_facility_id;
  ELSE
    INSERT INTO public.facility_public_profiles (facility_id, slug, description, photos, services, hours, map_pin,
                                                 appointment_phone, departments, publish_status, updated_by)
    VALUES (p_facility_id, v_slug, v_desc, v_photos, v_services, v_hours, v_pin, v_phone, v_departments, 'draft', v_uid);
  END IF;

  RETURN authz.directory_remember('update_facility_public_profile', p_request_id, (
    SELECT jsonb_build_object('version', fp.version, 'publish_status', fp.publish_status, 'slug', fp.slug)
    FROM public.facility_public_profiles fp WHERE fp.facility_id = p_facility_id));
END;
$$;
REVOKE ALL ON FUNCTION public.api_update_facility_public_profile(uuid, jsonb, int, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_facility_public_profile(uuid, jsonb, int, uuid) TO authenticated;

CREATE FUNCTION public.api_submit_facility_for_publication(p_facility_id uuid, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := authz.directory_require_facility_editor(p_facility_id);
  v_prior jsonb;
  v_fp public.facility_public_profiles%ROWTYPE;
  v_missing text[] := '{}';
BEGIN
  v_prior := authz.directory_replay('submit_facility_for_publication', p_request_id);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  SELECT * INTO v_fp FROM public.facility_public_profiles WHERE facility_id = p_facility_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'profile_incomplete' USING ERRCODE = 'P0001', DETAIL = 'description,city,hours';
  END IF;
  IF v_fp.publish_status = 'suspended' THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(length(v_fp.description), 0) < 20 THEN v_missing := array_append(v_missing, 'description'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id
                 AND length(btrim(COALESCE(f.address ->> 'city', ''))) >= 2) THEN
    v_missing := array_append(v_missing, 'city');
  END IF;
  IF v_fp.hours = '{}'::jsonb THEN v_missing := array_append(v_missing, 'hours'); END IF;
  IF cardinality(v_missing) > 0 THEN
    RAISE EXCEPTION 'profile_incomplete' USING ERRCODE = 'P0001', DETAIL = array_to_string(v_missing, ',');
  END IF;

  IF v_fp.publish_status IN ('draft', 'unpublished') THEN
    UPDATE public.facility_public_profiles
       SET publish_status = 'pending_review', submitted_at = now(), version = version + 1,
           updated_by = v_uid, updated_at = now()
     WHERE facility_id = p_facility_id;
  END IF;
  RETURN authz.directory_remember('submit_facility_for_publication', p_request_id, (
    SELECT jsonb_build_object('publish_status', fp.publish_status, 'version', fp.version)
    FROM public.facility_public_profiles fp WHERE fp.facility_id = p_facility_id));
END;
$$;
REVOKE ALL ON FUNCTION public.api_submit_facility_for_publication(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_submit_facility_for_publication(uuid, uuid) TO authenticated;
