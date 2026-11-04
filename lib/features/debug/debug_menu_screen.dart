import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/outbox/outbox_database.dart';
import '../../core/outbox/outbox_entries.dart';
import '../../core/outbox/outbox_provider.dart';
import '../../core/providers/theme_mode_provider.dart';
import '../../core/routing/route_names.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/theme/app_theme_extension.dart';
import '../../l10n/app_localizations.dart';
import 'seed_accounts.dart';

/// Debug-only screen providing role-jump navigation and seed account info.
///
/// SECURITY (T-00-14 / T-00-15 / D-10 / D-11):
/// This file is ONLY imported from within `_debugRoutes` in app_router.dart,
/// which is guarded by `if (kDebugMode)`. AOT tree-shaking physically removes
/// this class and [SeedAccounts] from release APKs. Plan 05 CI verifies
/// absence via symbol-map grep. Do NOT import this file from any other location.
///
/// This file does NOT contain a kDebugMode guard internally — the router is the
/// gate. Importing it from a non-debug context would defeat the purpose.
class DebugMenuScreen extends ConsumerWidget {
  const DebugMenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    // Role-shell entries: (label, route path). Plan 01-07 — these jump straight
    // to each role's HOME shell (the bare /patient … skeleton routes were
    // superseded by the StatefulShellRoute shells under /<role>/home).
    //
    // Plan 04-08 (D4-02): the DOCTOR + NURSE home rows now open the REAL clinician
    // worklist (composition ① — today's patients / my open orders / draft
    // encounters + a Find-patient CTA), wired to live AUDITED counts via
    // api_get_clinician_worklist. Sign in as the dev DOCTOR or NURSE seed first —
    // the dev clinical seed (D4-33) gives them today's encounters + open orders so
    // the worklist opens populated (not "0" tiles). The /doctor/patients +
    // /nurse/tasks tabs render the same worklist body.
    //
    // NOTE: the debug jump bypasses the GoRouter redirect; a seed account must be
    // signed in for the shell to resolve its auth-scoped content (the live
    // adminHasStaffManage gate, the greeting email, etc.).
    final roles = [
      (l10n.debugScreenPatientHome, RouteNames.patientHome),
      (l10n.debugScreenDoctorHome, RouteNames.doctorHome),
      (l10n.debugScreenNurseHome, RouteNames.nurseHome),
      (l10n.debugScreenLabHome, RouteNames.labHome),
      (l10n.debugScreenPharmacistHome, RouteNames.pharmacistHome),
      (l10n.debugScreenAdminHome, RouteNames.adminHome),
      (l10n.debugScreenSuperAdminHome, RouteNames.superAdminHome),
    ];

    // Patient sub-screen placeholders (Plan 01-07): (label, route). The Records
    // tab is the REAL medical timeline as of Plan 03-03 (PAT-01) — reached via
    // RouteNames.patientRecords (the patient shell's tab-3 branch now delegates
    // to TimelineScreen). Its detail + add-record sheets open from within the
    // timeline (a row tap → detail sheet; the "Add a record" CTA → add sheet),
    // so they are reachable once the timeline is. The dev clinical seed (D3-01)
    // supplies the sample rows, so it opens populated (sign in as the dev
    // patient seed account first so api_get_my_timeline has a real auth.uid()).
    final roleShellExtras = <(String, String)>[
      (l10n.debugScreenHealthCard, RouteNames.healthCard),
      (l10n.debugScreenTimeline, RouteNames.patientRecords),
      // Patient-reported medical info (Plan 03-04, PAT-02/PAT-05). Opens on the
      // dev clinical seed (a provider-recorded penicillin allergy + a patient
      // dust-mite allergy) — sign in as the dev patient seed account first so
      // api_get_my_medical_info has a real auth.uid(). Its add-fact + provider-
      // fact-detail sheets open from within the screen (the section CTAs / a
      // provider-row tap), so they are reachable once this screen is.
      (l10n.debugScreenMedicalInfo, RouteNames.patientMedicalInfo),
      // Trends hub + a per-metric detail (Plan 03-05, PAT-03). Opens on the dev
      // clinical seed (5 chartable vitals — BP/HR/weight/glucose/BMI, each ≥2
      // same-unit readings) — sign in as the dev patient seed account first so
      // api_get_my_trends has a real auth.uid(). The metric-detail entry deep-
      // links the HR series (8867-4) to exercise the :metric route + the
      // featured full detail (band + shape markers + tap-value).
      (l10n.debugScreenTrends, RouteNames.patientHealth),
      (
        l10n.debugScreenTrendDetail,
        RouteNames.patientTrendDetail.replaceFirst(':metric', '8867-4'),
      ),
      // Reports list (Plan 03-06, PAT-04). Opens on the dev clinical seed (2
      // attachment rows — an HbA1c PDF + a CBC PNG for the dev patient) — sign in
      // as the dev patient seed account first so the RLS-scoped attachments read
      // has a real auth.uid(), and run `bash scripts/seed_report_files.sh` after
      // `supabase db reset` so the sample BYTES exist in the private reports
      // bucket (an open then resolves a real file via a signed URL). The report
      // viewer + PDF exports open from within the list (a row's overflow / the
      // export menu), so they are reachable once this screen is.
      (l10n.debugScreenReports, RouteNames.patientReports),
      // Access history (Plan 03-07, CONSENT-04). Opens on the dev clinical seed
      // — sign in as the dev patient seed account first so the owner-scoped
      // api_get_my_access_history has a real auth.uid(). The seed includes a
      // cross-actor READ (the Dev Doctor viewed the dev patient's encounter) +
      // a break-glass grant, so the enriched receipt list + the HIGH-visibility
      // break-glass banner are both UAT-visible without walking a full flow.
      (l10n.debugScreenAccessHistory, RouteNames.patientAccessHistory),
      (l10n.debugScreenPatientProfile, RouteNames.patientProfile),
      // Profile edit (Plan 03-08, PAT-02). The tiered form (emergency-contact
      // free · email/phone via OTP · name/DoB/gender/address/blood-group read-
      // only-deferred DF-47 · CNIC never editable). Sign in as the dev patient
      // seed first so api_get_my_record has a real auth.uid(); the email/phone
      // change sheet opens from within the screen (the "Change" row action).
      (l10n.debugScreenProfileEdit, RouteNames.patientProfileEdit),
      // Settings hub + Appearance picker (Plan 03-09, QUAL-04/DF-15). The hub
      // links Appearance + the built Security Settings; the Appearance picker is
      // the user-facing 3-theme (Sky Clinical / Teal·Navy·Gold / Cyan·Peach) ×
      // Light/Dark/System switcher over the wired theme providers (live-apply,
      // now persisted). Opens directly — no sign-in needed (pure UI over prefs).
      (l10n.debugScreenSettings, RouteNames.patientSettings),
      (l10n.debugScreenAppearance, RouteNames.patientAppearance),
      // Record-sharing section (Plan 04-09, D4-13): the Private/Open posture
      // control (step-up-gated) + per-item hide/reveal (FND-06).
      (l10n.debugScreenRecordSharing, RouteNames.patientRecordSharing),
    ];

    // Auth + admin screen entries (Plan 01-06): (label, route). Each opens the
    // real screen directly without walking the flow (FND-06 / D-11). The
    // verify-email entry seeds a masked email + a dev OTP (D-56c); the admin
    // user-detail entry seeds a mock :userId (the screen resolves it from the
    // RLS-scoped list, so a non-matching id simply shows the generic state).
    final authScreens = <(String, String)>[
      (l10n.debugScreenLogin, RouteNames.login),
      (l10n.debugScreenRegister, RouteNames.register),
      (
        l10n.debugScreenVerifyEmail,
        '${RouteNames.verifyEmail}?email=dev%40wumihealth.dev&debugOtp=123456',
      ),
      (l10n.debugScreenForgotPassword, RouteNames.forgotPassword),
      (
        l10n.debugScreenResetPassword,
        '${RouteNames.resetPassword}?email=dev%40wumihealth.dev',
      ),
      (l10n.debugScreenAwaitingApproval, RouteNames.pendingApproval),
      // MFA + phone (Plan 01-08). The MFA setup screen enrolls a real TOTP
      // factor against the signed-in seed account; phone-add shows the
      // kDebugMode test-OTP path. (These bypass the redirect — sign in first.)
      (l10n.debugScreenMfaSetup, RouteNames.mfaSetup),
      (l10n.debugScreenMfaChallenge, RouteNames.mfaChallenge),
      (l10n.debugScreenPhoneAdd, RouteNames.phoneAdd),
      (l10n.debugScreenAdminUsers, RouteNames.adminUsers),
      (
        l10n.debugScreenAdminUserDetail,
        RouteNames.adminUserDetail.replaceFirst(
          ':userId',
          'd0000000-0000-0000-0000-000000000002',
        ),
      ),
      (l10n.debugScreenAdminPermCatalog, RouteNames.adminPermCatalog),
      // Biometric lock + Vault (Plan 01-09 / 03-11). The lock screen is normally
      // an overlay above the router (app.dart); the debug route renders the same
      // widget for visual review. The Vault is now the REAL DF-09/DF-33 unlock
      // ladder at /vault (Plan 03-11): opening it shows the immersive Glass-Sky
      // gate → biometric (falls to the PIN keypad on an un-enrolled emulator) →
      // set-now-if-unset → the curated list once a live grant is minted. Sign in
      // as the dev patient seed first (api_vault_unlock needs a real auth.uid();
      // the seed sets PIN 246810 + vaults 2 rows so it opens populated). The PIN
      // set / reset screens are also reachable directly for visual review.
      (l10n.debugScreenBiometricLock, RouteNames.debugBiometricLock),
      (l10n.debugScreenVaultGate, RouteNames.vaultGate),
      (l10n.debugScreenVaultPinSet, RouteNames.vaultPinSet),
      (l10n.debugScreenVaultPinReset, RouteNames.vaultPinReset),
      // Security Settings + integration-point + splash screens (Plan 01-10).
      // The DF-08/DF-13 email-delivery + SMS-gateway integration screens are
      // reached ONLY from here (the locked §5.1 uses inline "coming soon", not
      // tappable rows — founder-approved 2026-06-22).
      (l10n.debugScreenSecuritySettings, RouteNames.securitySettings),
      (l10n.debugScreenEmailDelivery, RouteNames.accountEmailDelivery),
      (l10n.debugScreenSmsGateway, RouteNames.accountSmsGateway),
      (l10n.debugScreenSplash, RouteNames.splash),
      // A5 offline/outbox dead-letter surface (Plan 02-07, DF-02/D2-25). Seeds
      // a `failed` row (see _seedOutboxDeadLetterRow below) so it opens
      // populated per UI-CONVENTIONS §1.4 / UI-SPEC §305.
      (l10n.debugScreenOutboxDeadLetter, RouteNames.outboxDeadLetter),
      // A1 identity-capture screen (Plan 05, D2-19/D2-21). Opens directly;
      // sign in as a seed account first so the save RPC has a real auth.uid().
      (l10n.debugScreenIdentityCapture, RouteNames.identityCapture),
      // A3 consent grant/revoke list (Plan 06, CONSENT-01/02). Opens directly;
      // sign in as a seed account first so api_list_my_consents has a real
      // auth.uid(). The list is empty until the signed-in account has real
      // consents.rows (e.g. seeded via api_request_consent as a provider, or
      // directly via SQL) — matching the debug-menu convention of showing
      // the real RLS-scoped state rather than injecting mock data
      // client-side. NOTE (CR-02, 02-REVIEW.md): there is no
      // patient-initiated "Grant access" UI this phase (it required a real
      // grantee-lookup mechanism that does not exist yet) — only
      // provider-initiated requests (Approve/Deny) are exercised from here.
      (l10n.debugScreenConsentList, RouteNames.consentList),
      // A4a/b/c claim flow (Plan 09, D2-05/§A4). Sign in as a seed account
      // first (A4a reuses the live GoTrue session to call updateUser;
      // A4b/A4c call the claim RPCs as the signed-in caller). A4b/A4c target
      // the LOCAL/DEV-ONLY seeded unclaimed patient (supabase/seed.sql,
      // patients.id 'c9000000-0000-0000-0000-000000000001', CNIC
      // 1111100000999, claim code '654321' — 6-digit numeric, matching
      // OtpCodeField's digits-only/length-6 constraint, Plan 02-08 Rule-1
      // fix) — never applied on cloud (Review HIGH dev-seed-leakage; the seed
      // lives in seed.sql, not a migration, so `db push` never creates it).
      (l10n.debugScreenForcedChangePassword, RouteNames.forcedChangePassword),
      (
        l10n.debugScreenClaimRedeem,
        '${RouteNames.claimRedeem}?patientId=c9000000-0000-0000-0000-000000000001',
      ),
      (l10n.debugScreenClaimProbe, RouteNames.claimProbe),
    ];

    // Clinician lookup / scan / register (Plan 04-02, ENC-01): (label, route).
    // Sign in as the dev DOCTOR or NURSE seed account first — api_lookup_patient /
    // api_register_patient / api_start_treatment_encounter gate on the provider's
    // encounter.write, so they run as the signed-in clinician. The scan entry
    // carries a SEEDED resolvable card_token (`wumi-dev-scan-card-c90003` on the
    // dev registered/unclaimed patient c9…03, supabase/seed.sql) so the scan→
    // result→open leg is exercisable WITHOUT a live camera (FND-06). Register opens
    // the form directly (the duplicate-CNIC 7777700001111/… routes are exercised by
    // entering a seeded CNIC).
    // The point-of-care record (Plan 04-03, ENC-03) opens the dev patient's record
    // (e0…d1, the Phase-3 dev clinical seed) directly. Sign in as the dev DOCTOR
    // first — the seed gives the Dev Doctor a LIVE in-progress encounter (the …0038
    // treatment grant) at the Dev Clinic for this patient, so api_get_clinician_summary
    // is authorised and the Private facility-scoping surfaces the Dev-Clinic rows: a
    // safety summary (penicillin + dust-mite allergies, hypertension + diabetes
    // problems, metformin + paracetamol meds, recent vitals) above the reused timeline
    // (the vaulted HbA1c report + first visit stay hidden — the …0055 vault deny).
    final clinicianScreens = <(String, String)>[
      (l10n.debugScreenClinicianLookup, RouteNames.clinicianPatientLookup),
      (
        l10n.debugScreenClinicianScan,
        '${RouteNames.clinicianPatientLookupScan}?debugToken=wumi-dev-scan-card-c90003',
      ),
      (l10n.debugScreenClinicianRegister, RouteNames.clinicianRegisterPatient),
      (
        l10n.debugScreenClinicianRecord,
        // Thread the seeded in-progress encounter (ec…d4) so the record's
        // "Document encounter" action documents it (Plan 04-04, ENC-02).
        '${RouteNames.clinicianPatientRecordPath('e0000000-0000-0000-0000-0000000000d1')}'
            '?encounterId=ec000000-0000-0000-0000-0000000000d4',
      ),
      // Encounter documentation (Plan 04-04, ENC-02). Sign in as the dev DOCTOR
      // first — the `new` sentinel CREATES a fresh in-progress encounter on
      // finalize (minting the …0038 grant at the Dev Clinic …c1), so it does NOT
      // consume the seeded in-progress grant (ec…d4) the record entry relies on.
      // The form opens blank (a fresh visit): fill class/note/ICD-10 dx/vitals →
      // Finalize → addendum. The dev patient is e0…d1 ("Dev Patient").
      (
        l10n.debugScreenClinicianEncounter,
        RouteNames.clinicianEncounterPath(
          patientId: 'e0000000-0000-0000-0000-0000000000d1',
          organizationId: '00000000-0000-0000-0000-0000000000c1',
          patientName: 'Dev Patient',
        ),
      ),
      // Order tests (Plan 04-05, LAB-01, composition ⑦). Sign in as the dev DOCTOR
      // (or NURSE) first — the order derives ownership FROM the seeded in-progress
      // encounter ec…d4 (Dev Clinic; the doctor holds the …0038 grant +
      // service_request.write). Search LOINC → multi-select "Selected (n)" →
      // priority → reason → optional patient-fulfillable → "Place N orders". A
      // patient-fulfillable order then surfaces in the dev patient's timeline.
      (
        l10n.debugScreenClinicianOrderTest,
        RouteNames.clinicianOrderTestPath(
            'ec000000-0000-0000-0000-0000000000d4'),
      ),
      // E-prescribe (Plan 04-06, RX-01, composition ⑧). Sign in as the dev DOCTOR
      // first — the prescription derives ownership FROM the seeded in-progress
      // encounter ec…d4 (Dev Clinic; the doctor holds the …0038 grant +
      // medication_request.write). Search a medicine (RxNorm/formulary) → structured
      // dosage → Prescribe. The dev patient (e0…d1) has a seeded PENICILLIN allergy,
      // so picking Amoxicillin / Co-amoxiclav fires the red allergy-match alert and
      // the Prescribe CTA stays DISABLED until the recorded override is checked. A
      // NURSE sees the doctor-only permission-denied copy (the DB is the boundary).
      (
        l10n.debugScreenClinicianPrescribe,
        RouteNames.clinicianPrescribePath(
          encounterId: 'ec000000-0000-0000-0000-0000000000d4',
          patientId: 'e0000000-0000-0000-0000-0000000000d1',
        ),
      ),
      // File upload (Plan 04-07, FILE-01/02, composition ⑨). Sign in as the dev
      // DOCTOR first — the upload derives ownership FROM the seeded in-progress
      // encounter ec…d4 (Dev Clinic; the doctor holds the …0038 grant +
      // has_patient_access). Pick "What is this?" → Add file (PDF or a photo we
      // compress) → the unified list shows each file done (✓) or a live progress
      // bar. The server MINTS the path (never client-trusted); the dev patient is
      // e0…d1. A > 10 MB file shows the honest reject copy.
      (
        l10n.debugScreenClinicianUpload,
        RouteNames.clinicianUploadFilePath(
          encounterId: 'ec000000-0000-0000-0000-0000000000d4',
          patientId: 'e0000000-0000-0000-0000-0000000000d1',
        ),
      ),
      // Care thread / visit detail (Plan 04-11, D4-35/36, composition ⑪). Sign in as
      // the dev DOCTOR first — the thread is the AUDITED cross-actor api_get_care_thread
      // over the seeded THREADED visit (episode "Hypertension management" groups the two
      // finished visits + the current in-progress ec…d4; a Metformin refill→original;
      // an order→result). Opens on a populated spine (later ↑ / current / earlier ↓);
      // each card is tappable, "Name this episode" + Book-follow-up / Order-a-test /
      // Refill form the links silently.
      (
        l10n.debugScreenCareThread,
        RouteNames.clinicianVisitDetailPath(
            'ec000000-0000-0000-0000-0000000000d4'),
      ),
      // Provider badge (Plan 04-10, DF-45). Sign in as the dev DOCTOR first —
      // api_get_my_provider_badge issues/returns the caller's own badge (the seed
      // fixes the Dev Doctor's token to 'wumi-dev-provider-badge-doctor'); a
      // patient/admin caller is refused (provider-only).
      (l10n.debugScreenClinicianBadge, RouteNames.clinicianBadge),
      // Patient-side scan-provider-badge (Plan 04-10, DF-45). Sign in as the dev
      // PATIENT first (the grant is patient-owned + needs their patients row). The
      // seeded ?debugToken resolves the Dev Doctor WITHOUT a live camera → the
      // confirm → the STANDARD api_grant_consent (the grant then shows in the
      // consent list). The grant needs the patient's own identity saved.
      (
        l10n.debugScreenScanProviderBadge,
        '${RouteNames.patientScanProviderBadge}?debugToken=wumi-dev-provider-badge-doctor',
      ),
    ];

    // Lab (Phase 5) screens: (label, route path). Plan 05-04 registers the REAL
    // realtime order inbox (LAB-02, composition ①) + the Task-1 subscribe spike.
    // Sign in as the dev LAB TECH (lab.tech@wumihealth.dev) or LAB ADMIN
    // (lab.admin@wumihealth.dev) — both sit at the Wumi Dev Diagnostic Lab (…fa).
    // The dev clinical seed (05-01) supplies UNCLAIMED lab orders (CBC/CMP, global
    // visibility) + one order PRE-ACCEPTED by the dev lab tech, so the inbox opens
    // populated (Available + In-progress lanes) rather than "0" tiles. INSERT a
    // second-session order via MCP execute_sql (api_create_service_request,
    // fulfillment_actor='lab') to watch it arrive live. The spike is the isolated
    // postgres_changes diagnostic (own 'lab-inbox-spike' topic) — Start it after
    // signing in as the lab tech to confirm the four A2 behaviours.
    final labScreens = <(String, String)>[
      (l10n.debugScreenLabInbox, RouteNames.labHome),
      (l10n.debugScreenLabRealtimeSpike, RouteNames.debugLabRealtimeSpike),
      // Order detail (Plan 05-05, LAB-02, composition ②). Sign in as the dev LAB TECH
      // (lab.tech@wumihealth.dev) at the Dev Diagnostic Lab (…fa). CLAIMABLE opens the
      // UNCLAIMED CBC (5a…a1) → the minimal pre-claim view (App-ID · test · priority ·
      // time + Accept; NO reason, NO age/sex); tap Accept → the AUDITED reveal
      // (decrypted reason 🔓 + age/sex) → Enter results / Put on hold / Reject….
      // ACCEPTED opens the order PRE-ACCEPTED by this lab tech (5a…a3, In-progress)
      // straight into the revealed view (D5-32/33).
      (
        l10n.debugScreenLabOrderClaimable,
        RouteNames.labOrderDetailPath('5a000000-0000-0000-0000-0000000000a1'),
      ),
      (
        l10n.debugScreenLabOrderAccepted,
        RouteNames.labOrderDetailPath('5a000000-0000-0000-0000-0000000000a3'),
      ),
      // Result-entry grid (Plan 05-09, LAB-03, composition ③) — a MINIMAL placeholder
      // that THIS plan (05-05) registers; the real grid lands in 05-09 at the same
      // route (reached in normal flow via "Enter results" on an accepted order).
      (
        l10n.debugScreenLabResultEntry,
        RouteNames.labResultEntryPath('5a000000-0000-0000-0000-0000000000a3'),
      ),
      // Results tab (Plan 05-10, LAB-03, composition ④) — the my-work list over
      // api_get_lab_results (…0088). Sign in as the dev LAB TECH
      // (lab.tech@wumihealth.dev). A report appears here once you've STARTED one
      // (open the result grid on the accepted order 5a…a3 → it get-or-creates a
      // 'registered' draft report), shown as a "Draft" row with Resume ›.
      (l10n.debugScreenLabResults, RouteNames.labResults),
    ];

    // Pharmacy (Phase 6) screens: (label, route path). Plan 06-09 registers the
    // REAL realtime prescription inbox (RX-03, UI-SPEC §1) + the Task-1 subscribe
    // spike over the masked pharmacy_inbox_feed (D6-39). Sign in as the dev
    // PHARMACIST (pharmacist@wumihealth.dev) — sits at the Wumi Dev Pharmacy (…fb).
    // The dev clinical seed (06-03) supplies UNCLAIMED prescriptions (global
    // visibility) so the inbox opens populated (New lane) rather than "0" tiles.
    // Trigger a feed change via MCP execute_sql (api_create_medication_request as the
    // dev doctor, or UPDATE an inbox-eligible script) to watch it arrive live. The
    // spike is the isolated postgres_changes diagnostic (own 'pharmacy-inbox-spike'
    // topic) — Start it after signing in as the pharmacist to confirm the masked
    // payload shape.
    final pharmacyScreens = <(String, String)>[
      (l10n.debugScreenPharmacyInbox, RouteNames.pharmacistHome),
      (
        l10n.debugScreenPharmacyRealtimeSpike,
        RouteNames.debugPharmacyRealtimeSpike,
      ),
      // Prescription detail (Plan 06-10, RX-03, composition ②). Sign in as the dev
      // PHARMACIST (pharmacist@wumihealth.dev) at the Dev Pharmacy (…fb). CLAIMABLE
      // opens the UNCLAIMED global amoxicillin (ed…f1) with NO navigation `extra` →
      // the screen renders the RPC's MASKED pre-claim branch (App-ID · coarse class ·
      // priority · time + Accept; NO drug name), proving the cold-start path never
      // dead-ends (T-06-45); tap Accept → the atomic claim → the AUDITED reveal (drug
      // + structured dosage + decrypted instructions 🔓 + age/sex) → Dispense… / Put
      // on hold / Decline…. ACCEPTED opens the script this pharmacy already holds
      // (ed…f3, simvastatin) straight into the revealed view (D6-29). ids are the
      // seed's literal medication_request ids (supabase/seed.sql).
      (
        l10n.debugScreenPharmacyRxClaimable,
        RouteNames.pharmacistPrescriptionDetailPath(
            'ed000000-0000-0000-0000-0000000000f1'),
      ),
      (
        l10n.debugScreenPharmacyRxAccepted,
        RouteNames.pharmacistPrescriptionDetailPath(
            'ed000000-0000-0000-0000-0000000000f3'),
      ),
      // Dispense screen (Plan 06-11, RX-02/RX-04, UI-SPEC §3). Sign in as the dev
      // PHARMACIST (pharmacist@wumihealth.dev, Dev Pharmacy …fb) — this jumps
      // straight to the dispense screen for the script this pharmacy ALREADY holds
      // (ed…f3, simvastatin, accepted + active), so api_get_dispense_draft +
      // api_check_medication_safety both authorise (a jump to an UNCLAIMED script
      // would 403). The seeded safety check yields a rich tier MIX directly (M-007):
      //   • CONTRAINDICATED hard-stop — simvastatin × clarithromycin (ed…f4), the
      //     one contraindicated row in the curated set → the CTA is disabled + the
      //     hoist pins under the app bar;
      //   • MODERATE duplicate — simvastatin × atorvastatin (ed…f7, both C10AA) →
      //     renders, never gates, no ack affordance (D6-43);
      //   • reduced COVERAGE — the vaulted rosuvastatin (ed…f8) is excluded → the
      //     D6-37 passive warning shows, dispensing still proceeds.
      // To exercise the MAJOR-gated (coded-reason) + ALL-CLEAR + PARTIAL-FILL +
      // OPEN-ENDED sub-states, ACCEPT the relevant unclaimed script from the inbox
      // first, then Dispense (e.g. ciprofloxacin ed…f5 → a Major vs the active
      // warfarin). Those are driven on-device (06-13) where data-gated branches are
      // properly verified (M-007/M-010) — a jump entry to an unclaimed script cannot
      // open the dispense screen (the holding-org gate 403s).
      (
        l10n.debugScreenPharmacyDispense,
        RouteNames.pharmacistDispensePath('ed000000-0000-0000-0000-0000000000f3'),
      ),
      // Prescriptions tab (Plan 06-12, RX-04, composition ④) — the my-work list over
      // api_get_pharmacy_prescriptions (…0106). Sign in as the dev PHARMACIST
      // (pharmacist@wumihealth.dev, Dev Pharmacy …fb). A row appears here once this
      // pharmacy has CLAIMED a script (Accept it from the inbox first): the dev seed
      // gives it an accepted simvastatin (ed…f3) → the Pending lane. Dispense a
      // partial fill on a claimed script to see the Partially-filled lane + Resume ›;
      // the four lanes (Pending / Partially filled / Dispensed / Declined) are driven
      // on-device (06-13) where the data-gated sub-states are properly verified
      // (M-007/M-010). Default filter surfaces Pending.
      (l10n.debugScreenPharmacyPrescriptions, RouteNames.pharmacistPrescriptions),
    ];

    // Appointments (Phase 7) screens: (label, route path). Plan 07-11 registers the
    // patient Appointments TAB (D7-29, UI-SPEC surface 1) + the role-resolved
    // appointment DETAIL with its patient rail (D7-16/18, surface 8).
    //
    // Sign in as the dev PATIENT (patient@wumihealth.dev) first — every read here
    // rides the patient-self branch of p_appointments_select / the audited
    // api_get_appointment_detail, both of which need a real auth.uid().
    //
    // The 07-11 dev seed (supabase/seed.sql, the f7…-prefixed rows) puts one row in
    // EVERY state the tab renders, so each entry below opens with its data-gated
    // sub-state already TRUE rather than on an empty screen (M-007): a booked
    // appointment on the next weekday, an `arrived` one snapped to the CURRENT half
    // hour (which is what makes the pinned "Happening now" strip reachable the moment
    // the app opens), a fulfilled one last weekday, a cancelled/replacement PAIR that
    // renders the "Moved to" and "Moved from" link rows, a no-show, and a timeless
    // waitlist row. Every timed row is ON-GRID against 07-07's Mon-Fri
    // 09:00-13:00 / 17:00-20:00 30-minute template.
    //
    // THE THREE EMPTY RAILS are the one set of states a fixture cannot hold open —
    // seeding a row and seeding its absence are contradictory. Reach them with the
    // MCP execute_sql one-liner below (the same idiom the pharmacy spike entries use
    // for their non-seedable states), then re-open the tab:
    //   UPDATE public.appointments SET patient_id = 'c9000000-0000-0000-0000-000000000003'
    //     WHERE id::text LIKE 'f7000000-%';
    // and to put them back (cheaper than a full `supabase db reset`, which also works):
    //   UPDATE public.appointments SET patient_id = 'e0000000-0000-0000-0000-0000000000d1'
    //     WHERE id::text LIKE 'f7000000-%';
    //
    // WHY REASSIGNMENT AND NOT A STATUS FLIP. This block used to prescribe
    // `SET status = 'entered-in-error'`, which does NOT reach an empty rail — it
    // reaches the ERROR state. `listMine` is a plain RLS-scoped SELECT with no
    // status filter, so the row still comes back, and
    // `AppointmentStatus.fromWire` THROWS on it by design (it refuses the three
    // FHIR values the CHECK permits but the product does not use, rather than
    // rendering a plausible wrong status). The throw escapes past the offline
    // branch in `listMine`, so the tab renders "something went wrong". Anyone
    // following that recipe would have verified the error state while believing
    // they had verified the empty one.
    //
    // `c9…03` is the seeded patient with NO `patient_relationships` row, so
    // neither the self branch nor the proxy branch of `p_appointments_select`
    // admits these rows to the dev patient. `c9…01` (ACTIVE dependent) would
    // still be visible through the proxy branch and `c9…02` is merely inactive,
    // so neither is a safe target. Measured, not reasoned: under
    // `SET LOCAL ROLE authenticated` with the dev patient's `sub`, the visible
    // count goes 8 → 0 across this UPDATE.
    final appointmentScreens = <(String, String)>[
      (l10n.debugScreenAppointmentsTab, RouteNames.patientAppointments),
      // The same route, reached with its data-gated sub-state already TRUE
      // (FND-06) — every entry must be openable in the state it names, and the
      // populated tab above cannot show an empty rail.
      (
        l10n.debugScreenAppointmentsTabEmpty,
        RouteNames.patientAppointments,
      ),
      (
        l10n.debugScreenAppointmentDetailUpcoming,
        RouteNames.patientAppointmentDetailPath(
            'f7000000-0000-0000-0000-000000000001'),
      ),
      // The cancelled row of the reschedule PAIR: renders the slate pill, the
      // "Moved to" link row, and the rail reduced to "Book again".
      (
        l10n.debugScreenAppointmentDetailCancelled,
        RouteNames.patientAppointmentDetailPath(
            'f7000000-0000-0000-0000-000000000004'),
      ),
      // Its replacement: the other half of the link, carrying "Moved from" and the
      // full live rail (Reschedule + Cancel).
      (
        l10n.debugScreenAppointmentDetailMoved,
        RouteNames.patientAppointmentDetailPath(
            'f7000000-0000-0000-0000-000000000005'),
      ),
      // Timeless: no start_time at all, so it exercises the waitlist row, the
      // "No time yet" day group and the desired-date sub-line.
      (
        l10n.debugScreenAppointmentDetailWaitlist,
        RouteNames.patientAppointmentDetailPath(
            'f7000000-0000-0000-0000-000000000007'),
      ),
      // ── The booking flow (Plan 07-12, UI-SPEC surfaces 3-7) ──────────────
      // Every entry below opens with its data-gated sub-state already TRUE
      // (M-007) — not merely on the screen's first state. What makes each one
      // reachable is named, because an entry whose state you cannot actually get
      // to is an unverified screen wearing a menu row's clothes.
      //
      //  3 · SPECIALTY-FIRST. The `…0118` catalogue seeds 40 bookable
      //      specialties and the 07-09 seed gives the Dev Doctor exactly TWO of
      //      them (Family Medicine + Pediatrics). So the list opens with two
      //      specialties carrying a bookable doctor and 38 carrying none — tap
      //      any of the 38 (e.g. Cardiology) to land on the honest
      //      "No doctors are taking appointments in {…} yet" empty. Typing
      //      "child specialist" proves the D7-40 alias path: it shares no
      //      substring with "Pediatrics", so a match cannot be a coincidence.
      (l10n.debugScreenAppointmentBook, RouteNames.patientAppointmentBook),
      //  4 · FREE TIMES. Switch to "By doctor", type "Dev", tap the Dev Doctor.
      //      07-07 publishes Mon-Fri 09:00-13:00 and 17:00-20:00 in 30-minute
      //      slots, so the chip grid opens populated across Morning / Afternoon /
      //      Evening. The strip's DIMMED squares are the weekends and the
      //      `closed` override — tap one and nothing happens BY DESIGN; its
      //      screen-reader label says "no times".
      (l10n.debugScreenAppointmentBookTimes, RouteNames.patientAppointmentBook),
      //  6 · SELF-OVERLAP (UI-SPEC surface 6). Reach the Dev Doctor's next
      //      weekday and tap 12:00. The 07-12 seed row f7…08 is a booked
      //      OVERBOOK at that exact window: an overbook sits outside the `…0114`
      //      EXCLUDE and outside `…0115`'s `taken` anti-join, so 12:00 still
      //      renders FREE while the dev patient genuinely has a live appointment
      //      then. The warning appears, "Book anyway" is `primary` (never red),
      //      and it really does book.
      (l10n.debugScreenAppointmentBookOverlap, RouteNames.patientAppointmentBook),
      //  5 · SLOT-TAKEN RECOVERY (UI-SPEC surface 7). A race cannot be seeded —
      //      the losing state exists only between a read and a write. Open the
      //      free times, then have a SECOND session take the slot you are about
      //      to tap, exactly as the labs/pharmacy spike entries do. With the
      //      Supabase MCP (or any psql on the local stack):
      //
      //        SELECT public.api_book_appointment(
      //          (SELECT id FROM public.patients WHERE user_id =
      //             (SELECT id FROM auth.users WHERE email='patient@wumihealth.dev')),
      //          (SELECT p.id FROM public.practitioners p JOIN auth.users u
      //             ON u.id=p.user_id WHERE u.email='doctor@wumihealth.dev'),
      //          '00000000-0000-0000-0000-0000000000c1',
      //          <the start you are about to tap>::timestamptz,
      //          <that start + 30 minutes>::timestamptz);
      //
      //      …run as that patient's jwt, THEN tap the chip. The confirm sheet
      //      turns into the recovery card in place — it does not dismiss. Enter
      //      the same flow from an appointment's Reschedule to see the mandatory
      //      "Your original appointment is still booked." line.
      (l10n.debugScreenAppointmentBookRecovery, RouteNames.patientAppointmentBook),
      //  7 · BOOKING FOR a dependent (UI-SPEC surface 5). The 07-11 seed gives
      //      the dev patient ONE active relationship (the unclaimed child
      //      c9…01) and ONE inactive one (c9…02), so the selector is a LIVE
      //      control with two options and the inactive relation is provably
      //      ABSENT rather than listed-and-disabled. To see the STATIC,
      //      chevron-less form instead, sign in as any other role's account —
      //      or deactivate the row:
      //        UPDATE public.patient_relationships SET status='inactive'
      //          WHERE patient_id = 'c9000000-0000-0000-0000-000000000001';
      (l10n.debugScreenAppointmentBookDependent, RouteNames.patientAppointmentBook),
      //  8 · DAY CLOSED BY AN OVERRIDE. The 07-07 seed puts a `closed` override
      //      on the next weekday on/after (facility-today + 7) — it is the dimmed
      //      square roughly a week out. Because a dimmed square is deliberately
      //      NOT selectable, the closed-day BODY is reached by selecting the
      //      override day while it still has hours; to see the body itself, flip
      //      the override to a weekend-free day or read the same state on any
      //      weekend square's semantics. The `custom` override the next weekday
      //      after that (10:00-12:00, 20-minute slots) is directly visible: its
      //      chip grid shows 20-minute ranges instead of 30.
      (l10n.debugScreenAppointmentBookClosed, RouteNames.patientAppointmentBook),
      // ── The PROVIDER side (Plan 07-13, UI-SPEC surfaces 10 / 11 / 14) ────
      // Every entry below opens with its data-gated sub-state already TRUE
      // (M-007), and what makes it reachable is named — an entry whose state
      // you cannot actually get to is an unverified screen wearing a menu row's
      // clothes.
      //
      // ⚠ ROLE. These are DOCTOR / NURSE surfaces: `_redirect` bounces a patient
      //   session off `/doctor/*` and `/nurse/*`, so sign in with
      //   doctor@wumihealth.dev (entries 11 · 13 · 14 · 15) or
      //   nurse@wumihealth.dev (entry 16) first. The seed accounts are in
      //   section 2 of this menu.
      //
      // 13 · BUSY TODAY. The 07-11 seed puts f7…02 `arrived` at the CURRENT
      //      half-hour on the Dev Doctor at the Dev Clinic, so the pinned
      //      "Arrived, waiting" strip and its inline Start-encounter are on
      //      screen the moment the tab opens, with the 07-07 template's
      //      remaining windows collapsed into dim free rows around it. The
      //      three stat tiles read from the SAME rules the week rows use.
      //      Honest scope: `booked`, `fulfilled`, `noshow` and the OVERBOOK row
      //      the UI-SPEC's entry 13 also asks for are seeded on OTHER days
      //      (f7…01/05/08 next weekday, f7…03/06 past weekdays), so page one
      //      day forward with › to see a `booked` + overbooked day and back to
      //      see `fulfilled` / `noshow`. No seed row was added for this menu —
      //      07-11's fixtures are shared with the patient surfaces and moving
      //      them would turn sibling assertions RED for a fixture's sake.
      (l10n.debugScreenScheduleToday, RouteNames.doctorSchedule),
      // 14 · OVERRIDE DAY. Tap › until the `custom` override day the 07-07 seed
      //      places (10:00-12:00 in 20-minute slots, the weekday after the
      //      `closed` one — roughly 8 days out): its windows carry
      //      source='override', so the day header shows the "Hours changed"
      //      chip. Keep paging BACK one weekday to the `closed` override
      //      (seed.sql, `ac000000-…-0001`): it now renders the CLOSED empty —
      //      "{day} — closed" with the recorded reason — not the no-hours one.
      //      That distinction is new: the schedule reads
      //      `api_get_availability_editor` (…0124) for the override itself,
      //      because api_get_available_slots returns an empty grid for a closed
      //      day and a weekend alike. The two are now different states.
      (l10n.debugScreenScheduleOverrideDay, RouteNames.doctorSchedule),
      // 15 · WEEK TOGGLE. Tap Week: seven day-summary rows (never a grid —
      //      D7-31 chose the list for low-end Android). Sat/Sun read "No hours
      //      published" because the 07-07 template is Mon-Fri, which is the
      //      honest distinction from a published-but-fully-booked day. Tapping
      //      a row returns to Day view for it.
      (l10n.debugScreenScheduleWeek, RouteNames.doctorSchedule),
      // 16 · NURSE — "Whose schedule?". The dev nurse has NO `practitioners`
      //      row (only the Dev Doctor is seeded one), so the tab opens on the
      //      picker listing the facility's doctors — the D7-07 receptionist
      //      seam, where the subject is a genuine choice rather than a missing
      //      value. Sign in as nurse@wumihealth.dev for this one.
      (l10n.debugScreenScheduleNurse, RouteNames.nurseSchedule),
      // 11 · APPOINTMENT DETAIL, CLINICIAN RAIL. f7…02 is `arrived`, so the
      //      staff rail renders "Start encounter" (primary) + "Mark no-show".
      //      Both are the SAME shared widget the schedule and worklist rows
      //      use. Start encounter routes through api_arrive_appointment, which
      //      RESUMES an already-open visit rather than duplicating it — tap it
      //      twice to see "Resuming …" the second time.
      (
        l10n.debugScreenClinicianAppointmentArrived,
        RouteNames.clinicianAppointmentDetailPath(
            'f7000000-0000-0000-0000-000000000002'),
      ),
      // ── Reminder preferences (Plan 07-15, UI-SPEC surface 9) ─────────────
      // 12 · DEFAULTS. No seed row is needed and none was added: `…0121` gives
      //      `reminder_preferences.lead_minutes` the column default
      //      ARRAY[1440, 180], and the repository returns those same two for an
      //      account with NO row — so "24 hours" and "3 hours" open selected on
      //      any fresh dev patient, which is exactly the state the UI-SPEC's
      //      entry 12 asks for. Tap a chip and the write is real
      //      (api_set_reminder_preferences); tap them all off to reach the
      //      honest all-off state, which the server accepts as "reminders off".
      (l10n.debugScreenReminderPreferences,
          RouteNames.patientReminderPreferences),
      // 12b · THE PERMISSION LADDER. Same screen — but the card's rung is gated
      //       on real OS permission state, which no fixture can hold open
      //       (M-007). Drive it from the host with adb, then re-open:
      //
      //         granted            adb shell pm grant   com.wumihealth.app.dev android.permission.POST_NOTIFICATIONS
      //                            adb shell cmd appops set com.wumihealth.app.dev SCHEDULE_EXACT_ALARM allow
      //         exact refused      adb shell cmd appops set com.wumihealth.app.dev SCHEDULE_EXACT_ALARM ignore
      //         blocked            adb shell pm revoke  com.wumihealth.app.dev android.permission.POST_NOTIFICATIONS
      //                            (…after the in-app prompt has been shown once — the
      //                             "we asked" flag is what separates BLOCKED from
      //                             NOT-ASKED, and it lives in SharedPreferences)
      //         not asked          adb shell pm clear   com.wumihealth.app.dev   (clears that flag too)
      //
      //       Verify the DEGRADE rather than trusting the card: with exact
      //       alarms ignored the reminders must still be scheduled —
      //         adb shell dumpsys alarm | grep -i wumihealth
      //       should list them, and the card must say they may arrive a few
      //       minutes late. A refused permission that produced NO alarm would
      //       be the failure this rung exists to rule out.
      (l10n.debugScreenReminderPermissionLadder,
          RouteNames.patientReminderPreferences),
      // ── The AVAILABILITY EDITOR + STAFF BOOKING (Plan 07-14, surfaces 12/13)
      // Each of the four opens with its data-gated sub-state already TRUE
      // (M-007), and what makes it reachable is named — an entry whose state you
      // cannot actually get to is an unverified screen wearing a menu row's
      // clothes.
      //
      // ⚠ The route's `:practitionerId` is the `me` SENTINEL, which resolves
      //   through the SAME scheduleTargetProvider the Schedule tab uses. For a
      //   DOCTOR that is their own calendar; for a NURSE it is whichever doctor
      //   they picked on the Schedule tab. The practitioner row's id is
      //   generated by `gen_random_uuid()` in seed.sql and is therefore NOT
      //   stable across a `db reset`, so a hard-coded id here would be a dead
      //   entry after the next reset — the sentinel is what makes these rows
      //   survive one.
      //
      // 17 · SELF. Sign in as doctor@wumihealth.dev. The 07-07 seed publishes
      //      Mon-Fri 09:00-13:00 AND 17:00-20:00 (so the Monday row shows the
      //      "this day has 1 more session" disclosure), a `closed` override
      //      about a week out, a `custom` 10:00-12:00 / 20-minute override the
      //      weekday after it, and the dev NURSE as an active delegate — all
      //      three sections open populated, and both empties are reachable by
      //      clearing the override / removing the delegate.
      (
        l10n.debugScreenManageAvailabilitySelf,
        RouteNames.clinicianManageAvailabilityPath(),
      ),
      // 18 · AS A DELEGATE. Sign in as nurse@wumihealth.dev, open the Schedule
      //      tab, pick the Dev Doctor in "Whose schedule?", THEN use this entry:
      //      the sentinel now resolves to the doctor, the title reads
      //      "Manage availability · Dev Doctor", the hours are editable
      //      (the seeded delegate row), and the delegates section is READ-ONLY
      //      because a delegate may never appoint delegates.
      (
        l10n.debugScreenManageAvailabilityDelegate,
        RouteNames.clinicianManageAvailabilityPath(),
      ),
      // 19 · PERMISSION DENIED. The read-only P2 state cannot be seeded while
      //      the nurse IS a delegate — seeding a row and seeding its absence are
      //      contradictory (the same reason the three empty rails carry an
      //      execute_sql note above). Revoke the delegation, then repeat entry
      //      18's steps; `supabase db reset` restores it:
      //        UPDATE public.availability_delegates SET active = false
      //          WHERE delegate_user_id =
      //            (SELECT id FROM auth.users WHERE email='nurse@wumihealth.dev');
      //      The screen then renders the doctor's published hours READ-ONLY with
      //      "You can't edit Dev Doctor's times. Ask them to add you." — never a
      //      blank error, and the delegates section is ABSENT rather than shown
      //      empty (`…0124` returns delegates: null below the edit gate).
      (
        l10n.debugScreenManageAvailabilityDenied,
        RouteNames.clinicianManageAvailabilityPath(),
      ),
      // 20 · STAFF BOOKING → FORCE-OVERBOOK. Sign in as nurse@wumihealth.dev (or
      //      the doctor). Step 0 takes the dev patient's CNIC — read it from the
      //      seed with the Supabase MCP or any psql on the local stack:
      //        SELECT cnic FROM public.patients p JOIN auth.users u
      //          ON u.id = p.user_id WHERE u.email = 'patient@wumihealth.dev';
      //      …then pick the Dev Doctor and open the next weekday. The 07-11/12
      //      seed leaves f7…01/05/08 booked on that day, so the STAFF-only
      //      "Already booked" list is non-empty the moment the day renders —
      //      tap a row for the "This time is already booked" variant, or tap
      //      "Book outside open times" and pick 21:00 for the "outside open
      //      hours" variant. In BOTH, Confirm is disabled until a coded reason
      //      is chosen, and tapping it while disabled shows the inline reason
      //      rather than doing nothing.
      (
        l10n.debugScreenStaffBookingOverbook,
        RouteNames.clinicianAppointmentBook,
      ),
    ];

    // Theme-variant entries: (label, variant) — DF-15. Active variant is the
    // resolved value of themeVariantProvider (async; default while loading).
    final themeVariants = <(String, ThemeVariant)>[
      (l10n.themeSkyClinical, ThemeVariant.skyClinical),
      (l10n.themeTealNavyGold, ThemeVariant.tealNavyGold),
      (l10n.themeCyanPeach, ThemeVariant.cyanPeach),
    ];
    final activeVariant = ref.watch(themeVariantProvider).maybeWhen(
          data: (v) => v,
          orElse: () => ThemeVariant.skyClinical,
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.debugMenuTitle),
      ),
      body: ListView(
        padding: EdgeInsetsDirectional.all(dimens.md),
        children: [
          // ── Section 1: Role jump buttons ──────────────────────────────
          Text(
            l10n.debugMenuSubtitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...roles.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: colors.consentGranted,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1a: Role-shell sub-screens (Plan 01-07) ───────────
          Text(
            l10n.debugRoleShellsSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...roleShellExtras.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: colors.consentGranted,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1b: Auth & admin screens (Plan 01-06) ─────────────
          Text(
            l10n.debugScreensSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...authScreens.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.primary,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                // go (NOT push): pushing an _authPaths route (login/register/
                // verify-email/forgot/reset/splash) while a user is authenticated
                // makes GoRouter's redirect bounce to the role shell, so a SECOND
                // StatefulShellRoute is built and its LabeledGlobalKey navigator
                // keys collide → navigator.dart `keyReservation.contains(key)`
                // assertion (red screen). `go` replaces the stack, so no duplicate
                // shell is ever built. Matches the role-jump rows above. To VIEW
                // an auth-only screen, open this menu while signed out (login-logo
                // long-press) — when authed the redirect intentionally guards them.
                // (Found + fixed during 01-10 stage-1 UAT, 2026-06-22.)
                //
                // The A5 dead-letter entry (Plan 02-07, DF-02/D2-25) is
                // special-cased: it seeds a `failed` outbox row first (only if
                // none exists yet) so the surface opens populated, per
                // UI-SPEC §305 ("seeding a dead-letter outbox row for A5").
                onTap: () async {
                  if (entry.$2 == RouteNames.outboxDeadLetter) {
                    await _seedOutboxDeadLetterRow(ref);
                  }
                  if (context.mounted) context.go(entry.$2);
                },
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1c: Clinician lookup / scan / register (Plan 04-02) ─
          Text(
            l10n.debugClinicianSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...clinicianScreens.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.primary,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1d: Lab (Phase 5) screens ─────────────────────────
          Text(
            l10n.debugLabSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...labScreens.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.primary,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1e: Pharmacy (Phase 6) screens ────────────────────
          Text(
            l10n.debugPharmacySection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...pharmacyScreens.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.primary,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 1f: Appointments (Phase 7) screens ────────────────
          Text(
            l10n.debugAppointmentsSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...appointmentScreens.map(
            (entry) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: ListTile(
                leading: Icon(
                  Icons.open_in_new,
                  size: 16,
                  color: colors.primary,
                ),
                title: Text(entry.$1),
                trailing: Text(
                  l10n.jumpToScreen,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => context.go(entry.$2),
              ),
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Section 2: Seed accounts ─────────────────────────────────
          Text(
            l10n.seedAccountsTitle, // DF-03: was hardcoded 'Seed Accounts'
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...SeedAccounts.all.map(
            (account) => Card(
              margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: Padding(
                padding: EdgeInsetsDirectional.all(dimens.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.role,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    Text(
                      account.email,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                          ),
                    ),
                    Text(
                      account.password,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            color: colors.textSecondary,
                          ),
                    ),
                    Text(
                      account.note,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Section 3: Theme variant switcher (DF-15) ─────────────────
          // Defense-in-depth: also gated on kDebugMode (the router is the real
          // chokepoint, D-10/D-11). This whole screen is tree-shaken from
          // release APKs; the inner guard documents intent and keeps the
          // switcher out of any accidental non-debug import path.
          if (kDebugMode) ...[
            SizedBox(height: dimens.lg),
            Text(
              l10n.debugMenuThemeTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            ...themeVariants.map(
              (entry) => Card(
                margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
                child: ListTile(
                  leading: Icon(
                    entry.$2 == activeVariant
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: entry.$2 == activeVariant
                        ? colors.primary
                        : colors.textSecondary,
                  ),
                  title: Text(entry.$1),
                  onTap: () => ref
                      .read(themeVariantProvider.notifier)
                      .setVariant(entry.$2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Seeds one `failed` (dead-letter) outbox row for the A5 debug entry above,
/// but ONLY if the dead-letter set is currently empty — so repeat taps don't
/// pile up duplicate seed rows on an already-populated (e.g. real-failure)
/// queue (Plan 02-07, DF-02/D2-25).
///
/// Enqueues via [OutboxEligibleOp.consentRevoke] (an eligible op, matching
/// the real-world shape of an item that could dead-letter) then drives
/// [OutboxDatabase.markFailed] [kOutboxMaxAttempts] times so it lands in the
/// terminal `failed` state exactly as a real exhausted retry would.
Future<void> _seedOutboxDeadLetterRow(WidgetRef ref) async {
  final db = ref.read(outboxDatabaseProvider);
  final existing = await db.deadLetterEntries();
  if (existing.isNotEmpty) return;

  final now = DateTime.now();
  final id = await db.enqueue(
    op: OutboxEligibleOp.consentRevoke,
    idempotencyKey: 'debug-seed-dead-letter-${now.millisecondsSinceEpoch}',
    operation: 'api_revoke_consent',
    payload: '{"source":"debug_menu_seed"}',
  );
  for (var i = 0; i < kOutboxMaxAttempts; i++) {
    await db.markFailed(id);
  }
}
