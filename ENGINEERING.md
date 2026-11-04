# Wumi Health — Engineering Principles

The rules this codebase is built to. Code comments cite them by section number
(for example "ENGINEERING.md §2.1" or "§2 principle 8"), so the numbering below is
stable. Sections that only described internal workflow were left out of this
public copy, which is why a few numbers are skipped.

---

## 1. What this is

**Wumi Health** is a multi-sided digital health platform for Pakistan. It unifies
patients, doctors, nurses and medical staff, labs, pharmacies and clinic/hospital
admins on one interoperable, mobile-first, consent-governed electronic health
record, anchored to the patient's CNIC and a QR health card.

It is a full, self-sufficient build: everything the platform needs to stand on
its own is designed and built here. There is no "v2" to defer things to (see §4).

## 2. Non-negotiable working principles

**§2.1 — Principle 1: no placeholders, no "TODO later", no fake data.** If
something does not work, fix it now. Do not stub it, hardcode fake values, or
defer it. If a feature genuinely needs an external dependency (an API key, a
paid service, an SMS gateway, hardware), stop and say what is needed and why.
Never paper over it.

**§2.2 — Principle 2: challenge, don't just comply.** If a better architecture,
library, pattern or product decision exists, push back with clear reasoning
before proceeding.

**§2.3 — Principle 3: UI work follows the documented design process.** Read
[docs/DESIGN-SYSTEM.md](docs/DESIGN-SYSTEM.md) and
[docs/UX-PATTERNS.md](docs/UX-PATTERNS.md) first, treat what they lock as
settled, and verify contrast in light **and** dark before calling a screen done.

**§2.4 — Principle 4: show 2–3 design options first.** Before building a screen,
produce 2–3 distinct options and choose which aspects to keep. No screen is
coded before its design is approved.

**§2.5 — Principle 5: frontend and backend both ship complete.** A feature is
either fully done (UI + data + auth + edge cases + tests) or not started.

**§2.6 — Principle 6: always include a testing backdoor.** Pre-seed a login for
every role and provide a debug-only way to jump straight to any screen. It lives
behind a build/debug flag and must never be present in a production build.

**§2.7 — Principle 7: industry standards from day one.** Password policy, input
validation, authorization (RBAC plus per-user permissions), encryption at rest
and in transit, immutable audit logging, secure secret handling and
accessibility (WCAG AA) are built in from the start, never retrofitted.

**§2.8 — Principle 8: fix a defect everywhere it occurs, not only where it was
reported.** When a bug or bad pattern is found, fix it in every screen and flow
that shares the root cause. A fix that resolves only the reported case is
incomplete. Find all affected call sites first (grep the shared widget,
provider, RPC or migration), then fix and verify each. For example, a
misleading duplicate-email error must be corrected on every sign-up path
(patient, staff-code, request-access, invite-claim), not only on one.

**Definition of done (every phase).** A clean build on the target platform, 0
failing and 0 non-compiling tests, 0 analyzer errors, and a manual run-through
of the user-observable behaviour on an Android emulator. Never mark work
complete without a green build.

**Run and verify on a mobile emulator, then on a hosted dev project.** The
dev/test loop runs on an Android emulator against the local Supabase stack
(the emulator reaches the host stack at `http://10.0.2.2:64321`). Never use a
browser build as sign-off, because width, fonts, theme and plugin behaviour
differ from a real device. Two stages, both required: first remove all bugs
locally; then, before a phase is closed, apply the same migrations and seed to
a hosted dev project and re-test the flows there. Production is never migrated
or tested from a dev machine.

**Fixes must be cloud-portable.** Because everything graduates to a hosted
project, every fix must be expressed so it also holds there: in migrations,
SQL, seed or app code, never in a local-only Docker or `config.toml` setting
that cannot be reproduced on the hosted project. (The custom access-token hook,
for example, is enabled through `config.toml` locally but must be enabled
through the dashboard or Management API on a hosted project.)

**Phase-close flow checklist.** Before a phase that creates or changes a
user-facing flow is closed, write down every in-scope flow (sign-in, sign-out
and sign-up for the in-scope roles, plus the phase's own flows) and walk each
one: green on the emulator and local stack first, then on the hosted dev
project, then a final all-green sweep.

**Debugging discipline.** When a bug appears, do not throw more code at it or
flip settings hoping it resolves. Reproduce it and understand the root cause
first (runtime evidence, not guessing), then apply a single, carefully-scoped
fix that does not disturb working code. Never enter a loop where one fix breaks
something else.

**Commit discipline.** Small, atomic commits with meaningful messages. Never
skip hooks or bypass tests.

## 3. Roles and permissions — core architectural mandate

- **Multi-role from day one:** patient, doctor, nurse (with seniority, for
  example head nurse), lab technician / lab admin, pharmacist, clinic/hospital
  admin, super admin and, later, government / public health.
- **Authorization = RBAC plus fine-grained per-user permissions.** Two users with
  the same role may have different access (one admin can manage billing,
  another cannot). Model it as roles → permission sets, plus per-user grants and
  overrides, plus facility/resource scoping. Enforce it in the database
  (Supabase RLS and permission tables), not only in the UI.
- **Patient consent** governs all cross-actor data visibility, with an immutable
  audit trail of who accessed or changed what, and when.

## 4. How "no v2" is executed

- **Architect for 100% up front:** the data model, auth and permission system,
  role framework, consent, audit and interoperability are designed so nothing
  needs re-architecting later.
- **Build in complete, shippable phases:** each phase delivers a whole
  capability, never a half-feature, sequenced until the platform is complete.
  Work that a phase does not build is sequenced into a later phase, not cut.

## 5. Tech stack (decided)

- **Frontend:** Flutter (Dart), Riverpod, GoRouter, Material 3, `google_fonts`.
  Android primary, iOS secondary, responsive web. Codegen: Freezed and
  json_serializable.
- **Backend:** Supabase (PostgreSQL, Auth, Storage, Realtime, Edge Functions),
  with RLS on every table. Secrets come in through `--dart-define` or the
  environment and are never committed.
- **Secure storage:** `flutter_secure_storage`, purged on logout.
- **Interoperability:** the data model is HL7 FHIR-aligned where it pays off
  (Patient, Practitioner, Organization, Encounter, DiagnosticReport,
  Observation, Consent, Provenance).

The full dependency list with pinned versions and the reasoning behind each
choice is in [docs/STACK.md](docs/STACK.md).

### What NOT to Use

The patterns, packages and legacy APIs to avoid (for example RLS patterns that
recurse or re-evaluate per row, the legacy Riverpod provider types, unmaintained
packages such as `hive` and `qr_code_scanner`, hand-rolled offline sync, and
hardcoded keys) are listed, with the reason and the replacement for each, in the
**"What NOT to Use"** section of [docs/STACK.md](docs/STACK.md).

## 6. Design

- **Flat, modern, accessible.** Not neumorphism: its poor contrast is a real
  risk for older patients.
- **Three user-selectable themes**, each WCAG-AA in light and dark: **Sky
  Clinical** (sky-teal `#126E84` on `#F2FAFC`, the default), **Teal·Navy·Gold**
  (institutional) and **Cyan·Peach**. Full tokens and the switching
  architecture are in [docs/DESIGN-SYSTEM.md](docs/DESIGN-SYSTEM.md) §2.
  Contrast ratio at least 4.5:1, touch targets at least 48dp, reduced-motion
  respected.
- **Modern depth (3D/glass) is used moderately** and must never stand out. Keep
  it subtle and accessible.
- **Logo:** use only the files in `assets/brand/` (`wumi-health-primary.png` is
  the default; `wumi-health-corporate.png` is for legal and corporate
  surfaces). Never recolor, redraw, re-typeset, stretch or substitute a
  wordmark.
- **Living record:** `docs/DESIGN-SYSTEM.md` is updated in the same change as
  any design decision, mirroring `lib/core/theme/*`.
- **Show both light and dark** whenever a design or UI is presented.
- **Colors come from tokens only.** No hex `Color(0xFF…)` literals outside
  `lib/core/theme/app_color_tokens.dart`.

## 8. Compliance — Pakistan first

Ground compliance in Pakistani law first: PECA 2016, the Personal Data
Protection Bill 2023 (health data is sensitive personal data: explicit consent,
data-subject rights, breach notification) and NADRA rules for CNIC handling.
Encryption, RLS, consent management and immutable audit logging are built in
from day one. HIPAA/GDPR alignment matters only if the product expands to the
US or EU.

## 9. Testing backdoor (required — principle 6)

- A pre-seeded account for every role (patient, doctor, nurse / head nurse, lab,
  pharmacist, admin, super admin), with documented credentials, available in
  dev and test builds. They live in `supabase/seed.sql`.
- A debug-only "jump to screen" menu to reach any screen without walking the
  full flow (`lib/features/debug/`).
- Strictly behind a build/debug flag and excluded from production builds: the
  router references the debug menu only inside an `if (kDebugMode)` block, so a
  release build tree-shakes it out.

## 11. Defects from the previous build to not repeat

- Hardcoded Supabase keys, URL or project ref in source → use
  `--dart-define` / environment.
- Broken signup→profile linkage; CNIC stored with dashes; a uniqueness check
  that was never invoked → get the data boundary right (raw 13-digit CNIC,
  enforced unique, checked client-side and in the database).
- Logout not clearing secure storage → always purge tokens and PHI on logout.
- An RLS hole that let any user hijack booking slots, and non-atomic booking →
  use SECURITY DEFINER RPCs plus database constraints and transactions.
- A migration that referenced an undefined function, and audit-trigger
  regressions → migrations must apply cleanly and be tested.
- Three competing color palettes → one source of truth in design tokens.
- Dead code and a built-but-disabled dark theme → ship it wired, or do not ship
  it.
