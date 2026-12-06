/// Route path constants for the Wumi Health app.
///
/// Using `abstract final class` (Dart 3) prevents instantiation while
/// providing a namespace for the static constants.
///
/// Production routes (present in all builds):
///   [home], [patient], [doctor], [nurse], [lab], [pharmacist], [admin],
///   [superAdmin]
///
/// Debug-only route (kDebugMode gate in app_router.dart):
///   [debugMenu]
abstract final class RouteNames {
  /// Landing / home screen (Phase 0 skeleton).
  static const String home = '/home';

  /// Debug menu screen — ONLY added to GoRouter routes when kDebugMode is
  /// true. The kDebugMode check lives in app_router.dart, not here, so this
  /// path constant itself is inert in release builds.
  static const String debugMenu = '/debug';

  /// Debug-only preview of the biometric lock screen (AUTH-11). The REAL lock is
  /// an overlay above the router (app.dart); this route lets the debug menu show
  /// the lock UI for visual review even on an emulator with no enrolled
  /// biometrics. kDebugMode-gated in app_router.dart (absent from release).
  static const String debugBiometricLock = '/debug/biometric-lock';

  /// Debug-only realtime subscribe spike (Plan 05-04 Task 1). Reaches the
  /// throwaway `service_requests` `postgres_changes` diagnostic used to
  /// empirically confirm the four A2 realtime behaviours on the emulator BEFORE
  /// trusting the lab-inbox notifier. kDebugMode-gated in app_router.dart (absent
  /// from release); uses its own `lab-inbox-spike` channel topic (never the
  /// inbox path).
  static const String debugLabRealtimeSpike = '/debug/lab-realtime-spike';

  /// Debug-only realtime subscribe spike (Plan 06-09 Task 1). Reaches the
  /// throwaway `pharmacy_inbox_feed` `postgres_changes` diagnostic used to confirm
  /// the masked pharmacy feed's realtime wiring + payload shape on the emulator
  /// BEFORE trusting the pharmacy-inbox notifier. kDebugMode-gated in
  /// app_router.dart (absent from release); uses its own `pharmacy-inbox-spike`
  /// channel topic (never the inbox path).
  static const String debugPharmacyRealtimeSpike =
      '/debug/pharmacy-realtime-spike';

  // ── Auth routes (Phase 1) ───────────────────────────────────────────────

  /// Login screen — initial location; unauthenticated users land here.
  static const String login = '/login';

  /// Registration screen (3-path: patient / staff-code / no-code).
  static const String register = '/register';

  /// Email verification — 6-digit in-app code (D-49).
  static const String verifyEmail = '/verify-email';

  /// Forgot-password entry (enumeration-safe; D-45).
  static const String forgotPassword = '/forgot-password';

  /// Reset-password screen (reached from the reset email).
  static const String resetPassword = '/reset-password';

  /// Read-only holding screen for `status='pending'` staff (D-34).
  static const String pendingApproval = '/awaiting-approval';

  /// MFA challenge at login for AAL2-required roles (D-50).
  static const String mfaChallenge = '/mfa-challenge';

  /// Mandatory/optional TOTP enrollment (AUTH-10, D-50). Staff with no verified
  /// factor are locked here by the router redirect; patients reach it from
  /// Security Settings.
  static const String mfaSetup = '/mfa-setup';

  /// Per-user Security Settings (2FA, phone, biometric, session mode; D-55).
  static const String securitySettings = '/security-settings';

  /// Phone add + verify (AUTH-08 integration point; verified field, D-51).
  static const String phoneAdd = '/phone-add';

  /// The step-up-gated Vault area (D-53). In Phase 3 this route hosts the
  /// unlock gate (biometric→PIN→reset ladder); once a live grant is held it
  /// shows the real curated sensitive-records list (UI-SPEC §9, DF-09/DF-33).
  static const String vaultGate = '/vault';

  /// Mandatory 6-digit Vault PIN set/capture (DF-33, UI-SPEC §9). Reached from
  /// the unlock gate when no PIN is set yet, and from the debug jump-menu.
  static const String vaultPinSet = '/vault/pin-set';

  /// Vault PIN reset via email code (DF-33/DF-35, UI-SPEC §9). Reached from the
  /// gate's "Forgot PIN?" link and the debug jump-menu.
  static const String vaultPinReset = '/vault/pin-reset';

  /// Splash / onboarding entry (UI-SPEC 1.1). Reached from the debug jump-menu
  /// and as the first-run / "start over" onboarding surface.
  static const String splash = '/splash';

  /// Email-delivery integration-point screen (DF-08). Read-only provider status;
  /// reached from the debug jump-menu (not a tappable Security-Settings row).
  static const String accountEmailDelivery = '/account/email-delivery';

  /// SMS-gateway integration-point screen (DF-13). Read-only gateway status;
  /// reached from the debug jump-menu (not a tappable Security-Settings row).
  static const String accountSmsGateway = '/account/sms-gateway';

  // ── Admin routes (Phase 1, D-48) ────────────────────────────────────────

  /// Admin users list.
  static const String adminUsers = '/admin/users';

  /// Admin user detail + permission-override toggles (`:userId` param).
  static const String adminUserDetail = '/admin/users/:userId';

  /// Read-only role/permission catalog.
  static const String adminPermCatalog = '/admin/permissions';

  // ── Role skeleton screens (Phase-0 production routes — retained) ─────────
  //
  // These bare `/patient` … `/super-admin` paths backed the Phase-0
  // *_skeleton_screen.dart shells. Plan 01-07's role shells live under the
  // `/<role>/home` … sub-paths below and are the real navigation backbone now;
  // these constants are kept so the Phase-0 skeleton routes (and any test that
  // references them) keep resolving until the skeletons are retired.

  /// Patient role skeleton (Phase 0).
  static const String patient = '/patient';

  /// Doctor role skeleton (Phase 0).
  static const String doctor = '/doctor';

  /// Nurse / Head Nurse role skeleton (Phase 0).
  static const String nurse = '/nurse';

  /// Lab Technician role skeleton (Phase 0).
  static const String lab = '/lab';

  /// Pharmacist role skeleton (Phase 0).
  static const String pharmacist = '/pharmacist';

  /// Clinic / Hospital Admin role skeleton (Phase 0).
  static const String admin = '/admin';

  /// Super Admin (platform-wide) role skeleton (Phase 0).
  static const String superAdmin = '/super-admin';

  // ── Role navigation shells (Phase 1, Plan 01-07) ────────────────────────
  //
  // One StatefulShellRoute per role group. Each declares a Home + role-specific
  // tabs + (where applicable) a Profile tab. The GoRouter redirect routes each
  // authenticated user to `<role>Home` and blocks cross-role navigation.

  // Patient shell — 4 tabs: Home · Health · Records · Profile (founder-approved
  // 2026-06-22; supersedes the plan's 3-tab Home/HealthCard/Profile draft).
  /// Patient home dashboard (the merged identity-header + body shell).
  static const String patientHome = '/patient/home';

  /// Patient health-card placeholder (Phase-1 placeholder; QR/CNIC = Phase 2).
  static const String healthCard = '/patient/health-card';

  /// Patient records placeholder (added with the approved 4-tab patient nav).
  static const String patientRecords = '/patient/records';

  /// Patient profile placeholder (identity summary + links + log out).
  static const String patientProfile = '/patient/profile';

  /// Patient profile EDIT (Plan 03-08, PAT-02, UI-SPEC §7): the Calm-Clinical
  /// tiered edit form (emergency-contact free · email/phone via OTP ·
  /// name/DoB/gender/address/blood-group read-only-deferred DF-47 · CNIC never
  /// editable). Reached from the Profile hub's "Edit profile" row + the debug
  /// jump-menu (FND-06); a top-level route (no bottom nav) like the other
  /// account-shared screens.
  static const String patientProfileEdit = '/patient/profile/edit';

  /// Settings hub (Plan 03-09, QUAL-04/DF-15, UI-SPEC §10): the Warm-Depth hub
  /// in Profile hosting Appearance + the existing Security Settings. Reached
  /// from the Profile hub's "Settings" row + the debug jump-menu (FND-06).
  static const String patientSettings = '/patient/settings';

  /// Appearance picker (Plan 03-09, D3-32, UI-SPEC §10): the user-facing 3-theme
  /// (Sky Clinical / Teal·Navy·Gold / Cyan·Peach) × Light/Dark/System switcher
  /// over the wired `themeVariantProvider`/`themeModeProvider` (live-apply,
  /// persisted). Reached from the Settings hub + the debug jump-menu.
  static const String patientAppearance = '/patient/settings/appearance';

  /// Record-sharing section (Plan 04-09, D4-13, UI-SPEC §10 comp ⑩): the patient
  /// Private/Open posture control (step-up-gated) + the Vault-hidden-in-both row.
  /// Reached from the Settings hub's "Record sharing" row + the debug jump-menu.
  static const String patientRecordSharing = '/patient/settings/record-sharing';

  /// Reminder preferences (Plan 07-15, D7-23 + D7-39, UI-SPEC surface 9): the
  /// patient's appointment-reminder lead times (24 h + 3 h by default) and the
  /// notification permission ladder. Sits in the `/patient/settings/*` family
  /// beside [patientAppearance] and [patientRecordSharing] — the UI-SPEC names
  /// those screens as the composition this one mirrors. Reached from the
  /// Settings hub and the debug jump-menu.
  static const String patientReminderPreferences = '/patient/settings/reminders';

  // Wave 11 mobile parity routes — Patient Access & Clinical Hubs.
  static const String patientSymptomCheck = '/patient/symptom-check';
  static const String patientFeedback = '/patient/feedback';
  static const String clinicianRooming = '/clinician/rooming';
  static const String clinicianRehabilitation = '/clinician/rehabilitation';
  static const String clinicianDental = '/clinician/dental';
  static const String clinicianInpatient = '/clinician/inpatient';
  static const String clinicianEdMar = '/clinician/ed-mar';

  // Doctor shell — Home · Schedule · Patients · Profile.
  /// Doctor home dashboard.
  static const String doctorHome = '/doctor/home';

  /// Doctor Schedule tab (Plan 07-13, D7-30/D7-31, UI-SPEC surface 10) — the
  /// day list + week toggle over the realtime today-view. Shell branch **1**,
  /// so the bar reads Home · Schedule · Patients · Profile.
  static const String doctorSchedule = '/doctor/schedule';

  /// Doctor patients placeholder.
  static const String doctorPatients = '/doctor/patients';

  /// Doctor profile placeholder.
  static const String doctorProfile = '/doctor/profile';

  // Nurse shell — Home · Schedule · Tasks · Profile.
  /// Nurse home dashboard.
  static const String nurseHome = '/nurse/home';

  /// Nurse Schedule tab (Plan 07-13) — the SAME screen as [doctorSchedule];
  /// two routes, one widget. A nurse holds `appointment.write` at their
  /// facility (D7-07), so the capability is identical.
  static const String nurseSchedule = '/nurse/schedule';

  /// Nurse tasks placeholder.
  static const String nurseTasks = '/nurse/tasks';

  /// Nurse profile placeholder.
  static const String nurseProfile = '/nurse/profile';

  // Lab shell — Home · Results · Profile (labTechnician + labAdmin share it).
  /// Lab home dashboard.
  static const String labHome = '/lab/home';

  /// Lab results placeholder.
  static const String labResults = '/lab/results';

  /// Lab profile placeholder.
  static const String labProfile = '/lab/profile';

  // Pharmacist shell — Home · Prescriptions · Profile.
  /// Pharmacist home dashboard.
  static const String pharmacistHome = '/pharmacist/home';

  /// Pharmacist prescriptions placeholder.
  static const String pharmacistPrescriptions = '/pharmacist/prescriptions';

  /// Pharmacist profile placeholder.
  static const String pharmacistProfile = '/pharmacist/profile';

  // Admin shell (clinicAdmin + hospitalAdmin) — Home · [Authz, live-gated] ·
  // Settings. The Authz branch hosts the Plan 06 admin screens ([adminUsers],
  // [adminUserDetail], [adminPermCatalog]).
  /// Admin home dashboard.
  static const String adminHome = '/admin/home';

  /// Base path for the admin Authz branch (the users list lives at [adminUsers]).
  static const String adminAuthzBase = '/admin/authz';

  /// Admin settings placeholder.
  static const String adminSettings = '/admin/settings';

  // Super Admin shell — Home · Users · Audit · Settings.
  /// Super-admin home dashboard.
  static const String superAdminHome = '/super-admin/home';

  /// Super-admin users placeholder.
  static const String superAdminUsers = '/super-admin/users';

  /// Super-admin audit placeholder.
  static const String superAdminAudit = '/super-admin/audit';

  /// Super-admin settings placeholder.
  static const String superAdminSettings = '/super-admin/settings';

  /// Per-user Security Settings (account-scoped; alias used by profiles).
  ///
  /// Note: [securitySettings] above (`/security-settings`) is the canonical auth
  /// route from Plan 05; this `/account/security` constant is the link target the
  /// role profiles point at and resolves to the same placeholder for Phase 1.
  static const String accountSecurity = '/account/security';

  /// The Appearance picker, account-scoped (alias used by the STAFF profiles).
  ///
  /// DF-134 — the theme picker is a per-user preference, not patient data, but
  /// its only route lived at [patientAppearance], under the `/patient` prefix
  /// that `_redirect` case (f) reserves for the patient role. So the shared
  /// [RoleProfileScreen]'s "Appearance" row — offered to all EIGHT staff roles —
  /// pushed a path every one of them is bounced off, landing them back on their
  /// own home with no picker and no explanation.
  ///
  /// This is the same shape as [accountSecurity] directly above: an
  /// account-shared ALIAS onto the same screen, chosen deliberately over
  /// widening the redirect's owned-prefix map. `/account` is already outside
  /// every role prefix, so the fix adds NO surface to the cross-role security
  /// gate — and the patient keeps reaching the picker through its own settings
  /// hub, unchanged.
  static const String accountAppearance = '/account/appearance';

  // ── Offline / outbox (Phase 2, Plan 07, DF-02/D2-25) ────────────────────

  /// A5 dead-letter surface: lists outbox entries that exhausted their retry
  /// budget (`failed` status) with per-item Retry/Discard. Reached from the
  /// debug jump-menu (seeded with a dead-letter row) and — in a later plan —
  /// from the offline banner shown on identity/consent screens.
  static const String outboxDeadLetter = '/account/outbox-dead-letter';

  /// A1 identity-capture screen (Plan 05, D2-19/D2-21/D2-02/D2-06). Reached
  /// from the D2-21 dismissible "complete your health profile" soft-prompt on
  /// the patient home AND directly from the debug jump-menu (FND-06).
  static const String identityCapture = '/patient/identity-capture';

  /// A3 consent grant/revoke list (Plan 06, CONSENT-01/02, D2-12/D2-13).
  /// Reached directly from the debug jump-menu (FND-06); a future
  /// patient-profile "Manage access" link (Phase 3) will also route here.
  static const String consentList = '/patient/consent';

  /// Patient-reported medical info (Plan 03-04, PAT-02/PAT-05, UI-SPEC §6): the
  /// two-layer allergies/conditions/blood-group screen (provider-recorded
  /// read-only + added-by-you editable). Account-shared, like [consentList].
  /// Reached from the debug jump-menu (FND-06) and — later — the Profile hub.
  static const String patientMedicalInfo = '/patient/medical-info';

  /// Patient trends hub (Plan 03-05, PAT-03, UI-SPEC §4): the Sky-Glass vitals
  /// grid → featured fl_chart detail over the patient's numeric observations
  /// (≥2 same-unit readings). The Health-tab trends surface; reached from the
  /// Home "Your trends" sparklines, the debug jump-menu (FND-06), and — later —
  /// wired as the Health-tab body by the Home-dashboard plan (03-09). Kept a
  /// standalone route (not repurposing the QR health-card tab, whose nav icon +
  /// label live in patient_shell.dart, out of this plan's scope).
  static const String patientHealth = '/patient/health';

  /// A per-metric trends detail deep-link (`:metric` = the observation
  /// `code_code`, e.g. `8867-4`). Opens the trends hub featuring that metric.
  static const String patientTrendDetail = '/patient/health/trend/:metric';

  /// Patient Reports list (Plan 03-06, PAT-04, UI-SPEC §3): the READ-only
  /// report-file list within the Records tab — tap a file → signed URL → OS
  /// viewer (in-app fallback only when the OS lacks one), per-file download for
  /// offline, and the card / record-summary PDF exports (DF-42). A sub-route of
  /// the Records tab; reached from the Records-tab app-bar action + the debug
  /// jump-menu (the dev clinical seed supplies the sample attachment rows).
  static const String patientReports = '/patient/records/reports';

  /// Patient Access history (Plan 03-07, CONSENT-04, UI-SPEC §8): the enriched,
  /// reverse-chron receipt list of who accessed/changed the patient's record and
  /// when (owner-scoped audit projection), with a HIGH-visibility break-glass
  /// flag, category filters, and pagination. Account-shared, like [consentList];
  /// reached from the Profile hub ("Who's accessed my record") and the debug
  /// jump-menu (the dev clinical seed supplies a cross-actor read + a break-glass
  /// row so the list + banner open populated).
  static const String patientAccessHistory = '/patient/access-history';

  // ── Claim / reconciliation flow (Phase 2, Plan 09, D2-05/§A4) ───────────

  /// A4a forced Change-Password — route-guarded + system-back-intercepted
  /// (no skip). Reached from the debug jump-menu (seeds a `temp_password`
  /// claim-code row against the mock unclaimed patient, Task 1's local seed).
  static const String forcedChangePassword = '/patient/forced-change-password';

  /// A4b walk-in claim-code redemption + complete-missing-info. Reached from
  /// the debug jump-menu (seeds the mock unclaimed-record target).
  static const String claimRedeem = '/patient/claim-redeem';

  /// A4c masked "Is this your account?" probe + code + ADMIN-REVIEW terminal
  /// + the A4d already-claimed branch. Reached from the debug jump-menu.
  static const String claimProbe = '/patient/claim-probe';

  // ── Wave 13 Track 7: onboarding, intake, find care, labs, solo practice ──
  // Paths mirror the web routes in WAVE13-CONTRACTS.md §4 so a shared link
  // means the same thing on both. Names are the contract's frozen list.

  /// "Have you been to a Wumi clinic before?" (first-run redirect target).
  static const String welcome = '/patient/welcome';

  /// One branch step: question, find, confirm, code, lost, otp, desk, setup,
  /// identity, intake, waiting.
  static const String welcomeStep = '/patient/welcome/:step';

  /// Health-history intake overview (sections, progress, submit).
  static const String healthHistory = '/patient/health-history';

  /// One intake section (`:section` is a frozen section key).
  static const String healthHistorySection = '/patient/health-history/:section';

  /// Find care: warning signs, then area and questions, then specialty.
  static const String findCare = '/patient/find-care';

  /// Directory results for a specialty (`?specialty=&kind=`).
  static const String findCareResults = '/patient/find-care/results';

  /// A doctor's or dentist's public profile.
  static const String practitionerProfile = '/patient/find-care/doctors/:slug';

  /// A clinic's or hospital's public profile.
  static const String facilityProfile = '/patient/find-care/places/:slug';

  /// Lab tests: my orders, my bookings, lab search.
  static const String labSearch = '/patient/lab-tests';

  /// A lab's test menu.
  /// (Contract name `labProfile` is already the lab-staff profile tab, so this
  /// one carries the `patient` prefix.)
  static const String patientLabProfile = '/patient/lab-tests/labs/:slug';

  /// Book a lab visit or home collection (`?lab=&order=&offering=`).
  static const String labBooking = '/patient/lab-tests/book';

  /// Solo doctor/dentist credential submission (pending applicants).
  static const String practiceOnboarding = '/practice/setup';

  /// Credential review status, and the hand-off to web practice setup.
  static const String practiceOnboardingStatus = '/practice/setup/status';

  static String welcomeStepPath(String slug) => '$welcome/$slug';
  static String healthHistorySectionPath(String key) => '$healthHistory/$key';
  static String practitionerProfilePath(String slug) =>
      '$findCare/doctors/${Uri.encodeComponent(slug)}';
  static String facilityProfilePath(String slug) =>
      '$findCare/places/${Uri.encodeComponent(slug)}';
  static String patientLabProfilePath(String slug) => '$labSearch/labs/${Uri.encodeComponent(slug)}';

  // ── Clinician lookup / register / open (Phase 4, Plan 04-02, ENC-01) ─────
  // Account-shared by doctor + nurse (NOT owned by a single role prefix), like
  // the /account and /vault surfaces — both clinician shells reach them.

  /// Patient lookup (scan-primary + CNIC fallback + result card). ENC-01.
  static const String clinicianPatientLookup = '/clinician/lookup';

  /// QR scan sub-surface (mobile_scanner, C Glass Sky) — pops the card_token.
  static const String clinicianPatientLookupScan = '/clinician/lookup/scan';

  /// Register a new (unclaimed) patient via the explicit provider-registration
  /// RPC (Plan 04-02 Task 3). Reached from the lookup not-found affordance + the
  /// debug jump-menu.
  static const String clinicianRegisterPatient = '/clinician/register';

  /// Provider-badge QR (Plan 04-10, DF-45 / D4-06): the clinician shows their
  /// opaque badge token for a patient to scan. Reached from the clinician Profile
  /// tab + the debug jump-menu. Account-shared by the clinician shells.
  static const String clinicianBadge = '/clinician/badge';

  /// Patient-side scan-a-provider-badge (Plan 04-10, DF-45): the patient scans a
  /// provider's badge → confirm → the standard consent grant. Reached from the
  /// consent list's "Scan a provider's badge" action + the debug jump-menu.
  static const String patientScanProviderBadge = '/patient/scan-provider-badge';

  /// The opened patient record (`:id` = patient id) — reached AFTER the treatment
  /// bootstrap. The full clinician summary + timeline land in a later plan.
  static const String clinicianPatientRecord = '/clinician/patient/:id';

  /// Builds the concrete opened-record path for a given patient id.
  static String clinicianPatientRecordPath(String patientId) =>
      '/clinician/patient/$patientId';

  /// Encounter documentation (Plan 04-04, ENC-02, composition ⑥). `:id` is the
  /// draft encounter id, OR the sentinel `new` to CREATE one on finalize (the
  /// fast-path / debug entry). patientId/organizationId/patientName ride as query
  /// params so the debug jump-menu can open it from a plain path string.
  static const String clinicianEncounter = '/clinician/encounter/:id';

  /// The sentinel `:id` value that means "create a new encounter on finalize".
  static const String clinicianEncounterNew = 'new';

  /// Builds the concrete encounter path. [encounterId] null → the `new` sentinel.
  /// [partOfEncounterId] + [episodeOfCareId] thread the D4-35 care-thread links when
  /// this visit is booked as a follow-up FROM another visit (set silently on finalize).
  static String clinicianEncounterPath({
    String? encounterId,
    required String patientId,
    required String organizationId,
    String? patientName,
    String? partOfEncounterId,
    String? episodeOfCareId,
  }) {
    final id = encounterId ?? clinicianEncounterNew;
    final params = <String, String>{
      'patientId': patientId,
      'organizationId': organizationId,
      if (patientName != null) 'patientName': patientName,
      if (partOfEncounterId != null) 'partOf': partOfEncounterId,
      if (episodeOfCareId != null) 'episode': episodeOfCareId,
    };
    final query = params.entries
        .map((e) =>
            '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '/clinician/encounter/$id?$query';
  }

  /// Clinician appointment detail (Plan 07-13, UI-SPEC surface 8/14) — the SAME
  /// `appointment_detail_screen.dart` the patient route mounts, with the STAFF
  /// action rail (Mark arrived → Start encounter · Mark no-show). Two routes,
  /// one widget; account-shared by doctor + nurse like the rest of this block.
  static const String clinicianAppointmentDetail = '/clinician/appointment/:id';

  /// Builds the concrete clinician appointment-detail path.
  static String clinicianAppointmentDetailPath(String appointmentId) =>
      '/clinician/appointment/$appointmentId';

  /// Order diagnostic tests (Plan 04-05, LAB-01, composition ⑦) — a sub-surface of
  /// the encounter container. `:id` is the in-progress encounter id the order
  /// attaches to (the RPC derives the patient/facility FROM it). Reached from the
  /// point-of-care record action row + the debug jump-menu.
  static const String clinicianOrderTest = '/clinician/encounter/:id/order';

  /// Builds the concrete order-tests path for a given in-progress encounter id.
  /// [partOfEncounterId] threads the D4-35 care-thread link when the test is ordered
  /// FROM a source visit (set silently on the order).
  static String clinicianOrderTestPath(
    String encounterId, {
    String? partOfEncounterId,
  }) {
    final base = '/clinician/encounter/$encounterId/order';
    return partOfEncounterId == null
        ? base
        : '$base?partOf=${Uri.encodeQueryComponent(partOfEncounterId)}';
  }

  /// E-prescribe (Plan 04-06, RX-01, composition ⑧) — a DOCTOR-ONLY sub-surface of
  /// the encounter container. `:id` is the in-progress encounter the prescription
  /// attaches to (the RPC derives the patient/facility FROM it). patientId (+ the
  /// open's correlationId) ride as query params so the screen loads the patient's
  /// allergies for the D4-26 match. Reached from the point-of-care record action row
  /// + the debug jump-menu.
  static const String clinicianPrescribe = '/clinician/encounter/:id/prescribe';

  /// Builds the concrete prescribe path for an in-progress [encounterId] + the
  /// [patientId] whose allergies feed the D4-26 match ([correlationId] optional —
  /// reuses the open's audited READ when present).
  static String clinicianPrescribePath({
    required String encounterId,
    required String patientId,
    String? correlationId,
    String? priorPrescriptionId,
    String? partOfEncounterId,
    String? episodeOfCareId,
  }) {
    final params = <String, String>{
      'patientId': patientId,
      if (correlationId != null) 'correlationId': correlationId,
      if (priorPrescriptionId != null) 'prior': priorPrescriptionId,
      if (partOfEncounterId != null) 'partOf': partOfEncounterId,
      if (episodeOfCareId != null) 'episode': episodeOfCareId,
    };
    final query = params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '/clinician/encounter/$encounterId/prescribe?$query';
  }

  /// File upload (Plan 04-07, FILE-01/02, composition ⑨) — a sub-surface of the
  /// encounter container. `:id` is the in-progress encounter the files attach to;
  /// `patientId` rides as a query param (the server verifies the minted path root
  /// against it). Reached from the point-of-care record action row + the debug menu.
  static const String clinicianUploadFile = '/clinician/encounter/:id/upload';

  /// Builds the concrete upload path for an in-progress [encounterId] + the
  /// [patientId] the server verifies the reserved path against.
  static String clinicianUploadFilePath({
    required String encounterId,
    required String patientId,
  }) =>
      '/clinician/encounter/$encounterId/upload'
      '?patientId=${Uri.encodeQueryComponent(patientId)}';

  /// Care-thread / visit detail (Plan 04-11, D4-35/36, composition ⑪). `:id` is the
  /// anchor visit's encounter id; the screen renders its whole care thread (later ↑ /
  /// current / earlier ↓ — each a tappable card) + the optional "Name this episode".
  /// Reached from a thread card, the point-of-care record, and the debug jump-menu.
  static const String clinicianVisitDetail = '/clinician/visit/:id';

  /// Builds the concrete visit-detail path for a given anchor encounter id.
  static String clinicianVisitDetailPath(String encounterId) =>
      '/clinician/visit/$encounterId';

  /// Lab order detail — claim → audited reveal → act (Plan 05-05, LAB-02, UI-SPEC
  /// Composition ②). `:id` is the `service_requests` order id. Reached by tapping an
  /// inbox row (the minimal name-free `LabOrderRow` rides as GoRouter `extra` for an
  /// instant pre-claim render) + the debug jump-menu. A top-level route (above the
  /// lab shell), like the clinician `/clinician/encounter/:id/...` sub-surfaces.
  static const String labOrderDetail = '/lab/order/:id';

  /// Builds the concrete order-detail path for a given order id.
  static String labOrderDetailPath(String orderId) => '/lab/order/$orderId';

  /// Lab result-entry grid — the resulting screen (Plan 05-09, LAB-03, UI-SPEC
  /// Composition ③). `:id` is the accepted order. **Plan 05-05 OWNS this constant +
  /// route**, registering it now with a MINIMAL placeholder builder; 05-09 SWAPS the
  /// builder for the real `LabResultEntryScreen` at this already-registered route and
  /// does NOT re-declare the constant/route — so exactly one plan creates it and
  /// `flutter analyze` 0 holds at each wave.
  static const String labResultEntry = '/lab/order/:id/result';

  /// Builds the concrete result-entry path for a given order id.
  static String labResultEntryPath(String orderId) => '/lab/order/$orderId/result';

  /// Pharmacy prescription detail — claim → audited reveal → act (Plan 06-10,
  /// RX-03, UI-SPEC §2). `:id` is the `medication_requests` id. Reached by tapping
  /// an inbox row (the minimal masked [PharmacyScriptRow] rides as GoRouter `extra`
  /// for an instant pre-claim render) + the debug jump-menu. A cold-start / deep-link
  /// / debug entry with no `extra` renders the RPC's MASKED pre-claim branch (…0101),
  /// never a not_authorized dead-end (D6-28, T-06-45). A top-level route (above the
  /// pharmacist shell), like the lab detail routes and the clinician sub-surfaces.
  static const String pharmacistPrescriptionDetail =
      '/pharmacist/prescription/:id';

  /// Builds the concrete prescription-detail path for a given prescription id.
  static String pharmacistPrescriptionDetailPath(String prescriptionId) =>
      '/pharmacist/prescription/$prescriptionId';

  /// Pharmacy dispense screen — the RX-02 safety panel + dispense form (Plan 06-11,
  /// RX-02/RX-04, UI-SPEC §3). `:id` is the claimed prescription. **Plan 06-10 OWNS
  /// this constant + route** (PATTERNS GROUP I), registering it now with a MINIMAL
  /// placeholder builder so the prescription-detail "Dispense…" CTA is never a dead
  /// tap (ENGINEERING.md §2); **06-11 SWAPS the builder** for the real `PharmacistDispenseScreen`
  /// at this already-registered route and does NOT re-declare the constant/route — so
  /// exactly one plan creates it and `flutter analyze` 0 holds at each wave (mirrors
  /// the labs [labResultEntry] 05-05→05-09 protocol).
  static const String pharmacistDispense =
      '/pharmacist/prescription/:id/dispense';

  /// Builds the concrete dispense path for a given prescription id.
  static String pharmacistDispensePath(String prescriptionId) =>
      '/pharmacist/prescription/$prescriptionId/dispense';

  // ── Phase 7 — scheduling & atomic booking ────────────────────────────────
  // APPEND-ONLY registry. 07-11 is the first appender (wave 6); 07-12 → 07-13 →
  // 07-15 → 07-14 follow. Never renumber or rewrite another plan's entry.

  /// Patient Appointments tab (Plan 07-11, D7-29, UI-SPEC surface 1) — the NEW
  /// 5th patient shell destination, inserted at index 1 so the order reads
  /// Home · Appointments · Health · Records · Profile. Five is the Material 3
  /// `NavigationBar` maximum, and Profile stays last.
  static const String patientAppointments = '/patient/appointments';

  /// Booking flow (D7-09/32/06, UI-SPEC surfaces 3-7). **Plan 07-11 OWNS this
  /// constant + route**, registering it with a MINIMAL placeholder builder so
  /// the Home quick action and the tab's "Book appointment" CTA are never a dead
  /// tap (ENGINEERING.md §2); **07-12 SWAPS the builder** for the real
  /// `BookAppointmentScreen` at this already-registered route and does NOT
  /// re-declare the constant/route — exactly one plan creates it and
  /// `flutter analyze` 0 holds at each wave. This is the labs 05-05→05-09 /
  /// pharmacy 06-10→06-11 protocol, applied across a wave boundary.
  static const String patientAppointmentBook = '/patient/appointments/book';

  /// Patient appointment detail (Plan 07-11, D7-16/18, UI-SPEC surface 8).
  /// `:id` is the `appointments` row. ONE screen with a role-resolved action
  /// rail — this route is the PATIENT rail; the clinician route (07-13/07-14)
  /// mounts the same widget with the staff rail. Reached by tapping a row on the
  /// appointments tab + the debug jump-menu.
  ///
  /// Registered as a child of [patientAppointments] so its path is unambiguous
  /// against the literal `/book` sibling above (GoRouter matches the literal
  /// segment first).
  static const String patientAppointmentDetail = '/patient/appointments/:id';

  /// Builds the concrete appointment-detail path for a given appointment id.
  static String patientAppointmentDetailPath(String appointmentId) =>
      '/patient/appointments/$appointmentId';

  /// Enters the booking flow in RESCHEDULE mode for [appointmentId] (D7-16).
  ///
  /// **The handoff contract between 07-11 and 07-12.** The detail screen's
  /// "Reschedule" pushes this; the booking flow's confirm step reads
  /// `rescheduleOf` and calls `api_reschedule_appointment` (which cancels the
  /// original and inserts the linked replacement in ONE subtransaction) instead
  /// of `api_book_appointment`.
  ///
  /// It is a query param on the booking route rather than a route of its own
  /// because the two flows are the same three steps over the same free-times
  /// list — forking the route would fork the picker, which is exactly the
  /// duplication D7-34/DF-90 exists to prevent.
  static String patientAppointmentReschedulePath(String appointmentId) =>
      '/patient/appointments/book'
      '?rescheduleOf=${Uri.encodeQueryComponent(appointmentId)}';

  // ── Plan 07-14 (wave 8) — the availability editor + the STAFF booking seam ──

  /// Availability editor (Plan 07-14, D7-35/D7-01, UI-SPEC surface 13) →
  /// `manage_availability_screen.dart`. Account-shared by doctor + nurse, like
  /// the rest of the `/clinician` block.
  ///
  /// `:practitionerId` is WHOSE calendar is being edited: a doctor's own id when
  /// they edit their own hours, the doctor's id when a delegate edits someone
  /// else's. The screen titles itself "· Dr {name}" in the second case so it is
  /// never ambiguous whose times are changing.
  static const String clinicianManageAvailability =
      '/clinician/availability/:practitionerId';

  /// Builds the concrete availability-editor path.
  ///
  /// [practitionerId] null emits the `me` SENTINEL, which the screen resolves
  /// through the SAME `scheduleTargetProvider` the Schedule tab uses — the
  /// caller's own practitioner row for a doctor, the picked doctor for a nurse.
  /// A sentinel rather than a second route, exactly as [clinicianEncounterNew]
  /// is a sentinel inside [clinicianEncounterPath]: two routes onto one screen
  /// would need two `_redirect` cases and two debug entries for one surface.
  static String clinicianManageAvailabilityPath([String? practitionerId]) =>
      '/clinician/availability/'
      '${practitionerId ?? clinicianManageAvailabilitySelf}';

  /// The `:practitionerId` value meaning "whoever the provider surfaces are
  /// currently pointed at".
  static const String clinicianManageAvailabilitySelf = 'me';

  /// STAFF booking (Plan 07-14, D7-05/D7-07, UI-SPEC surface 12) — the **same**
  /// `book_appointment_screen.dart` the patient route mounts, in STAFF mode.
  ///
  /// One screen, two routes: the steps, the date strip, the free-times grid and
  /// the confirm sheet are identical, and forking the route would fork the
  /// picker — the duplication D7-34/DF-90 exists to prevent. What staff mode
  /// adds is a patient-select step in front and the force-overbook affordance;
  /// what it removes is the "Booking for…" selector, which is a patient's own
  /// dependents list.
  ///
  /// Optional query params PRE-FILL the flow when it is entered from a schedule
  /// row rather than from the tab (DF-116): `practitionerId` + `organizationId`
  /// name whose calendar, and `start` (an ISO-8601 UTC instant) + `end` name the
  /// window the free-window row was showing.
  static const String clinicianAppointmentBook = '/clinician/appointment/new';

  /// Enters staff booking pre-filled with a practitioner, a facility and,
  /// optionally, the exact window the caller tapped.
  ///
  /// [start]/[end] are INSTANTS and are serialised as UTC ISO-8601 — never a
  /// wall time and never a device-local string, because the receiving screen
  /// has to resolve them in the FACILITY's zone.
  static String clinicianAppointmentBookPath({
    String? practitionerId,
    String? organizationId,
    DateTime? start,
    DateTime? end,
  }) {
    final params = <String, String>{
      if (practitionerId != null) 'practitionerId': practitionerId,
      if (organizationId != null) 'organizationId': organizationId,
      if (start != null) 'start': start.toUtc().toIso8601String(),
      if (end != null) 'end': end.toUtc().toIso8601String(),
    };
    if (params.isEmpty) return clinicianAppointmentBook;
    final query = params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '$clinicianAppointmentBook?$query';
  }

  /// Enters STAFF booking in RESCHEDULE mode for [appointmentId] (DF-116).
  ///
  /// The staff twin of [patientAppointmentReschedulePath]: same query param,
  /// same server call (`api_reschedule_appointment`), different entry rail. A
  /// receptionist moving a patient's appointment must not be dropped into the
  /// PATIENT's own booking journey, which is why 07-13 left the staff rail's
  /// Reschedule absent until this route existed.
  static String clinicianAppointmentReschedulePath(String appointmentId) =>
      '$clinicianAppointmentBook'
      '?rescheduleOf=${Uri.encodeQueryComponent(appointmentId)}';
}

/// Maps a coarse JWT role string to its home route. Exhaustive over the nine
/// roles of the model (D-42 — `head_nurse` is a permission override, not a 10th
/// role). `lab_technician`+`lab_admin` share [RouteNames.labHome];
/// `clinic_admin`+`hospital_admin` share [RouteNames.adminHome]. An unknown role
/// falls through to [RouteNames.login] (re-login) rather than crashing.
///
/// Single source of truth shared by the GoRouter redirect (`_redirect`/`_roleHome`
/// in app_router.dart) and the MFA setup success step (which sends the user to
/// their shell once enrollment upgrades the session to aal2). Uses the JWT string
/// values ('clinic_admin', not 'clinicAdmin') matching `authz.valid_roles`.
String roleHomePath(String role) => switch (role) {
      'patient' => RouteNames.patientHome,
      'doctor' => RouteNames.doctorHome,
      'nurse' => RouteNames.nurseHome,
      'lab_technician' => RouteNames.labHome,
      'lab_admin' => RouteNames.labHome,
      'pharmacist' => RouteNames.pharmacistHome,
      'clinic_admin' => RouteNames.adminHome,
      'hospital_admin' => RouteNames.adminHome,
      'super_admin' => RouteNames.superAdminHome,
      _ => RouteNames.login,
    };

/// The Schedule tab for a coarse role — the role-resolved twin of
/// [roleHomePath], and for the same reason: a schedule path is **role-owned**,
/// so it can never be written as a constant by a screen that more than one role
/// reaches.
///
/// `ProviderScheduleScreen` is mounted TWICE — at [RouteNames.doctorSchedule]
/// and at [RouteNames.nurseSchedule] — while the availability editor that links
/// back to it lives under `/clinician/`, an *unowned* prefix both roles share.
/// A hardcoded `/doctor/schedule` there is therefore a permission claim the
/// nurse does not satisfy: `_redirect` case (f) rewrites any navigation onto a
/// prefix the actor does not own, which is the DF-133/DF-134 mechanism — a
/// red-screen from a pushed route, a silent bounce home from a tab root.
///
/// Anything without a Schedule tab falls back to its own home rather than to a
/// path it would only be bounced off.
String roleSchedulePath(String role) => switch (role) {
      'doctor' => RouteNames.doctorSchedule,
      'nurse' => RouteNames.nurseSchedule,
      _ => roleHomePath(role),
    };
