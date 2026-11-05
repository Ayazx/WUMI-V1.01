# Product ↔ Code Gap Analysis

**Date:** 2026-11-05 · **Repo:** `Ayazx/WUMI-V1.01` @ `28f437b` · **Concept sources:** `vault/04_decks/wumi_global_deck_v5.pdf/.html`, `vault/04_decks/Wumi_VC_Answer_Bank.md`

Everything below is measured on the running stack (local Supabase, 129 migrations applied, seed loaded, patient login exercised on an Android 14 emulator), not read off the README.

---

## 1. What the code actually is

| Metric | Value | How measured |
|---|---|---|
| Migrations | 129 | `supabase/migrations` |
| Public tables | 54 | `information_schema.tables` |
| Tables under RLS | 54 / 54 | `pg_class.relrowsecurity` |
| RLS policies | 96 | `pg_policies` |
| Tables with audit trigger | 27 | `pg_trigger` (non-internal, name matches audit) |
| DB functions / RPCs | 126 | `information_schema.routines` |
| Dart source files | 393 | `git ls-files lib` |
| Dart test files | 110 | `git ls-files test` |
| pgTAP test files | 50 | `supabase/tests` |
| Domains implemented | auth, identity (CNIC), consent, vault, patients, clinicians, encounters, orders, labs, prescriptions, pharmacy, appointments, notifications, admin, offline outbox | `lib/features/*` |

Role surfaces that exist: patient, doctor, nurse, lab tech/admin, pharmacist, clinic admin, hospital admin, super admin.

---

## 2. Deck claim by claim

Legend: **HAVE** = built and runnable · **PARTIAL** = built with a known hole · **MISSING** = no code.

### Slide 3 / 8 — the three surfaces

| Deck claim | Verdict | Evidence / hole |
|---|---|---|
| Patient-held, consent-governed record | **HAVE** | `consents`, `pdpb_consents`, `record_shares`, consent feature (19 files) |
| Consent enforced in the DB kernel, denial always wins | **HAVE** | RLS on all 54 tables; `api_*` RPCs; deny paths tested in `supabase/tests` |
| Immutable audit of every access | **HAVE** | 27 audited tables + `provenance` |
| Anchored to national digital ID | **PARTIAL** | CNIC captured (`patient_identifiers`), QR lookup works; verification is a stub that returns *unverified* (`lib/core/identity/cnic_verification_service.dart`) — the deck already says this |
| Clinic OS: encounters, e-prescribing, orders | **HAVE** | `encounters`, `encounter_diagnoses`, `medication_requests`, `service_requests` + 67-file clinician feature |
| Clinic OS: scheduling | **HAVE (ahead of deck)** | `appointments`, `availability*`, booking RPCs, 40-file feature — deck lists this as *funded phase 07* |
| Clinic OS: billing | **MISSING** | no invoice/payment table, no screen |
| Lab rails: inbox + publish-to-record | **HAVE** | `lab` feature, `api_publish_report`, `diagnostic_reports`, `observations` |
| Pharmacy rails: fail-closed DDI | **HAVE (deck says "in flight")** | `drug_interactions`, `api_check_medication_safety`, `medication_dispenses`, 25-file feature |
| **2.5 % transaction rails** | **MISSING** | zero payment/ledger/fee code — no way to charge a clinic or a lab |
| **RWD / RWE data stream** | **MISSING** | no research consent purpose, no anonymisation, no export |
| One national-ID adapter per market | **MISSING** | PK-only, no adapter interface; zero references to NPHIES / ABDM / EHDS |

### Slide 8 — "What ships today"

| Claim | Verdict |
|---|---|
| National ID / QR lookup | **HAVE** (scan card → record) |
| Clinician encounter loop, sub-minute logging, e-Rx, lab orders | **HAVE** |
| Lab inbox, structured results auto-publish | **HAVE** |
| Longitudinal timeline, PIN-gated vault | **HAVE** (`vault_items`, `vault_pin`, `vault_grants`) |
| Free-text PHI encrypted at rest | **HAVE** (`cryptography` + column encryption) |
| Pharmacy DDI engine | **HAVE** — stop calling it "in flight" |

### Slide 12 — the phase ladder

| Phase | Deck status | Reality |
|---|---|---|
| 00–05 | closed | **closed** |
| 06 pharmacy safety | in flight | **closed** |
| 07 scheduling & atomic booking | funded by raise | **closed** (shipped early) |
| 08 facility billing | funded by raise | **not started** |
| 09 hardening / break-glass | funded by raise | **largely closed** (`break_glass_grants`, addenda, MFA, biometrics, offline outbox) |
| 10 notifications | after first clinics | **closed** (`notifications`, `appointment_reminders`, device scheduler) |
| 11 clinical messaging | after first clinics | **not started** (no chat/thread tables) |
| 12 analytics & AI | after first clinics | **not started** (0 model calls in the codebase) |

### Slides 10–11 — the revenue engines

| Engine | What code needs | Reality |
|---|---|---|
| Subscriptions ($2K/clinic/yr) | price list, invoice, receipt, dunning, per-facility plan | **nothing** |
| Rails take (2.5 %) | transaction ledger, fee accrual on lab orders/dispenses, statements | **nothing** |
| Pharma/RWE + promotion | research consent class, de-identification, cohort export, detailing catalogue | **nothing** |

The app is a working clinical product that **cannot collect a single shilling**. That is the single largest gap between the deck and the code.

### Also claimed, worth knowing

| Item | Reality |
|---|---|
| HL7 FHIR alignment | **HAVE** — patient / encounter / observation / practitioner / appointment / provenance / condition / allergy / service request / medication request tables mirror FHIR shapes |
| Public FHIR export API | deliberately out of scope (`docs/REQUIREMENTS.md`) — keep it that way |
| iOS | **never built** (no full Xcode on this box; nothing in the repo shows iOS verification) |
| Web | scaffold only, untested |
| Urdu / regional languages | **MISSING** — `l10n` has `app_en.arb` only |
| Telemedicine, wearables, DICOM, HL7v2, hospital ERP | out of scope per requirements — consistent with the deck, which does not promise them |

---

## 3. Deck numbers are stale — fix before the next investor send

The deck and answer bank are frozen at July 2026. Any diligence pass that opens the repo will see different, mostly *better*, numbers — but a mismatch reads as carelessness.

| Claim | Deck / Answer bank | Actual today |
|---|---|---|
| Tables under RLS | 40 | 54 |
| Policies | 110 | 96 (define the metric — per-table policies were consolidated) |
| Audited tables | 26 | 27 |
| Migrations | 99 | 129 |
| Production source files | 321 | 393 |
| Security assertions | 748 | 1192 (pgTAP, measured — see §4) |
| Phases closed | 6 / 13 | 8 / 13 (06, 07, 10 closed since) |
| Pharmacy DDI | "in flight" | shipped |
| Scheduling | "funded phase" | shipped |

Do not silently bump the numbers: recount, then rewrite slide 9, slide 12 and answer-bank §C/§D once, consistently.

---

## 4. Test evidence

Re-run on this machine on 2026-11-05, not copied from the README:

| Suite | Result |
|---|---|
| `flutter test` | **PASS** — 999 passed, 1 skipped |
| `npx supabase@3.0.0 test db` (pgTAP) | **PASS** — 49 files, 1192 assertions, 46 s |

The answer bank's "748 passing security assertions" is therefore a 40 % understatement of the current DB suite. Recount and restate (§3).

---

## 5. What "reaching the concept" actually requires

Ordered by what unblocks revenue, not by what is fun.

### Track A — Billing (unblocks Engine 1)
- Tables: `facility_plans`, `invoices`, `invoice_lines`, `payments`, `receipts`; RLS + audit + pgTAP.
- RPCs: `api_create_invoice`, `api_record_payment`, `api_void_invoice`, `api_facility_revenue_summary`.
- UI: clinic-admin billing screen, patient receipt in timeline, super-admin plan assignment.
- Exit: a clinic admin prices a visit, issues an invoice, records cash, patient sees the receipt in the timeline. Deck's "$2,000/clinic/year" becomes measurable.

### Track B — Rails (unblocks Engine 2)
- `transaction_ledger` written by the existing append paths (lab order publish, dispense, appointment), fee rows accruing at a configurable take rate, per-facility statements, super-admin reconciliation.
- No gateway dependency: accrual works offline; card/UPI/wallet settlement plugs in behind one interface later.
- Exit: every lab order and dispense produces a fee row; monthly statement per facility; take rate is a setting, not code.

### Track C — Market adapter (unblocks the expansion story)
- `IdentityAdapter` interface (CNIC now, OPID/NPHIES/ABHA behind it), per-facility currency/timezone/locale (timezone already exists), Urdu l10n.
- Exit: adding a second market = one adapter class + config, no core change.

### Track D — Consent-for-research + de-identification (unblocks Engine 3)
- New consent purpose, cohort query under k-anonymity, export job, audit trail, patient-facing research opt-in/out.
- Exit: consented cohort export with no direct identifiers and a full audit record.

### Track E — Clinical AI (Phase 12)
- Encounter-note drafting, record summary, DDI explanation — every call reader-scoped by the same consent rules, with an eval harness and clinical-safety thresholds before enabling.
- Exit: eval set green, feature flagged per facility.

### Track F — Messaging (Phase 11)
- Threads scoped to an encounter + consent, push/notification reuse.
- Exit: clinician ↔ patient message with audit and consent gate.

### Track G — Platform credibility
- iOS build + smoke run, web build decision (ship or delete the scaffold), public FHIR export deferred deliberately.

---

## 6. Sequencing against the deck's milestones

| Deck milestone | Code prerequisite |
|---|---|
| M0 · 6 pilots live | Track A (a pilot that cannot invoice is a demo, not a pilot) |
| M3–6 · guided pilots | A + B, pharmacy and lab flows already fine |
| M6–9 · 15 paying clinics | A + B + F (messaging is the #1 clinic request after billing) |
| M9–12 · 25 clinics, ~$200K consumed | + C (localisation/Urdu) + E (AI drafting is the retention lever) |
| M15–21 · seed window | + D (data licensing story must be demonstrable, not narrated) |
| M24 · market #2 | C proven on a second adapter |

Rough effort at current pace (founder-only, working solo): A ≈ 2 weeks, B ≈ 3 weeks, C ≈ 2 weeks, D ≈ 3 weeks, E ≈ 3 weeks, F ≈ 2 weeks.

---

## 7. Contradictions to resolve in the narrative

1. **"2.5 % of transactions, paid by businesses"** — no settlement licence is described anywhere, and the local pricing question is still open. Frame it as a platform fee invoiced to the facility, billed through Track A/B, not as payment processing.
2. **"Sub-second encounters" / "sub-minute"** — both appear in the deck. Pick one and match it to what the emulator actually shows.
3. **AI** — the answer bank locks AI into "planned, Phases 10–12". Track E must not ship before that language changes, or the consistency lock breaks.
4. **Payload claims about traction** (748 assertions, 6/13 phases) — reconcile with §3 before any submission.

---

## 8. Verification recorded on 2026-11-05

| Check | Result |
|---|---|
| `npx supabase@3.0.0 start` (129 migrations + seed) | clean |
| Seeded logins | 9 users present in `auth.users` |
| Android build | `app-dev-debug.apk` and `app-dev-release.apk` both built |
| Patient sign-in on emulator (API 34) | success, `auth.sessions` row for `patient@wumihealth.dev` |
| Patient home | health card `WMH-SH36G8PD` + QR, 5 visits / 2 reports / 10 meds, live timeline entry |
| Staff sign-in (clinic admin) | reached 2FA enrolment screen, then stalled on a spinner — unresolved, needs a look |
| `flutter test` | **999 passed, 1 skipped** (0 failures) |
| `supabase test db` | **49 files, 1192 assertions, PASS** |

---

## 9. Next two weeks (concrete)

1. Create `facility_plans` + `invoices` + `payments` migration with RLS, audit and pgTAP.
2. Clinic-admin billing screen: plan, issue invoice, record payment.
3. Patient receipt row in the timeline.
4. Re-export deck with corrected §3 numbers and the "phase 06/07/10 shipped" status.
5. Fix the staff 2FA enrolment stall observed on the emulator — it blocks every staff-role demo.
