# Wumi Health — UX Patterns

> **Reusable, cross-screen interaction patterns.** Each per-screen UI spec should
> *instantiate* the relevant pattern here rather than reinventing it — that's how we keep
> the patient timeline, the lab inbox, and the consent sheet feeling like one product.
> Patterns define **structure, states, behavior, and copy *voice***; the exact per-screen
> copy stays in each screen's UI spec.
>
> Tokens/components referenced here are defined in [DESIGN-SYSTEM.md](DESIGN-SYSTEM.md);
> hard rules in the UI conventions.
>
> _Last updated: 2026-06-14_

---

## How to read a pattern

Each pattern lists: **Serves** (phases/requirements) · **Intent** · **Structure** ·
**States** · **Behavior** · **Copy voice** · **A11y/RTL notes**.

---

## P1 — Per-role navigation shell

- **Serves:** all roles · Phase 1 (lands by role) → every later phase. AUTHZ-01.
- **Intent:** each role works inside its own shell; the visual system is shared, the
  **density differs** (patient = calm/spacious; clinician/lab/pharmacy/admin = denser,
  more-per-screen).
- **Structure:** `StatefulShellRoute.indexedStack` with a themed `BottomNavigationBar`
  (2–5 destinations). Role determines destinations and the landing tab. Shells:
  `patient · doctor · nurse(+head) · lab(+admin) · pharmacist · admin · superAdmin`.
- **States:** active tab = `primary`; inactive = `textSecondary`; per-tab badge for unread
  (notifications, inbox counts).
- **Behavior:** tab state preserved across navigation (indexedStack). Deep links resolve
  into the correct shell + tab. Role/permission gating in `redirect` (cosmetic; DB is the
  real boundary).
- **Copy voice:** destination labels are nouns, one word where possible (Home, Records,
  Appointments, Inbox, Profile).
- **A11y/RTL:** ≥ 48 dp targets; labels always visible (not icon-only); shell mirrors in RTL.

**Density tiers** (apply per shell): *Calm* (patient) — `lg`/`xl` section spacing, larger
type, one primary action per screen. *Dense* (provider/lab/pharmacy/admin) — `md` spacing,
`bodyMedium`, compact rows, multi-action toolbars. Same tokens, different rhythm.

---

## P2 — Canonical screen states (the "every screen handles these" set)

- **Serves:** every data-bearing screen, all phases. Ties to the offline outbox shipped in
  Phase 0 (FND-07).
- **Intent:** one consistent treatment for load / empty / error / offline / success /
  denied, so no screen invents its own.

| State | When | Look | Behavior | Copy voice |
|---|---|---|---|---|
| **Loading (skeleton)** | Layout known, data fetching | Skeleton blocks in the real layout shape (not a spinner) | Replace with content on arrival | — |
| **Empty** | Query valid, no rows | Small flat/3D-static illustration + heading + 1-line next step + primary CTA | CTA starts the obvious action | Encouraging, action-oriented ("No reports yet — they'll appear here once a lab publishes one.") |
| **Error** | Fetch/op failed | Inline card with `errorRed` icon + what happened + how to fix + Retry | Retry re-runs; never a dead end | Problem **+ solution path**, no codes/jargon |
| **Offline / queued** | `connectivity_plus` says offline, or a write was queued to the outbox | Persistent banner ("You're offline — changes are saved and will sync") + queued-item indicator | Writes go to the drift outbox; replay idempotently on reconnect; show pending count | Reassuring — work is **not lost** |
| **Success / confirm** | Write committed | Brief inline confirmation / snackbar; destructive or clinical actions get an explicit confirmed state | Optimistic UI where safe; reconcile on server ack | Specific ("Consent revoked. Dr. Khan can no longer view this record.") |
| **Permission denied** | Role/permission lacks access | Quiet "you don't have access" state, not a scary error | Offer the path to request access where relevant | Neutral, non-blaming |

- **A11y:** each state is a labeled region; Retry is a real ≥48 dp button; offline banner
  is announced, not color-only.

---

## P3 — Clinical / data-entry forms

- **Serves:** registration, profile, encounter notes, lab result entry, prescribing,
  consent. Phases 1–8. Uses `flutter_form_builder` + `form_builder_validators` + salvaged
  CNIC/phone validators.
- **Intent:** fast, forgiving, validated on client **and** DB; survives a dropped connection.
- **Structure:** one logical group per section (`titleMedium` header); themed inputs;
  full-width primary `ElevatedButton` at the bottom; inline validation under each field.
- **States:** pristine → validating → error (per field, `errorMaxLines: 3`) → submitting
  (button busy) → success/queued. In-progress form state is draftable to the local store so
  it survives backgrounding/offline.
- **Behavior:** **CNIC** raw-13 + display-format on blur; **phone** normalized; **re-auth**
  prompt before sensitive submits (AUTH-07). Submit is idempotent (outbox key) so a retried
  submit can't double-write.
- **Copy voice:** labels are plain nouns; errors say what to do ("CNIC must be 13 digits").
- **A11y/RTL:** visible labels, logical focus order, large tap areas, directional layout.

---

## P4 — Inbox / work queue (realtime)

- **Serves:** **lab** order inbox (Phase 5, realtime), **pharmacy** prescription inbox
  (Phase 6), admin task lists. LAB-02, RX-03.
- **Intent:** a provider-facing queue of incoming work that updates live and is fast to
  triage.
- **Structure:** dense list of cards/rows (patient ref, item, time, status chip), filter/sort
  header, optional search. Tapping a row → detail/action screen.
- **States:** loading skeleton rows · empty ("No incoming orders") · realtime insert
  (subtle highlight on new row) · error (queue keeps last-good data + retry).
- **Behavior:** Supabase Realtime subscription; new items animate in; status chips use the
  clinical `WumiColors` slots (+ icon + label). Acting on an item is an idempotent RPC.
- **Copy voice:** terse, scannable; status chips are single words (New, In progress, Done).
- **A11y/RTL:** chips never color-only; rows are ≥ 48 dp; live-region announce on new item.

---

## P5 — Consent grant / revoke

- **Serves:** patient consent control (Phase 2/3). CONSENT-01/02/03/04.
- **Intent:** make data-sharing legible and reversible — the patient can *see* and *change*
  who has access, instantly.
- **Structure:** list of grants (provider/facility · scope · expiry · status). Grant flow =
  pick provider/facility → scope (record or type) → optional expiry → confirm. Revoke = one
  tap + confirm.
- **States:** active (`consentGranted` + icon + label) · revoked/expired (`consentRevoked`) ·
  pending-write (optimistic, reconciled). Revocation takes effect at the DB immediately.
- **Behavior:** every grant/revoke is audited; show the patient that it's logged. Expiry is
  visible and surfaced before it lapses.
- **Copy voice:** plain, empowering, specific about *what* is shared and with *whom*.
- **A11y/RTL:** status = color + icon + text; confirmations are explicit; mirror in RTL.

---

## P6 — Digital health card + QR

- **Serves:** patient health card (Phase 2, REC-04); provider lookup/scan (Phase 4, ENC-01).
- **Intent:** a scannable identity that carries **no PHI** — the QR encodes only an opaque
  identifier; the record is fetched server-side after authz + consent checks.
- **Structure:** card surface (demographics + App ID + QR via `qr_flutter`). Subtle
  depth/glass is welcome here (kept gentle, never loud) per
  [DESIGN-SYSTEM §1.1](DESIGN-SYSTEM.md#11-modern-depth--the-moderate-by-default-rule-),
  as long as contrast holds. Provider side scans via `mobile_scanner`.
- **States:** card render · scan (camera permission, found/not-found, audited read) · lookup
  by CNIC fallback.
- **Behavior:** QR = opaque token only (no name/CNIC in the payload). Every scan/lookup of
  another patient is an audited read (AUDIT-02). Camera permission handled gracefully.
- **Copy voice:** reassuring about privacy ("Your card holds only a secure code, never your
  medical data").
- **A11y/RTL:** QR has a text-equivalent App ID; scan screen has clear affordances.

---

## P7 — Access history (patient-facing audit view)

- **Serves:** "who accessed my record and when" (Phase 3, CONSENT-04).
- **Intent:** make the immutable audit trail *visible* to the patient — trust is shown, not
  claimed.
- **Structure:** reverse-chronological list (actor · role · what · when), filterable by
  time/record-type. Break-glass / emergency accesses are flagged high-visibility.
- **States:** loading · empty ("No one has accessed this record yet") · loaded.
- **Behavior:** read-only projection over the audit log; emergency-access entries stand out
  (Phase 9 break-glass) and link to detail.
- **Copy voice:** factual, calm, human-readable ("Dr. Ayesha Khan viewed your lab reports").
- **A11y/RTL:** list semantics; flags are icon + text, not color-only.

---

## P8 — Trends & charts

- **Serves:** vitals/lab trends (Phase 3, PAT-03), facility analytics (Phase 11, AI-01).
  Uses `fl_chart` (default; Syncfusion only if licensed).
- **Intent:** turn repeated structured Observations into a glanceable trend.
- **Structure:** line/bar/scatter with clear axis labels, units, and reference bands; legend
  with text (not color-only). Patient view = one metric at a time, calm; analytics = denser.
- **States:** loading skeleton · insufficient-data ("Need at least 2 readings to show a
  trend") · loaded.
- **Behavior:** out-of-range points use `labAbnormal`/`labCritical` **with markers**, not
  color alone. Tap a point for the underlying value + date.
- **A11y/RTL:** provide a data-table alternative or accessible summary; axis labels mirror in
  RTL; don't rely on hue to convey range.

---

## P9 — Notification center

- **Serves:** unified in-app hub (Phase 10, NOTIF-01); per-feature notifications emitted from
  Phases 5/7 land here.
- **Intent:** one place across roles for orders, results, prescriptions, appointments, and
  access events.
- **Structure:** grouped/reverse-chron list with type icons; unread badge on the shell tab;
  tap → deep-link to the source.
- **States:** loading · empty · unread vs read · realtime arrival.
- **Behavior:** aggregates events for the right recipient; SMS/email channel is credential-
  gated (built to its integration point, activated when the gateway credential arrives).
- **Copy voice:** specific and actionable ("Your blood test result is ready").
- **A11y/RTL:** unread state is icon/weight + text, not color-only; live-region for arrivals.

---

## P10 — Patient lookup / search

- **Serves:** provider finds/register a patient (Phase 4, ENC-01).
- **Intent:** fast retrieval by **QR scan or CNIC**, with register-new fallback.
- **Structure:** prominent scan button + CNIC field (raw-13 input, display-formatted) →
  result (existing patient summary or "not found → register").
- **States:** idle · scanning · found · not-found (offer register) · denied (no consent yet).
- **Behavior:** lookup is an audited read; consent governs how much is visible at point of
  care; register flows into the CNIC-anchored identity (raw-13, unique).
- **A11y/RTL:** scan + manual entry both reachable; ≥ 48 dp; directional.

---

## Cross-cutting notes

- **Offline-first reassurance** (P2 offline state) is a *product feature*, not an error —
  it's the visible face of the Phase-0 outbox. Surface it calmly everywhere writes happen.
- **Density** is the main lever between patient-calm and clinician-dense; spacing tokens
  change, the system doesn't.
- **Reduced-motion + RTL** apply to every pattern (the garnish, the realtime row-insert
  highlight, charts) — degrade gracefully.
- **Status is always color + icon + label** — restated here because it recurs in P4/P5/P7/P8.
- **Brand logo** comes only from the `assets/brand/` files (`wumi-health-primary.png` default;
  `wumi-health-corporate.png` for legal/corporate) — splash, login/onboarding, the app-bar brand, the
  health-card header (P6), and PDF/letterhead exports all place the **real mark** via a `WumiLogo` /
  `Image.asset`, never a recolored or regenerated copy ([DESIGN-SYSTEM §1.2](DESIGN-SYSTEM.md)). The
  reversed/dark-mode variant + square app-icon are produced in Theme Foundation (D-57).
