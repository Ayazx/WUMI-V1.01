-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-09 / G-63 — a code-set change leaves a review record a regulator can read.
--
-- Why this rule exists
--   A clinician can propose "add this local code / retire that answer set" today, and the change is
--   a PR nobody can trace back to a decision. A terminology change is a clinical-safety artifact:
--   who proposed it, on what evidence, who decided, and when.
--
-- What it deliberately does NOT do
--   • It does NOT apply the code change. Approving a review is a decision; the actual INSERT into
--     `codes` remains a reviewed migration. The named clinical reviewer (the human G-63/G-68 asks
--     for) is NOT appointed by this migration — the RPC records whoever the facility authorises,
--     and the permission can later be granted to that person alone. No identity is invented.
--   • It does NOT allow edits. The table is append-only: a decision is a NEW row that points at the
--     proposal, enforced by a trigger that refuses UPDATE/DELETE for every writer including the
--     migration owner. A correction is a further row, never a rewrite.
--   • It does NOT widen access. Propose and decide both require terminology.review at the facility;
--     the table has only a SELECT policy and no client write grant. Every decision is stamped by
--     auth.uid(), never a caller-supplied name.
--
-- The failure this prevents
--   A terminology change that ships with no proposal, no rationale, no decider, and no permanent
--   record — and a reviewer role that cannot be narrowed later because the role was never a thing.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

INSERT INTO authz.permissions (permission, description)
VALUES ('terminology.review', 'Propose and decide terminology / code-set changes at a facility')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission)
SELECT r.role, 'terminology.review'
  FROM (VALUES ('clinic_admin'), ('hospital_admin'), ('super_admin')) AS r(role)
 WHERE NOT EXISTS (
   SELECT 1 FROM authz.role_permissions rp
    WHERE rp.role = r.role AND rp.permission = 'terminology.review'
 );

CREATE TABLE IF NOT EXISTS public.terminology_reviews (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id   uuid NOT NULL REFERENCES public.facilities(id),
  proposal_id       uuid REFERENCES public.terminology_reviews(id),
  system            text NOT NULL,
  code              text NOT NULL,
  action            text NOT NULL CHECK (action IN ('proposed','approved','rejected')),
  proposed_display  text,
  rationale         text NOT NULL,
  decided_by        uuid REFERENCES auth.users(id),
  decided_at        timestamptz,
  created_by        uuid NOT NULL REFERENCES auth.users(id),
  created_at        timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.terminology_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.terminology_reviews FROM anon, authenticated;
GRANT SELECT ON public.terminology_reviews TO authenticated;
DROP POLICY IF EXISTS terminology_reviews_select ON public.terminology_reviews;
CREATE POLICY terminology_reviews_select ON public.terminology_reviews
  FOR SELECT TO authenticated
  USING (authz.has_facility_access(organization_id));

-- Append-only at the storage layer: a decision cannot be edited into a different decision.
CREATE OR REPLACE FUNCTION authz.refuse_terminology_review_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'terminology_review_immutable' USING ERRCODE = 'P0001';
END;
$$;
DROP TRIGGER IF EXISTS terminology_reviews_immutable ON public.terminology_reviews;
CREATE TRIGGER terminology_reviews_immutable
  BEFORE UPDATE OR DELETE ON public.terminology_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.refuse_terminology_review_mutation();

-- PHI/access binding: a review names a clinician and a facility, so it carries the audit trigger.
DROP TRIGGER IF EXISTS terminology_reviews_audit ON public.terminology_reviews;
CREATE TRIGGER terminology_reviews_audit
  AFTER INSERT ON public.terminology_reviews
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── propose ───────────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_propose_terminology_change(
  p_organization_id  uuid,
  p_system           text,
  p_code             text,
  p_proposed_display text,
  p_rationale        text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.has_permission('terminology.review', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_system IS NULL OR btrim(p_system) = ''
     OR p_code IS NULL OR btrim(p_code) = '' THEN
    RAISE EXCEPTION 'invalid_terminology_change' USING ERRCODE = 'P0001';
  END IF;
  IF btrim(COALESCE(p_rationale, '')) = '' THEN
    RAISE EXCEPTION 'rationale_required' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.code_systems cs WHERE cs.system = p_system) THEN
    RAISE EXCEPTION 'unknown_code_system' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.terminology_reviews
    (organization_id, system, code, action, proposed_display, rationale, created_by)
  VALUES
    (p_organization_id, p_system, p_code, 'proposed', p_proposed_display, p_rationale,
     (SELECT auth.uid()))
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('review_id', v_id, 'status', 'proposed');
END;
$$;
REVOKE ALL ON FUNCTION public.api_propose_terminology_change(uuid, text, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_propose_terminology_change(uuid, text, text, text, text)
  TO authenticated;

-- ── decide: a NEW row, pointing at the proposal; the proposal row is never touched ───────────────
CREATE OR REPLACE FUNCTION public.api_decide_terminology_review(
  p_organization_id uuid,
  p_proposal_id     uuid,
  p_decision        text,
  p_rationale       text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_proposal public.terminology_reviews;
  v_id       uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.has_permission('terminology.review', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'invalid_decision' USING ERRCODE = 'P0001';
  END IF;
  IF btrim(COALESCE(p_rationale, '')) = '' THEN
    RAISE EXCEPTION 'rationale_required' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_proposal
    FROM public.terminology_reviews tr
   WHERE tr.id = p_proposal_id
     AND tr.organization_id = p_organization_id
     AND tr.action = 'proposed'
     AND tr.proposal_id IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'review_not_pending' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.terminology_reviews tr
              WHERE tr.proposal_id = p_proposal_id AND tr.action IN ('approved','rejected')) THEN
    RAISE EXCEPTION 'review_already_decided' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.terminology_reviews
    (organization_id, proposal_id, system, code, action, proposed_display, rationale,
     decided_by, decided_at, created_by)
  VALUES
    (p_organization_id, p_proposal_id, v_proposal.system, v_proposal.code, p_decision,
     v_proposal.proposed_display, p_rationale, (SELECT auth.uid()), now(), (SELECT auth.uid()))
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('review_id', v_id, 'proposal_id', p_proposal_id, 'status', p_decision);
END;
$$;
REVOKE ALL ON FUNCTION public.api_decide_terminology_review(uuid, uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_decide_terminology_review(uuid, uuid, text, text)
  TO authenticated;

COMMENT ON TABLE public.terminology_reviews IS
  'P-09/G-63: append-only code-set change review. A decision is a new row pointing at the proposal; UPDATE/DELETE refused by trigger. No code is applied by an approval — that stays a reviewed migration.';
