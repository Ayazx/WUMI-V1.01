# Requirements: Wumi Health

**Defined:** 2026-06-07
**Core Value:** Every clinical interaction is captured once in a structured, consent-governed record that belongs to the patient and is reusable by every authorized provider, anywhere.

> **Scope note ("no v2"):** This is a single, complete build. Almost everything below is v1. Features that
> require a third-party credential the company must obtain are marked **(credential-gated)** — we build
> the integration point and stop to request the exact credential when its phase is reached; we never stub.
> The "v2 Requirements" section is intentionally empty; genuine exclusions are in **Out of Scope**.

## v1 Requirements

### Foundation & Platform (FND)

- **FND-01**: App runs on Android (primary), iOS, and responsive web from one Flutter codebase
- **FND-02**: Single source of design tokens (3-theme system — Sky Clinical default + Teal·Navy·Gold + Cyan·Peach, light+dark, locked D-57; flat, WCAG AA) — no palette drift
- **FND-03**: Secrets/config injected at build time (`--dart-define`/env); nothing sensitive committed to source
- **FND-04**: Supabase project provisioned in a non-India region; schema/config built region/host-portable
- **FND-05**: CI gates: secret scanning, `dart analyze` (0 errors), `flutter test`, and migrations apply cleanly
- **FND-06**: Dev-only testing backdoor — a pre-seeded account for every role + a debug "jump to any screen"; excluded from production builds
- **FND-07**: Offline-tolerant behavior — local action queue + idempotent operations so brief connectivity drops don't lose work
- **FND-08**: Internationalization-ready (externalized strings, directional widgets) for future Urdu/RTL

### Authentication & Identity (AUTH)

- **AUTH-01**: User can create an account with email + password (any actor type)
- **AUTH-02**: User can log in and stay logged in across launches (secure token storage)
- **AUTH-03**: User can log out from anywhere; logout purges all tokens/PHI from local storage
- **AUTH-04**: Password policy enforced (length + complexity) with a live strength meter; reset flow available
- **AUTH-05**: Patient identity is anchored to a CNIC stored as raw 13 digits, uniquely constrained (checked client + DB), displayed formatted
- **AUTH-06**: Every patient gets a unique App ID and a QR health card token
- **AUTH-07**: Re-authentication is required for sensitive actions
- **AUTH-08**: Phone/SMS OTP login & verification **(credential-gated: SMS gateway)**
- **AUTH-09**: NADRA CNIC e-KYC verification at registration **(credential-gated: NADRA "Nishan Pakistan")**
- **AUTH-10**: Multi-factor authentication — **TOTP authenticator app** (built-in, no external credential) and **SMS OTP** (credential-gated: SMS gateway); **required for staff/privileged roles**, optional for patients
- **AUTH-11**: Configurable session security — persistent (cached) login or opt-in lock/logout-on-app-close, with a selectable reopen factor (password / biometric / biometric+code / biometric+2FA); biometric unlock via device authentication
- **AUTH-12**: Step-up "Vault" gate — sensitive PHI (tests, visits, reports) held in an always-on, step-up-protected area (biometric or email/SMS code) with user-curated membership *(gate + mechanism Phase 1; clinical content Phase 3)*

### Authorization & Permissions (AUTHZ)

- **AUTHZ-01**: Roles exist for patient, doctor, nurse (incl. seniority e.g. head nurse), lab technician, lab admin, pharmacist, clinic/hospital admin, super admin
- **AUTHZ-02**: Permissions are data-driven (roles → permission sets) and resolved live from the database
- **AUTHZ-03**: Per-user permission overrides — two users with the same role can have different access
- **AUTHZ-04**: Facility/resource scoping — access is limited to the facility(ies) a user belongs to
- **AUTHZ-05**: Authorization is enforced at the database via RLS (UI gating is cosmetic only); no recursive-RLS, no privilege escalation, role never read from client-writable metadata
- **AUTHZ-06**: Admins can administer roles, permission sets, and per-user overrides via UI (gated by authority)
- **AUTHZ-07**: Permission/role changes take effect immediately for fine-grained checks (live table reads)

### Consent (CONSENT)

- **CONSENT-01**: A patient can grant a specific provider/facility access to their record or a record type, with optional expiry
- **CONSENT-02**: A patient can revoke access at any time; revocation removes access at the database immediately
- **CONSENT-03**: Consent is enforced in RLS for every cross-actor data read
- **CONSENT-04**: A patient can see who has accessed their record and when (patient-facing audit view)
- **CONSENT-05**: Break-glass / emergency access path (authorized clinician, high-severity audit + patient notification) — *architected now, policy finalized before hardening*

### Audit & Compliance (AUDIT)

- **AUDIT-01**: Every create/update/delete on PHI tables is recorded in an immutable, trigger-driven, append-only audit log (who, what, when, old→new)
- **AUDIT-02**: Reads of another patient's PHI are audited
- **AUDIT-03**: Audit records cannot be updated or deleted (revoked even from owners); optional tamper-evidence
- **AUDIT-04**: Data encrypted at rest and in transit; most-sensitive columns encrypted at the application layer

### Patient Record / FHIR Core (REC)

- **REC-01**: FHIR-aligned relational schema (Patient, Practitioner, Organization, Encounter, ServiceRequest, DiagnosticReport, Observation, MedicationRequest, MedicationDispense, Consent, Provenance, Appointment) + `fhir_extensions` JSONB
- **REC-02**: A single longitudinal patient record aggregates encounters, reports, prescriptions, and vitals across all facilities
- **REC-03**: Patient-facing views are read-only projections over the same core (one source of truth)
- **REC-04**: Digital health card renders demographics + QR; QR encodes only an opaque identifier (no PHI)

### Patient Experience (PAT)

- **PAT-01**: Patient can view their complete medical timeline (consent-scoped)
- **PAT-02**: Patient can view and edit their own profile and non-clinical medical info (allergies, etc.)
- **PAT-03**: Patient can view trend graphs for repeated vitals/lab values
- **PAT-04**: Patient can open/view their report files
- **PAT-05**: Patient cannot edit clinician-authored clinical facts (integrity)

### Clinical / Encounters (ENC)

- **ENC-01**: Provider can look up / register a patient by CNIC or QR scan (audited read)
- **ENC-02**: Provider can document an encounter (notes, diagnoses, vitals/observations)
- **ENC-03**: Provider can view a patient's cross-facility history at the point of care (consent-scoped)
- **ENC-04**: Provider can manage a care team for a patient/encounter

### Orders & Labs (LAB)

- **LAB-01**: Provider can order diagnostic tests (ServiceRequest)
- **LAB-02**: Lab sees an inbox of incoming orders (realtime)
- **LAB-03**: Lab can enter **structured** results (Observations) + attach report files (DiagnosticReport)
- **LAB-04**: Publishing a result posts it to the patient record and notifies the patient/provider

### Prescriptions & Pharmacy (RX)

- **RX-01**: Provider can e-prescribe medications (MedicationRequest)
- **RX-02**: Drug–allergy / drug–drug interaction checks (severity-tiered to avoid alert fatigue)
- **RX-03**: Pharmacy sees an inbox of prescriptions
- **RX-04**: Pharmacy can dispense and mark fulfilled (MedicationDispense), reflected in the patient record

### Scheduling (APPT)

- **APPT-01**: Patient and provider can create/manage appointments
- **APPT-02**: Booking is atomic — a slot cannot be double-booked or hijacked (DB exclusion constraint + RPC)
- **APPT-03**: Appointment reminders **(SMS/email credential-gated; in-app otherwise)**

### Records & Files (FILE)

- **FILE-01**: Upload report files (PDF/images) with metadata; images compressed before upload
- **FILE-02**: Files stored in private, RLS-/consent-scoped Storage; access via short-lived signed URLs
- **FILE-03**: Lock/archive sensitive records

### Facility & Admin (ADMIN)

- **ADMIN-01**: Admins manage facilities, staff, rooms, and services (scoped to their facility)
- **ADMIN-02**: Encounter/service billing (clinic-side), gated by a `billing.manage` permission to demonstrate per-user differences
- **ADMIN-03**: Facility/operations dashboards
- **ADMIN-04**: Payments / patient wallet **(credential-gated: payment gateway)**
- **ADMIN-05**: Sehat Sahulat Program (SSP) claims **(credential-gated: government/State Life API)**

### Notifications (NOTIF)

- **NOTIF-01**: Unified in-app notification center (orders, results, prescriptions, appointments, access events)
- **NOTIF-02**: SMS/email delivery channels **(credential-gated: SMS/email gateway)**

### Messaging (MSG)

- **MSG-01**: Structured pharmacist↔prescriber (and cross-actor clinical) secure-messaging threads — ask / clarify / resolve on a prescription, order, or record, with a thread lifecycle, recipient RLS, and immutable audit

### Analytics & AI (AI)

- **AI-01**: Admin/facility analytics dashboards
- **AI-02**: AI plain-language visit & report summaries **(credential-gated: LLM API)**
- **AI-03**: AI health recommendations / next-step suggestions **(credential-gated: LLM API)**
- **AI-04**: AI imaging (X-ray/CT/MRI) summaries **(credential-gated: vision/LLM API)**

### Accessibility & Quality (QUAL)

- **QUAL-01**: WCAG AA throughout (≥4.5:1 contrast, ≥48dp targets, labels, reduced-motion)
- **QUAL-02**: Low-end Android performance (obfuscated, split-per-abi, fast cold start)
- **QUAL-03**: Every UI screen prototyped as 2–3 design options and approved before Flutter implementation. All branding uses the canonical `assets/brand/` logo (never substituted); `DESIGN-SYSTEM.md` (the living design record) is read **and** updated each design step; and Phase 1's **Theme Foundation (D-57)** finalizes the light+dark palette before any screen is specced or built.
- **QUAL-04**: User-selectable **app theme** — the three approved themes (**Sky Clinical** default · **Teal·Navy·Gold** · **Cyan·Peach**), each light **and** dark, switchable at runtime and persisted; the token layer carries all three from the start (no re-architecture), independent of light/dark mode. Default = Sky Clinical. *(Theme infra + debug switch: Phase 1, with the D-57 implementation; user-facing Appearance picker: DF-15 → its target phase.)*

## v2 Requirements

None — this is a single complete build ("no v2"). Genuine exclusions are listed under Out of Scope.

## Out of Scope

| Feature | Reason |
|---------|--------|
| International markets (KSA / US / EU) | Pakistan-first; revisit only after the PK platform is solid |
| Telemedicine video consults | Separate real-time infra; sequence only after the core platform is complete |
| Wearables / IoT device integration | Not core to the record; future |
| Dedicated DICOM/PACS imaging archive | Start with file storage; migrate when imaging is at scale |
| Native desktop apps | Responsive web covers desktop |
| Full hospital ERP suite (finance / HR / supply-chain) | Beyond the clinical/record core (pharmacy inventory itself is deferred, not excluded — DF-76) |
| HL7v2 analyzer / device interface integrations | Manual/structured entry first; instrument integration later |
| External FHIR export endpoint | FHIR-aligned internally; public FHIR API deferred |
