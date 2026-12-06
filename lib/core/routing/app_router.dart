import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/admin/presentation/admin_home_screen.dart';
import '../../features/admin/presentation/admin_permission_catalog_screen.dart';
import '../../features/admin/presentation/admin_user_detail_screen.dart';
import '../../features/admin/presentation/admin_users_list_screen.dart';
import '../../features/auth/presentation/awaiting_approval_screen.dart';
import '../../features/auth/presentation/biometric_lock_screen.dart';
import '../../features/auth/presentation/email_delivery_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/mfa_challenge_screen.dart';
import '../../features/auth/presentation/mfa_setup_screen.dart';
import '../../features/auth/presentation/phone_add_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/auth/presentation/reset_password_screen.dart';
import '../../features/auth/presentation/security_settings_screen.dart';
import '../../features/auth/presentation/sms_gateway_screen.dart';
import '../../features/auth/presentation/splash_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../features/auth/providers/auth_state_provider.dart';
import '../../features/auth/providers/mfa_provider.dart';
import '../../features/access_history/presentation/access_history_screen.dart';
import '../../features/appointments/presentation/appointment_detail_screen.dart';
import '../../features/appointments/presentation/book_appointment_screen.dart';
import '../../features/appointments/presentation/manage_availability_screen.dart';
import '../../features/appointments/presentation/patient_appointments_screen.dart';
import '../../features/appointments/presentation/provider_schedule_screen.dart';
import '../../features/appointments/presentation/reminder_preferences_screen.dart';
import '../../features/clinician/badge/presentation/provider_badge_screen.dart';
import '../../features/clinician/care_thread/presentation/visit_detail_screen.dart';
import '../../features/clinician/lookup/presentation/patient_lookup_screen.dart';
import '../../features/clinician/lookup/presentation/register_patient_screen.dart';
import '../../features/clinician/lookup/presentation/scan_card_screen.dart';
import '../../features/clinician/encounter/presentation/encounter_screen.dart';
import '../../features/clinician/orders/presentation/order_test_screen.dart';
import '../../features/clinician/prescribe/presentation/prescribe_screen.dart';
import '../../features/clinician/upload/presentation/upload_file_screen.dart';
import '../../features/clinician/record/presentation/patient_record_screen.dart';
import '../../features/consent/presentation/consent_list_screen.dart';
import '../../features/consent/presentation/record_sharing_section.dart';
import '../../features/consent/presentation/scan_provider_badge_screen.dart';
import '../../features/doctor/presentation/doctor_home_screen.dart';
import '../../features/health_card/presentation/health_card_screen.dart';
import '../../features/lab/presentation/lab_home_screen.dart';
import '../../features/lab/presentation/lab_order_detail_screen.dart';
import '../../features/lab/presentation/lab_results_screen.dart';
import '../../features/lab/presentation/lab_result_entry_screen.dart';
import '../../features/lab/domain/lab_inbox.dart' show LabOrderRow;
// Debug-only: referenced ONLY inside the `if (kDebugMode)` _debugRoutes spread
// below, so AOT tree-shaking removes the spike from release APKs (like the
// DebugMenuScreen import). Do NOT reference it from any non-debug route.
import '../../features/lab/dev/lab_realtime_spike.dart';
import '../../features/pharmacist/dev/pharmacy_realtime_spike.dart';
import '../../features/medical_info/presentation/medical_info_screen.dart';
import '../../features/reports/presentation/reports_list_screen.dart';
import '../../features/trends/presentation/trends_hub_screen.dart';
import '../../features/nurse/presentation/nurse_home_screen.dart';
import '../../features/onboarding/presentation/welcome_screen.dart';
import '../../features/onboarding/providers/onboarding_providers.dart';
import '../../features/find_care/presentation/find_care_screens.dart';
import '../../features/find_care/presentation/lab_screens.dart';
import '../../features/health_history/presentation/health_history_screens.dart';
import '../../features/practice_onboarding/presentation/practice_onboarding_screens.dart';
import '../../features/offline/presentation/outbox_dead_letter_screen.dart';
import '../../features/patient/presentation/claim_probe_screen.dart';
import '../../features/patient/presentation/claim_redeem_screen.dart';
import '../../features/patient/presentation/forced_change_password_screen.dart';
import '../../features/patient/presentation/identity_capture_screen.dart';
import '../../features/patient/presentation/patient_home_screen.dart';
import '../../features/patient/presentation/patient_records_screen.dart';
import '../../features/patient_access/patient_access_screens.dart';
import '../../features/shell/presentation/wave11_parity_routes.dart';
import '../../features/profile/presentation/profile_edit_screen.dart';
import '../../features/profile/presentation/profile_hub_screen.dart';
import '../../features/settings/presentation/appearance_screen.dart';
import '../../features/settings/presentation/settings_hub_screen.dart';
import '../../features/pharmacist/presentation/pharmacist_dispense_screen.dart';
import '../../features/pharmacist/presentation/pharmacist_home_screen.dart';
import '../../features/pharmacist/presentation/pharmacist_prescription_detail_screen.dart';
import '../../features/pharmacist/presentation/pharmacist_prescriptions_screen.dart';
import '../../features/pharmacist/domain/pharmacy_inbox.dart' show PharmacyScriptRow;
import '../../features/shell/admin_shell.dart';
import '../../features/shell/doctor_shell.dart';
import '../../features/shell/lab_shell.dart';
import '../../features/shell/nurse_shell.dart';
import '../../features/shell/patient_shell.dart';
import '../../features/shell/pharmacist_shell.dart';
import '../../features/shell/presentation/role_profile_screen.dart';
import '../../features/shell/super_admin_shell.dart';
import '../../features/super_admin/presentation/super_admin_home_screen.dart';
import '../../features/super_admin/presentation/platform_audit_screen.dart';
import '../../features/vault/presentation/vault_pin_reset_screen.dart';
import '../../features/vault/presentation/vault_pin_set_screen.dart';
import '../../features/vault/presentation/vault_unlock_gate.dart';
import '../../l10n/app_localizations.dart';
import 'route_names.dart';
import 'router_notifier.dart';

// SECURITY (T-00-14 / D-10 / D-11):
// The import of debug_menu_screen.dart is the ONLY import site in the entire
// codebase. It is placed here so that the AOT compiler can see it is referenced
// only inside `if (kDebugMode)` list spread below, and tree-shakes the entire
// DebugMenuScreen class from release APKs. Plan 05 CI verifies absence via a
// symbol-map grep after `flutter build apk --release`.
// ignore: conditional_import_path
import '../../features/debug/debug_menu_screen.dart';

part 'app_router.g.dart';

/// A role profile built with the live [AppLocalizations] role label.
/// [providerBadge] adds the clinician "My provider badge" link (doctor/nurse).
Widget _profile(
  BuildContext context,
  String Function(AppLocalizations) label, {
  bool providerBadge = false,
}) {
  final l10n = AppLocalizations.of(context)!;
  return RoleProfileScreen(roleLabel: label(l10n), showProviderBadge: providerBadge);
}

/// Auth-only / account-shared routes (Phase 1). These have NO NavigationBar
/// (the role shells own the bottom nav). The auth funnel + admin authz screens
/// are real (Plan 01-06); MFA/Security/Vault remain placeholders (Plan 01-09).
/// The paths exist so [_redirect] can gate every one.
final _authRoutes = <RouteBase>[
  GoRoute(
    path: RouteNames.login,
    builder: (context, state) => const LoginScreen(),
  ),
  GoRoute(
    path: RouteNames.register,
    builder: (context, state) => const RegisterScreen(),
  ),
  GoRoute(
    path: RouteNames.verifyEmail,
    builder: (context, state) => VerifyEmailScreen(
      // The register flow passes ?email=…; the verify screen masks it (1.4).
      email: state.uri.queryParameters['email'],
      debugOtp: kDebugMode ? state.uri.queryParameters['debugOtp'] : null,
    ),
  ),
  GoRoute(
    path: RouteNames.forgotPassword,
    builder: (context, state) => const ForgotPasswordScreen(),
  ),
  GoRoute(
    path: RouteNames.resetPassword,
    builder: (context, state) =>
        ResetPasswordScreen(email: state.uri.queryParameters['email']),
  ),
  GoRoute(
    path: RouteNames.pendingApproval,
    builder: (context, state) => const AwaitingApprovalScreen(),
  ),
  // MFA enrollment + login challenge (AUTH-10, Plan 01-08) — REAL screens.
  GoRoute(
    path: RouteNames.mfaSetup,
    builder: (context, state) => const MfaSetupScreen(),
  ),
  GoRoute(
    path: RouteNames.mfaChallenge,
    builder: (context, state) => const MfaChallengeScreen(),
  ),
  // Phone add + verify (AUTH-08 integration point, Plan 01-08) — REAL screen
  // (Send is production-disabled until the SMS gateway lands, DF-13).
  GoRoute(
    path: RouteNames.phoneAdd,
    builder: (context, state) => const PhoneAddScreen(),
  ),
  // Security Settings (UI-SPEC §5.1, D-55) — the REAL screen as of 01-10. Both
  // the canonical /security-settings route AND the /account/security alias the
  // role profiles link to resolve to the same screen (no third duplicate).
  GoRoute(
    path: RouteNames.securitySettings,
    builder: (context, state) => const SecuritySettingsScreen(),
  ),
  GoRoute(
    path: RouteNames.accountSecurity,
    builder: (context, state) => const SecuritySettingsScreen(),
  ),
  // DF-134 — the account-shared alias onto the SAME AppearanceScreen the patient
  // reaches at /patient/settings/appearance. The staff profiles point here
  // because `_redirect` case (f) bounces every non-patient role off `/patient/*`,
  // which made the shared profile's "Appearance" row a dead tap for all eight
  // staff roles. Same screen, same providers — only the path differs, exactly
  // like accountSecurity above.
  GoRoute(
    path: RouteNames.accountAppearance,
    builder: (context, state) => const AppearanceScreen(),
  ),
  // DF-08 / DF-13 integration-point screens (read-only provider/gateway status).
  // Reached from the debug jump-menu (not tappable Security-Settings rows — the
  // locked §5.1 uses inline "coming soon", founder-approved 2026-06-22).
  GoRoute(
    path: RouteNames.accountEmailDelivery,
    builder: (context, state) => const EmailDeliveryScreen(),
  ),
  GoRoute(
    path: RouteNames.accountSmsGateway,
    builder: (context, state) => const SmsGatewayScreen(),
  ),
  // Splash / onboarding entry (UI-SPEC 1.1). Reachable by any state (it offers
  // the explicit Sign-in / Register actions); used as the first-run surface and
  // the debug jump-menu entry.
  GoRoute(
    path: RouteNames.splash,
    builder: (context, state) => const SplashScreen(),
  ),
  // /vault → the Vault unlock gate (Plan 03-11, DF-09/DF-33, UI-SPEC §9). The
  // gate IS the step-up: it shows the biometric→PIN→reset ladder until a live
  // server grant is held (api_vault_unlock, …0055), then hands off to the
  // curated VaultScreen. The REAL data boundary is Plan 10's RLS deny — a router
  // overlay is not a data boundary (D3-09), so the gate mints/consumes the
  // server grant rather than gating content client-side. This replaces the
  // Phase-1 VaultPlaceholderScreen at the same route (no re-plumbing — the
  // Phase-1 seam explicitly left it for Phase 3). The timeline's masked-row tap
  // (Plan 03) routes to RouteNames.vaultGate → it now hits the ladder.
  GoRoute(
    path: RouteNames.vaultGate,
    builder: (context, state) => const VaultUnlockGate(),
  ),
  // Mandatory 6-digit Vault PIN set (DF-33). Pushed from the gate when no PIN is
  // set yet, and reached from the debug jump-menu. Pops `true` on success.
  GoRoute(
    path: RouteNames.vaultPinSet,
    builder: (context, state) => const VaultPinSetScreen(),
  ),
  // Vault PIN reset via email code (DF-33/DF-35). Pushed from the gate's
  // "Forgot PIN?" link + the debug jump-menu. Pops `true` on success.
  GoRoute(
    path: RouteNames.vaultPinReset,
    builder: (context, state) => const VaultPinResetScreen(),
  ),
  // A5 offline/outbox dead-letter surface (DF-02/D2-25). Account-shared (not
  // role-owned), matching the pattern of /account/* and /vault above.
  GoRoute(
    path: RouteNames.outboxDeadLetter,
    builder: (context, state) => const OutboxDeadLetterScreen(),
  ),
  // A1 identity-capture screen (Plan 05, D2-19/D2-21/D2-02/D2-06). Reached
  // from the patient-home soft prompt AND the debug jump-menu.
  GoRoute(
    path: RouteNames.identityCapture,
    builder: (context, state) => const IdentityCaptureScreen(),
  ),
  // A3 consent grant/revoke list (Plan 06, CONSENT-01/02, D2-12/D2-13).
  // Reached directly from the debug jump-menu.
  GoRoute(
    path: RouteNames.consentList,
    builder: (context, state) => const ConsentListScreen(),
  ),
  // Patient-side scan-a-provider-badge (Plan 04-10, DF-45). Reached from the
  // consent list's "Scan a provider's badge" action + the debug jump-menu. In
  // kDebugMode a `?debugToken=` simulates a completed scan of a seeded provider
  // badge so the scan→confirm→grant leg is exercisable WITHOUT a live camera.
  GoRoute(
    path: RouteNames.patientScanProviderBadge,
    builder: (context, state) => ScanProviderBadgeScreen(
      debugToken: kDebugMode ? state.uri.queryParameters['debugToken'] : null,
    ),
  ),
  // Patient-reported medical info (Plan 03-04, PAT-02/PAT-05, UI-SPEC §6). The
  // two-layer allergies/conditions/blood-group screen; account-shared like the
  // consent list above. Reached from the debug jump-menu (the dev clinical seed
  // supplies one provider + one patient allergy).
  GoRoute(
    path: RouteNames.patientMedicalInfo,
    builder: (context, state) => const MedicalInfoScreen(),
  ),
  // QR health card (Plan 06 / relocated by Plan 03-09). Formerly the Health-tab
  // body; now that the Health tab renders the trends hub (UI-SPEC §4), the card
  // lives as a standalone top-level route reached from the Home "Health card"
  // quick action + the Profile-adjacent surfaces + the debug jump-menu (never
  // orphaned). `push`ed as a full-screen page (no bottom nav), matching the
  // other account-shared screens.
  GoRoute(
    path: RouteNames.healthCard,
    builder: (context, state) => const HealthCardScreen(),
  ),
  // Patient trends hub (Plan 03-05, PAT-03, UI-SPEC §4). As of Plan 03-09 the
  // hub is the Health-tab BODY (the patient shell branch 1 owns
  // `RouteNames.patientHealth = /patient/health`) — so it is NOT re-registered
  // here (a duplicate path errors). Only the per-metric DEEP-LINK stays a
  // standalone top-level route (`:metric` = the observation code_code) — the
  // Home "Your trends" sparkline tap target + the debug jump-menu open it
  // full-screen featuring that metric (the dev clinical seed supplies 5
  // chartable vitals, ≥2 same-unit readings each).
  GoRoute(
    path: RouteNames.patientTrendDetail,
    builder: (context, state) =>
        TrendsHubScreen(initialMetricCode: state.pathParameters['metric']),
  ),
  // Patient Reports list (Plan 03-06, PAT-04, UI-SPEC §3). The READ-only report-
  // file list within the Records tab — signed-URL → OS viewer (in-app fallback
  // only when the OS lacks one) + per-file offline download + the card / record-
  // summary PDF exports. Reached from the Records-tab app-bar action + the debug
  // jump-menu (the dev clinical seed supplies the sample attachment rows).
  GoRoute(
    path: RouteNames.patientReports,
    builder: (context, state) => const ReportsListScreen(),
  ),
  // Patient Access history (Plan 03-07, CONSENT-04, UI-SPEC §8). The enriched,
  // reverse-chron "who accessed / changed my record" receipt list over the
  // owner-scoped audit projection (api_get_my_access_history), with the HIGH-
  // visibility break-glass flag + filters + pagination. Account-shared like the
  // consent list; reached from the debug jump-menu (the dev clinical seed
  // supplies a cross-actor read + a break-glass row so it opens populated).
  GoRoute(
    path: RouteNames.patientAccessHistory,
    builder: (context, state) => const AccessHistoryScreen(),
  ),
  // Patient Profile EDIT (Plan 03-08, PAT-02, UI-SPEC §7). The Calm-Clinical
  // tiered form: emergency-contact free · email/phone via GoTrue OTP ·
  // name/DoB/gender/address/blood-group read-only-deferred (DF-47/Phase-8) ·
  // CNIC never editable. Reached from the Profile hub's "Edit profile" row + the
  // debug jump-menu (sign in as the dev patient seed first so api_get_my_record
  // has a real auth.uid()). The email/phone change sheet opens from within it.
  GoRoute(
    path: RouteNames.patientProfileEdit,
    builder: (context, state) => const ProfileEditScreen(),
  ),
  // Settings hub + Appearance picker (Plan 03-09, QUAL-04/DF-15, UI-SPEC §10).
  // The hub links Appearance + the built Security Settings; the Appearance
  // picker is the user-facing 3-theme × light/dark/system switcher over the
  // wired themeVariantProvider/themeModeProvider (live-apply, persisted).
  // Account-shared top-level routes; reached from the Profile hub's "Settings"
  // row + the debug jump-menu (FND-06).
  GoRoute(
    path: RouteNames.patientSettings,
    builder: (context, state) => const SettingsHubScreen(),
  ),
  GoRoute(
    path: RouteNames.patientAppearance,
    builder: (context, state) => const AppearanceScreen(),
  ),
  // Record-sharing section (Plan 04-09, D4-13, UI-SPEC §10 comp ⑩): the patient
  // Private/Open posture control (step-up-gated) + per-item hide/reveal. Reached
  // from the Settings hub's "Record sharing" row + the debug jump-menu (FND-06).
  GoRoute(
    path: RouteNames.patientRecordSharing,
    builder: (context, state) => const RecordSharingSection(),
  ),
  // Reminder preferences (Plan 07-15, D7-23 / D7-39, UI-SPEC surface 9): the
  // lead-time chips + the notification permission ladder + the honest
  // "scheduled on this phone" line. A top-level route in the
  // /patient/settings/* family, exactly like the two above; reached from the
  // Settings hub and the debug jump-menu (FND-06).
  GoRoute(
    path: RouteNames.patientReminderPreferences,
    builder: (context, state) => const ReminderPreferencesScreen(),
  ),
  GoRoute(
    path: RouteNames.patientSymptomCheck,
    builder: (context, state) => const PatientSymptomCheckScreen(),
  ),
  GoRoute(
    path: RouteNames.patientFeedback,
    builder: (context, state) => const PatientFeedbackScreen(),
  ),
  // ── Phase 7 — patient scheduling surfaces (Plans 07-11, 07-12) ──────────
  // /patient/appointments/book — the booking flow. 07-11 registered this route
  // with a minimal placeholder so the Home quick action and the tab CTA were
  // never a dead tap; 07-12 SWAPPED the builder here for the real screen. The
  // route CONSTANT and its position are unchanged — only the builder moved
  // (the labs 05-05→05-09 / pharmacy 06-10→06-11 protocol, completed).
  //
  // ⚠ ORDER MATTERS. This LITERAL `/book` segment is declared BEFORE the
  // `/:id` route below, because GoRouter matches in declaration order and
  // `/:id` would otherwise swallow "book" as an appointment id.
  //
  // `?rescheduleOf=<id>` puts the flow in D7-16 reschedule mode: it skips
  // discovery and opens the ORIGINAL appointment's time step, because
  // api_reschedule_appointment re-inserts against the original row's own
  // practitioner and organization (`…0119:209`) — offering a doctor picker
  // whose answer the RPC ignores would be worse than not offering one.
  //
  // The tab itself is a shell branch (`/patient/appointments`), so only these
  // deeper paths live here — the same split the Health tab already uses
  // (`/patient/health` is a branch, `/patient/health/trend/:metric` is not).
  GoRoute(
    path: RouteNames.patientAppointmentBook,
    builder: (context, state) => BookAppointmentScreen(
      rescheduleOf: state.uri.queryParameters['rescheduleOf'],
      // Wave 13: the public directory's "Book" hand-off (patient mode).
      initialPractitionerId: state.uri.queryParameters['practitionerId'],
      initialOrganizationId: state.uri.queryParameters['facilityId'],
      initialPractitionerLabel: state.uri.queryParameters['practitionerName'],
      initialFacilityLabel: state.uri.queryParameters['facilityName'],
    ),
  ),
  // /patient/appointments/:id — the role-resolved appointment detail (Plan
  // 07-11, D7-16/18, UI-SPEC surface 8), mounted here with the PATIENT rail.
  // The clinician route (07-13/07-14) mounts the SAME widget with the staff
  // rail — two routes, one screen. Declared AFTER `/book` so the literal
  // segment wins the match.
  GoRoute(
    path: RouteNames.patientAppointmentDetail,
    builder: (context, state) => AppointmentDetailScreen(
      appointmentId: state.pathParameters['id'] ?? '',
    ),
  ),
  // ── Claim / reconciliation flow (Plan 09, D2-05/§A4) ────────────────────
  // A4a forced Change-Password — reached post-A4a-sign-in (Phase-4 provider-
  // create integration point, H4) and from the debug jump-menu.
  GoRoute(
    path: RouteNames.forcedChangePassword,
    builder: (context, state) => const ForcedChangePasswordScreen(),
  ),
  // A4b walk-in claim-code redemption. `?patientId=` identifies the unclaimed
  // record printed (as an App ID lookup) on the walk-in slip; the debug menu
  // seeds it against Task 1's local/dev seed row.
  GoRoute(
    path: RouteNames.claimRedeem,
    builder: (context, state) => ClaimRedeemScreen(
      patientId: state.uri.queryParameters['patientId'] ?? '',
    ),
  ),
  // A4c masked probe + A4d already-claimed branch.
  GoRoute(
    path: RouteNames.claimProbe,
    builder: (context, state) => const ClaimProbeScreen(),
  ),
  ..._wave13Routes,
];

/// Wave 13 Track 7 routes (WAVE13-CONTRACTS.md §4 parity). The patient ones sit
/// under the patient-owned `/patient` prefix; `/practice/setup*` is reachable by
/// a pending applicant (see [_redirect] case (c)).
final _wave13Routes = <RouteBase>[
  GoRoute(
    path: RouteNames.welcome,
    builder: (context, state) => const WelcomeEntryScreen(),
  ),
  GoRoute(
    path: RouteNames.welcomeStep,
    builder: (context, state) {
      final step = state.pathParameters['step'] ?? 'question';
      return WelcomeScreen(
        key: ValueKey(state.uri.toString()),
        step: WelcomeScreen.steps.contains(step) ? step : 'question',
        notice: state.uri.queryParameters['notice'],
        then: state.uri.queryParameters['then'],
      );
    },
  ),
  GoRoute(
    path: RouteNames.healthHistory,
    builder: (context, state) => HealthHistoryScreen(
      patientId: state.uri.queryParameters['for'],
    ),
  ),
  GoRoute(
    path: RouteNames.healthHistorySection,
    builder: (context, state) => IntakeSectionScreen(
      sectionKey: state.pathParameters['section'] ?? '',
      patientId: state.uri.queryParameters['for'],
    ),
  ),
  GoRoute(
    path: RouteNames.findCare,
    builder: (context, state) => const FindCareScreen(),
  ),
  GoRoute(
    path: RouteNames.findCareResults,
    builder: (context, state) => CareResultsScreen(
      specialtyCode: state.uri.queryParameters['specialty'],
      kind: state.uri.queryParameters['kind'],
    ),
  ),
  GoRoute(
    path: RouteNames.practitionerProfile,
    builder: (context, state) =>
        PractitionerProfileScreen(slug: state.pathParameters['slug'] ?? ''),
  ),
  GoRoute(
    path: RouteNames.facilityProfile,
    builder: (context, state) =>
        FacilityProfileScreen(slug: state.pathParameters['slug'] ?? ''),
  ),
  GoRoute(
    path: RouteNames.labSearch,
    builder: (context, state) => const LabTestsScreen(),
  ),
  GoRoute(
    path: RouteNames.patientLabProfile,
    builder: (context, state) => LabProfileScreen(
      slug: state.pathParameters['slug'] ?? '',
      serviceRequestId: state.uri.queryParameters['order'],
    ),
  ),
  GoRoute(
    path: RouteNames.labBooking,
    builder: (context, state) => LabBookingScreen(
      labSlug: state.uri.queryParameters['lab'],
      serviceRequestId: state.uri.queryParameters['order'],
      offeringId: state.uri.queryParameters['offering'],
    ),
  ),
  GoRoute(
    path: RouteNames.practiceOnboarding,
    builder: (context, state) => PracticeOnboardingScreen(
      practiceType: state.uri.queryParameters['type'],
    ),
  ),
  GoRoute(
    path: RouteNames.practiceOnboardingStatus,
    builder: (context, state) => const PracticeOnboardingStatusScreen(),
  ),
];

/// Clinician lookup / register / open routes (Plan 04-02, ENC-01). Account-shared
/// by doctor + nurse (NOT owned by a role prefix), so [_redirect] case (f) never
/// bounces either clinician off them — mirrors the /account and /vault surfaces.
/// The register route + screen land in Task 3 of this plan.
final _clinicianRoutes = <RouteBase>[
  GoRoute(
    path: RouteNames.clinicianPatientLookup,
    builder: (context, state) => const PatientLookupScreen(),
    routes: [
      // /clinician/lookup/scan — the QR camera hero, pushed from the lookup CTA
      // (pops the scanned card_token) + reachable from the debug jump-menu. In
      // kDebugMode a `?debugToken=` simulates a completed scan of a seeded
      // card_token so the leg is exercisable without a live camera (FND-06).
      GoRoute(
        path: 'scan',
        builder: (context, state) => ScanCardScreen(
          debugToken:
              kDebugMode ? state.uri.queryParameters['debugToken'] : null,
        ),
      ),
    ],
  ),
  // /clinician/register — the explicit provider-registration form (Task 3).
  GoRoute(
    path: RouteNames.clinicianRegisterPatient,
    builder: (context, state) => const RegisterPatientScreen(),
  ),
  GoRoute(
    path: RouteNames.clinicianRooming,
    builder: (context, state) => const RoomingHubScreen(),
  ),
  GoRoute(
    path: RouteNames.clinicianRehabilitation,
    builder: (context, state) => const RehabilitationHubScreen(),
  ),
  GoRoute(
    path: RouteNames.clinicianDental,
    builder: (context, state) => const DentalStagesHubScreen(),
  ),
  GoRoute(
    path: RouteNames.clinicianInpatient,
    builder: (context, state) => const InpatientBoardHubScreen(),
  ),
  GoRoute(
    path: RouteNames.clinicianEdMar,
    builder: (context, state) => const EdMarHubScreen(),
  ),
  // /clinician/badge — the provider-badge QR (Plan 04-10, DF-45). Reached from
  // the clinician Profile tab + the debug jump-menu; account-shared like the
  // lookup surfaces (never bounced by the cross-role redirect).
  GoRoute(
    path: RouteNames.clinicianBadge,
    builder: (context, state) => const ProviderBadgeScreen(),
  ),
  // /clinician/patient/:id — the ENC-03 point-of-care record (summary header +
  // reused cross-facility timeline, Plan 04-03). Reached AFTER the treatment
  // bootstrap: `extra` carries {record: identity projection, correlation_id: the
  // open's id} so the summary read REUSES the open's single audited READ (D4-10).
  // A deep-link (debug jump-menu) passes no extra → identity is resolved via
  // api_get_patient_record + a fresh READ is logged for that genuine open.
  GoRoute(
    path: RouteNames.clinicianPatientRecord,
    builder: (context, state) {
      final extra = state.extra;
      final map =
          extra is Map<String, dynamic> ? extra : const <String, dynamic>{};
      return PatientRecordScreen(
        patientId: state.pathParameters['id'] ?? '',
        correlationId: map['correlation_id'] as String?,
        identity: map['record'] as Map<String, dynamic>?,
        // The bootstrap's in-progress encounter (extra), or a debug ?encounterId=.
        encounterId: (map['encounter_id'] as String?) ??
            state.uri.queryParameters['encounterId'],
      );
    },
  ),
  // /clinician/encounter/:id — encounter documentation (Plan 04-04, ENC-02). `:id`
  // is the draft encounter id OR the sentinel `new` (create on finalize). The
  // patient/org/name ride as query params (so the debug menu opens it from a path
  // string, and the record's "Document encounter" action can too).
  GoRoute(
    path: RouteNames.clinicianEncounter,
    builder: (context, state) {
      final idParam = state.pathParameters['id'];
      final q = state.uri.queryParameters;
      return EncounterScreen(
        encounterId: (idParam == null ||
                idParam == RouteNames.clinicianEncounterNew)
            ? null
            : idParam,
        patientId: q['patientId'] ?? '',
        organizationId: q['organizationId'] ?? '',
        patientName: q['patientName'],
        // D4-35: a follow-up booked FROM a visit threads its care-thread links.
        partOfEncounterId: q['partOf'],
        episodeOfCareId: q['episode'],
      );
    },
  ),
  // /clinician/appointment/:id — the STAFF-railed appointment detail (Plan
  // 07-13, UI-SPEC surfaces 8 + 14). The SAME widget the patient route mounts;
  // only the rail differs, which is why the hero, the link rows, the zone note
  // and every state are written once. Reached from a schedule row, a worklist
  // "Today's appointments" row, and the debug jump-menu.
  //
  // ⚠ ORDER MATTERS. The LITERAL `/clinician/appointment/new` route below is
  // declared BEFORE this `/:id` one — GoRouter matches in declaration order and
  // `/:id` would otherwise swallow "new" as an appointment id. Same guard the
  // patient `/book` vs `/:id` pair already carries.
  //
  // /clinician/appointment/new — STAFF booking (Plan 07-14, UI-SPEC surface 12).
  // The SAME BookAppointmentScreen the patient route mounts, in staff mode:
  // patient-select → practitioner → time → confirm, plus the force-overbook
  // affordance a patient never sees. `?rescheduleOf=` is the staff twin of the
  // patient reschedule entry (DF-116); `?practitionerId=&organizationId=&start=
  // &end=` pre-fill the flow when it is entered from a free-window row.
  GoRoute(
    path: RouteNames.clinicianAppointmentBook,
    builder: (context, state) {
      final q = state.uri.queryParameters;
      return BookAppointmentScreen(
        staffMode: true,
        rescheduleOf: q['rescheduleOf'],
        initialPractitionerId: q['practitionerId'],
        initialOrganizationId: q['organizationId'],
        // Instants on the wire, parsed back as instants. A failed parse yields
        // null and the flow simply opens unfilled — never a fabricated time.
        initialStart: DateTime.tryParse(q['start'] ?? ''),
        initialEnd: DateTime.tryParse(q['end'] ?? ''),
      );
    },
  ),
  GoRoute(
    path: RouteNames.clinicianAppointmentDetail,
    builder: (context, state) => AppointmentDetailScreen(
      appointmentId: state.pathParameters['id'] ?? '',
      rail: AppointmentDetailRail.staff,
    ),
  ),
  // /clinician/availability/:practitionerId — the availability editor (Plan
  // 07-14, D7-35/D7-01, UI-SPEC surface 13). Account-shared by doctor + nurse:
  // a doctor edits their own hours, a delegate edits the doctor's. The `me`
  // sentinel resolves through the same scheduleTargetProvider the Schedule tab
  // uses, so the two can never disagree about whose calendar is on screen.
  GoRoute(
    path: RouteNames.clinicianManageAvailability,
    builder: (context, state) => ManageAvailabilityScreen(
      practitionerId: state.pathParameters['practitionerId'] ??
          RouteNames.clinicianManageAvailabilitySelf,
    ),
  ),
  // /clinician/encounter/:id/order — order diagnostic tests (Plan 04-05, LAB-01,
  // composition ⑦). `:id` is the in-progress encounter the order attaches to (the
  // RPC derives the patient/facility FROM it). Reached from the record action row,
  // a care-thread "Order a test from this visit", + the debug jump-menu.
  GoRoute(
    path: RouteNames.clinicianOrderTest,
    builder: (context, state) => OrderTestScreen(
      encounterId: state.pathParameters['id'] ?? '',
      partOfEncounterId: state.uri.queryParameters['partOf'], // D4-35 care-thread link
    ),
  ),
  // /clinician/encounter/:id/prescribe — e-prescribe (Plan 04-06, RX-01, comp ⑧).
  // Doctor-only (the DB is the boundary; a nurse sees a cosmetic denied state). `:id`
  // is the in-progress encounter; patientId (+ correlationId) ride as query params so
  // the screen loads the patient's allergies for the D4-26 match. A "Refill from a
  // visit" (Plan 04-11) threads prior/partOf/episode as the care-thread links.
  GoRoute(
    path: RouteNames.clinicianPrescribe,
    builder: (context, state) => PrescribeScreen(
      encounterId: state.pathParameters['id'] ?? '',
      patientId: state.uri.queryParameters['patientId'] ?? '',
      correlationId: state.uri.queryParameters['correlationId'],
      priorPrescriptionId: state.uri.queryParameters['prior'],
      partOfEncounterId: state.uri.queryParameters['partOf'],
      episodeOfCareId: state.uri.queryParameters['episode'],
    ),
  ),
  // /clinician/encounter/:id/upload — file upload (Plan 04-07, FILE-01/02, comp ⑨).
  // `:id` is the in-progress encounter the files attach to; patientId rides as a
  // query param (the server verifies the reserved path root against it). Reached
  // from the record action row + the debug jump-menu.
  GoRoute(
    path: RouteNames.clinicianUploadFile,
    builder: (context, state) => UploadFileScreen(
      encounterId: state.pathParameters['id'] ?? '',
      patientId: state.uri.queryParameters['patientId'] ?? '',
    ),
  ),
  // /clinician/visit/:id — care-thread / visit detail (Plan 04-11, D4-35/36, comp ⑪).
  // `:id` is the anchor visit's encounter id; the screen renders its whole care thread
  // (later ↑ / current / earlier ↓, each a tappable card) + the "Name this episode"
  // affordance. Reached from a thread card, the point-of-care record, + the debug menu.
  GoRoute(
    path: RouteNames.clinicianVisitDetail,
    builder: (context, state) => ClinicianVisitDetailScreen(
      encounterId: state.pathParameters['id'] ?? '',
    ),
  ),
  // /lab/order/:id — lab order detail (Plan 05-05, LAB-02, comp ②). Claim → audited
  // reveal → act. The minimal name-free inbox row (D5-31) rides as `extra` from the
  // inbox for an instant pre-claim render; a debug jump passes none (the screen then
  // reconciles the minimal fields from the inbox). A top-level route above the lab
  // shell, like the clinician sub-surfaces.
  GoRoute(
    path: RouteNames.labOrderDetail,
    builder: (context, state) => LabOrderDetailScreen(
      orderId: state.pathParameters['id'] ?? '',
      initial: state.extra is LabOrderRow ? state.extra as LabOrderRow : null,
    ),
  ),
  // /lab/order/:id/result — result-entry grid (Plan 05-09, LAB-03, comp ③). 05-05
  // registered this route + constant with a placeholder; 05-09 SWAPS the builder for
  // the real LabResultEntryScreen at the SAME registered route (one definition — the
  // constant/route are NOT re-declared here). `:id` is the accepted order id.
  GoRoute(
    path: RouteNames.labResultEntry,
    builder: (context, state) =>
        LabResultEntryScreen(orderId: state.pathParameters['id'] ?? ''),
  ),
  // /pharmacist/prescription/:id — pharmacy prescription detail (Plan 06-10, RX-03,
  // UI-SPEC §2). Claim → audited reveal → act. The masked, name-free, drug-free
  // inbox row (D6-28) rides as `extra` from the inbox for an instant pre-claim
  // render; a cold-start / deep-link / debug jump passes none — the screen then
  // renders the RPC's MASKED pre-claim branch (…0101), never a not_authorized
  // dead-end (T-06-45). A top-level route above the pharmacist shell, like the lab
  // detail routes.
  GoRoute(
    path: RouteNames.pharmacistPrescriptionDetail,
    builder: (context, state) => PharmacistPrescriptionDetailScreen(
      prescriptionId: state.pathParameters['id'] ?? '',
      initial: state.extra is PharmacyScriptRow
          ? state.extra as PharmacyScriptRow
          : null,
    ),
  ),
  // /pharmacist/prescription/:id/dispense — the RX-02 dispense screen (Plan 06-11,
  // RX-02/RX-04, UI-SPEC §3). 06-10 owned this route with a placeholder so the
  // detail's "Dispense…" CTA was never a dead tap; **06-11 SWAPS the builder here**
  // for the real PharmacistDispenseScreen at the SAME registered route (the
  // constant/route are NOT re-declared — the labs labResultEntry 05-05→05-09
  // protocol). The RX-02 safety panel + dispense form + server-verified re-auth.
  GoRoute(
    path: RouteNames.pharmacistDispense,
    builder: (context, state) => PharmacistDispenseScreen(
      prescriptionId: state.pathParameters['id'] ?? '',
    ),
  ),
];

/// The seven role-group navigation shells (Plan 01-07).
///
/// Each is a [StatefulShellRoute.indexedStack] wrapping its shell widget and
/// declaring branch routes that map exactly the route_names from Task 1. The
/// indexed-stack preserves each tab's state. The [_redirect] routes each role to
/// its own shell and blocks cross-role navigation.
final _roleShellRoutes = <RouteBase>[
  // ── Patient — Home · Health · Records · Profile (4 tabs, approved) ──────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => PatientShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.patientHome,
          builder: (ctx, state) => const PatientHomeScreen(),
        ),
      ]),
      // Appointments tab (branch 1) — Plan 07-11, D7-29, UI-SPEC surface 1.
      // Inserted here so the bar reads Home · Appointments · Health · Records ·
      // Profile; Health/Records/Profile shift by one, which is invisible because
      // every navigation in the app is by PATH (no `goBranch(n)` literal exists
      // outside RoleNavScaffold's own onDestinationSelected).
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.patientAppointments,
          builder: (ctx, state) => const PatientAppointmentsScreen(),
        ),
      ]),
      // Health tab (branch 2) → the trends hub (UI-SPEC §4 "Health tab body →
      // a trends hub"; Plan 03-09 completes the Plan-05 deferral). The QR
      // health-card is RELOCATED (not orphaned): it stays reachable via the
      // Home "Health card" quick action → /patient/health-card + the standalone
      // GoRoute in _authRoutes above. The nav icon in patient_shell.dart moves
      // from qr_code_2 (QR) to monitoring (trends) to match the new body.
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.patientHealth,
          builder: (ctx, state) => const TrendsHubScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.patientRecords,
          builder: (ctx, state) => const PatientRecordsScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          // Plan 03-08: the patient Profile tab is now the REAL hub (identity
          // card + link rows to every Phase-3 surface + log out) over
          // api_get_my_record — replacing the shared RoleProfileScreen
          // placeholder for the patient. Other roles keep _profile below.
          path: RouteNames.patientProfile,
          builder: (ctx, state) => const ProfileHubScreen(),
        ),
      ]),
    ],
  ),

  // ── Doctor — Home · Schedule · Patients · Profile ──────────────────────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => DoctorShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.doctorHome,
          builder: (ctx, state) => const DoctorHomeScreen(),
        ),
      ]),
      // Schedule tab (branch 1) — Plan 07-13, D7-30/D7-31, UI-SPEC surface 10.
      // Patients/Profile shift by one, which is invisible: every navigation is
      // by PATH (no `goBranch(n)` literal exists outside RoleNavScaffold).
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.doctorSchedule,
          builder: (ctx, state) => const ProviderScheduleScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          // Plan 04-08 (D4-02): the Patients tab is the real clinician worklist
          // (composition ①) — the placeholder is replaced by the shared worklist
          // body over the AUDITED api_get_clinician_worklist read.
          path: RouteNames.doctorPatients,
          builder: (ctx, state) => const DoctorHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.doctorProfile,
          builder: (ctx, state) =>
              _profile(ctx, (l) => l.roleDoctor, providerBadge: true),
        ),
      ]),
    ],
  ),

  // ── Nurse — Home · Schedule · Tasks · Profile ──────────────────────────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => NurseShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.nurseHome,
          builder: (ctx, state) => const NurseHomeScreen(),
        ),
      ]),
      // Schedule tab (branch 1) — the SAME screen the doctor shell mounts.
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.nurseSchedule,
          builder: (ctx, state) => const ProviderScheduleScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          // Plan 04-08 (D4-02): the Tasks tab is the real clinician worklist
          // (composition ①) — the placeholder is replaced by the shared worklist
          // body over the AUDITED api_get_clinician_worklist read.
          path: RouteNames.nurseTasks,
          builder: (ctx, state) => const NurseHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.nurseProfile,
          builder: (ctx, state) =>
              _profile(ctx, (l) => l.roleNurse, providerBadge: true),
        ),
      ]),
    ],
  ),

  // ── Lab (technician + admin) — Home · Results · Profile ────────────────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => LabShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.labHome,
          builder: (ctx, state) => const LabHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          // Plan 05-10 (LAB-03, composition ④): the Results tab is the real
          // my-work list over api_get_lab_results (…0088) — the placeholder is
          // replaced by LabResultsScreen (status-filtered; Draft rows resume the
          // grid). NO realtime (this is "my work", not the incoming queue).
          path: RouteNames.labResults,
          builder: (ctx, state) => const LabResultsScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.labProfile,
          builder: (ctx, state) => _profile(ctx, (l) => l.roleLab),
        ),
      ]),
    ],
  ),

  // ── Pharmacist — Home · Prescriptions · Profile ────────────────────────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => PharmacistShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.pharmacistHome,
          builder: (ctx, state) => const PharmacistHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          // Plan 06-12 (RX-04, composition ④): the Prescriptions tab is the real
          // my-work list over api_get_pharmacy_prescriptions (…0106) — the
          // placeholder is replaced by PharmacistPrescriptionsScreen (lane-filtered;
          // Partially-filled rows resume the dispense screen). NO realtime (this is
          // "my work", not the incoming queue).
          path: RouteNames.pharmacistPrescriptions,
          builder: (ctx, state) => const PharmacistPrescriptionsScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.pharmacistProfile,
          builder: (ctx, state) => _profile(ctx, (l) => l.rolePharmacist),
        ),
      ]),
    ],
  ),

  // ── Admin (clinic/hospital) — Home · Authz · Settings ──────────────────
  // The Authz branch hosts the Plan 06 admin screens. The Authz *tab* is
  // visibility-gated in AdminShell by the live api_has_permission RPC; the
  // routes always exist (the shell maps visible-index ↔ branch-index).
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => AdminShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.adminHome,
          builder: (ctx, state) => const AdminHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.adminUsers, // /admin/users (Plan 06)
          builder: (ctx, state) => const AdminUsersListScreen(),
          routes: [
            GoRoute(
              // /admin/users/:userId (Plan 06) — nested so it stays in the
              // Authz branch and keeps the bottom nav.
              path: ':userId',
              builder: (ctx, state) => AdminUserDetailScreen(
                userId: state.pathParameters['userId'] ?? '',
              ),
            ),
          ],
        ),
        GoRoute(
          path: RouteNames.adminPermCatalog, // /admin/permissions (Plan 06)
          builder: (ctx, state) => const AdminPermissionCatalogScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        // DF-20: the admin Settings tab now hosts the REAL Security Settings
        // screen (which includes the D-40 Log out via UI-SPEC §5.1), so the
        // clinic/hospital-admin shell finally has a reachable sign-out — was a
        // _tabPlaceholder with no way to log out.
        GoRoute(
          path: RouteNames.adminSettings,
          builder: (ctx, state) => const SecuritySettingsScreen(),
        ),
      ]),
    ],
  ),

  // ── Super admin — Home · Users · Audit · Settings ──────────────────────
  StatefulShellRoute.indexedStack(
    builder: (ctx, state, shell) => SuperAdminShell(shell: shell),
    branches: [
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.superAdminHome,
          builder: (ctx, state) => const SuperAdminHomeScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        // Super-admin gets the REAL users list (was a placeholder). super_admin
        // can administer ALL users via api_list_admin_users — including the
        // facility-less no-code "request access" accounts that facility admins
        // cannot see (DF-37) — so this is where those pending requests get
        // approved + assigned a role.
        GoRoute(
          path: RouteNames.superAdminUsers, // /super-admin/users
          builder: (ctx, state) => const AdminUsersListScreen(
            detailBasePath: RouteNames.superAdminUsers,
          ),
          routes: [
            GoRoute(
              // /super-admin/users/:userId — same detail + approve-with-role
              // screen the admin shell uses; kept under /super-admin so the
              // cross-role redirect never bounces super_admin out.
              path: ':userId',
              builder: (ctx, state) => AdminUserDetailScreen(
                userId: state.pathParameters['userId'] ?? '',
              ),
            ),
          ],
        ),
      ]),
      StatefulShellBranch(routes: [
        GoRoute(
          path: RouteNames.superAdminAudit,
          builder: (ctx, state) => const PlatformAuditScreen(),
        ),
      ]),
      StatefulShellBranch(routes: [
        // DF-20: the super-admin Settings tab now hosts the REAL Security
        // Settings screen (with the D-40 Log out) — was a _tabPlaceholder with
        // no sign-out. After this every one of the 7 role shells has a reachable
        // Log out.
        GoRoute(
          path: RouteNames.superAdminSettings,
          builder: (ctx, state) => const SecuritySettingsScreen(),
        ),
      ]),
    ],
  ),
];

/// Debug-only routes — included ONLY when [kDebugMode] is true.
///
/// [kDebugMode] is a compile-time constant; in release builds the
/// `if (kDebugMode)` branch is dead code and the AOT compiler tree-shakes
/// both this list and all of [DebugMenuScreen] from the binary (D-10 / D-11).
final _debugRoutes = <RouteBase>[
  GoRoute(
    path: RouteNames.debugMenu,
    builder: (context, state) => const DebugMenuScreen(),
  ),
  // Visual preview of the biometric lock screen (the real lock is an overlay in
  // app.dart; this route renders the same widget for review on any device).
  GoRoute(
    path: RouteNames.debugBiometricLock,
    builder: (context, state) => const BiometricLockScreen(),
  ),
  // Plan 05-04 Task 1 realtime subscribe spike — the throwaway service_requests
  // postgres_changes diagnostic (own `lab-inbox-spike` topic, never the inbox
  // path) used to empirically confirm the four A2 realtime behaviours on the
  // emulator. Sign in as lab.tech@wumihealth.dev first, then Start.
  GoRoute(
    path: RouteNames.debugLabRealtimeSpike,
    builder: (context, state) => const LabRealtimeSpikeScreen(),
  ),
  // Plan 06-09 Task 1 realtime subscribe spike — the throwaway pharmacy_inbox_feed
  // postgres_changes diagnostic (own `pharmacy-inbox-spike` topic, never the inbox
  // path) used to confirm the masked feed's realtime wiring + payload shape on the
  // emulator. Sign in as pharmacist@wumihealth.dev first, then Start.
  GoRoute(
    path: RouteNames.debugPharmacyRealtimeSpike,
    builder: (context, state) => const PharmacyRealtimeSpikeScreen(),
  ),
];

/// Auth-only paths reachable WITHOUT a session. An unauthenticated user is only
/// allowed on these; an authenticated active user on one of these is bounced to
/// their role shell.
const Set<String> _authPaths = {
  RouteNames.login,
  RouteNames.register,
  RouteNames.forgotPassword,
  RouteNames.resetPassword,
  RouteNames.verifyEmail,
  // Splash/onboarding is a pre-auth entry surface (UI-SPEC 1.1): an
  // unauthenticated user may see it; an authenticated user is bounced to their
  // role home (it offers Sign-in / Register, irrelevant once signed in).
  RouteNames.splash,
};

/// Role → the path PREFIX that role exclusively owns. Used by [_redirect] case
/// (f) to block cross-role URL access (a doctor cannot reach `/admin/*`). The
/// `lab_*` and `*_admin` roles share a prefix with their sibling, matching the
/// shared shells. Account-shared paths (`/account`, `/security-settings`,
/// `/vault`, `/mfa-challenge`, `/debug`) are deliberately NOT owned by any role.
const Map<String, String> _roleOwnedPrefix = {
  'patient': '/patient',
  'doctor': '/doctor',
  'nurse': '/nurse',
  'lab_technician': '/lab',
  'lab_admin': '/lab',
  'pharmacist': '/pharmacist',
  'clinic_admin': '/admin',
  'hospital_admin': '/admin',
  'super_admin': '/super-admin',
};

/// All role-owned prefixes (the set a user may be "trespassing" on).
const Set<String> _allRolePrefixes = {
  '/patient',
  '/doctor',
  '/nurse',
  '/lab',
  '/pharmacist',
  '/admin',
  '/super-admin',
};

/// Maps a coarse JWT role string to its home route. Delegates to the shared
/// [roleHomePath] (route_names.dart) — the single source of truth reused by the
/// MFA setup success step. Exhaustive over the nine roles of the model (D-42 —
/// nurse seniority is a permission override, not a separate 10th role).
String _roleHome(String role) => roleHomePath(role);

/// The 8 PHI-handling staff roles that MUST enrol TOTP before reaching their
/// shell (D-50). The redirect IS the security gate, so the set is spelled out
/// literally here (NOT just the 4 of an earlier draft — T-01-41) and is
/// grep-verifiable. `patient` is deliberately excluded (MFA optional). An assert
/// pins it to [AppUser.mfaRequiredRoles] (the domain source of truth) so the two
/// can never silently drift.
const Set<String> _mfaRequiredRoles = {
  'doctor',
  'nurse',
  'lab_technician',
  'lab_admin',
  'pharmacist',
  'clinic_admin',
  'hospital_admin',
  'super_admin',
};

/// GoRouter's redirect — evaluated on EVERY navigation incl. deep links
/// (T-01-24 / T-01-33; the live RLS is always the real boundary, D-37).
///
/// This is GoRouter's `redirect` callback (NOT [RouterNotifier], which is only a
/// build seam from Plan 05). Cases:
///   (a) auth state loading            → null (don't bounce mid-resolve);
///   (b) user null on a non-auth path  → /login;
///   (c) status 'pending'              → /awaiting-approval (D-34);
///   (d) D-50 MFA gate (PLACED BEFORE the facility-scope cases — higher
///       priority). For the 8 PHI staff roles whose session is not yet aal2:
///         • no verified TOTP factor → /mfa-setup (mandatory; cannot skip —
///           only /mfa-setup or /mfa-challenge are allowed);
///         • a verified factor exists → /mfa-challenge (pass the challenge);
///       while the factor list is still resolving we do NOT bounce (avoids a
///       flicker); the refresh listenable re-runs this once factors load.
///   (e) authed user on an auth path   → their role home;
///   (f) authed user on a DIFFERENT role's prefix → their role home (a doctor
///       cannot reach /admin/* by manual URL — T-01-33);
///   otherwise                         → null (allow).
///
/// D-41 — Multi-facility staff routing: the JWT primary role determines the
/// shell. A doctor who is also admin at a different hospital routes to
/// doctorHome; cross-facility admin access is gated by RLS (facility_memberships)
/// — no router special-casing needed.
String? _redirect(Ref ref, GoRouterState state) {
  final location = state.matchedLocation;
  final onAuthPath = _authPaths.contains(location);

  // §9 debug backdoor: the kDebugMode-only /debug menu (+ /debug/* sub-routes)
  // must open in ANY auth state — including SIGNED OUT, where the login-screen
  // logo long-press navigates here. Without this, the signed-out bounce (case (b)
  // below: a null user on a non-auth path → /login) sends /debug straight back to
  // /login, so the long-press "does nothing" (founder UAT 2026-06-25). These
  // routes are tree-shaken from release builds, so production routing is unchanged.
  if (kDebugMode && location.startsWith(RouteNames.debugMenu)) return null;

  // DF-35: /reset-password must stay reachable even once verifyOTP(type: recovery)
  // mints a (aal1) recovery session. _userFromSession maps ANY non-null session to a
  // non-null AppUser, so without this carve-out the redirect would fire case (e)
  // (authed-on-auth-path → role home) or case (d) (the MFA gate → /mfa-setup /
  // /mfa-challenge for staff) and bounce the user OFF /reset-password BEFORE
  // updateUser(password) runs — making reset impossible to complete. /reset-password
  // is only reachable from the signed-out forgot-password funnel in Phase 1, so an
  // unconditional always-allow here is safe (the screen signs out the recovery
  // session itself on success / on leave).
  if (location == RouteNames.resetPassword) return null;

  return ref.read(authStateProvider).when(
        // (a) Don't bounce mid-load — keep the user where they are.
        loading: () => null,
        // On an auth error, the safe destination is the login screen.
        error: (_, __) => onAuthPath ? null : RouteNames.login,
        data: (user) {
          // (b) Unauthenticated.
          if (user == null) {
            return onAuthPath ? null : RouteNames.login;
          }

          // (c) Pending staff: read-only holding screen (D-34). A pending
          // doctor or dentist may also send credentials for a solo practice
          // (wave 13, T3/T7): the server refuses anyone who is not a pending
          // practitioner, so these two screens open nothing else.
          if (user.status == 'pending') {
            if (location == RouteNames.practiceOnboarding ||
                location == RouteNames.practiceOnboardingStatus) {
              return null;
            }
            return location == RouteNames.pendingApproval
                ? null
                : RouteNames.pendingApproval;
          }

          // (d) D-50 MFA gate — for the 8 PHI staff roles not yet at aal2.
          // Placed BEFORE the facility-scope cases (e)/(f): MFA is higher
          // priority than role-home routing — a staff user must satisfy MFA
          // before they can reach (or be bounced around) their shell.
          if (_mfaRequiredRoles.contains(user.role) && !user.hasMfaVerified) {
            final factorsAsync = ref.read(mfaFactorsProvider);
            // Hold position while the factor list is (re)loading — INCLUDING the
            // refetch triggered by a user switch (sign-out → sign-in). Riverpod
            // RETAINS the previous value during that refetch, and routing on it is
            // the DF-31 dead-end: a prior staff user's cached factor would send a
            // 0-factor user to /mfa-challenge ("No authenticator is set up",
            // disabled Verify). The refresh listenable re-runs this once the fresh
            // list lands. (`isLoading` also covers the very first load.)
            if (factorsAsync.isLoading) return null;
            final factors = factorsAsync.value;
            if (factors == null) return null; // defensive (error/no-data) — hold.
            if (factors.isEmpty) {
              // No verified factor → mandatory enrollment. The challenge route is
              // a DEAD-END with no factor (no code to verify), so force /mfa-setup
              // and NEVER allow /mfa-challenge here (DF-31 fix, 2026-06-25 — the
              // old code allowed the challenge route as "harmless", which stranded
              // a 0-factor staff user there).
              return location == RouteNames.mfaSetup
                  ? null
                  : RouteNames.mfaSetup;
            }
            // A verified factor exists but the session is still aal1 → challenge.
            return location == RouteNames.mfaChallenge
                ? null
                : RouteNames.mfaChallenge;
          }

          final home = _roleHome(user.role);

          // (e) Active & verified: leave auth pages for the role home.
          if (onAuthPath) return home;

          // (f) Block cross-role URL access: if the user is sitting on a role
          // prefix that is NOT their own, send them to their own home.
          final ownPrefix = _roleOwnedPrefix[user.role];
          for (final prefix in _allRolePrefixes) {
            if (prefix == ownPrefix) continue;
            if (location == prefix || location.startsWith('$prefix/')) {
              return home;
            }
          }

          // (g) Wave 13 first run: a patient whose onboarding branch is not
          // done lands on the welcome step instead of home (replaces the
          // identity soft prompt). Only from home, so every other screen and
          // "Not now" keep working; a failed read never redirects.
          if (user.role == 'patient' && location == RouteNames.patientHome) {
            return firstRunRedirect(
              ref.read(onboardingStateProvider),
              ref.read(welcomeLaterProvider),
            );
          }

          // Otherwise allow the navigation.
          return null;
        },
      );
}

/// Provides the app-wide [GoRouter] as a Riverpod-managed singleton.
///
/// Routes:
///   - Auth/account: /login, /register, /verify-email, /forgot-password,
///     /reset-password, /awaiting-approval, /mfa-setup, /mfa-challenge,
///     /phone-add, /security-settings, /account/security, /vault
///     (MFA setup/challenge + phone-add are REAL as of 01-08; Security/Vault are
///     placeholders until 01-09)
///   - Role shells (StatefulShellRoute): /patient/*, /doctor/*, /nurse/*,
///     /lab/*, /pharmacist/*, /admin/*, /super-admin/*
///   - Debug only: /debug (DebugMenuScreen; absent from release APKs)
///
/// Phase 1: initialLocation is /login; [_redirect] gates every navigation
/// (auth → pending → MFA → role shell, plus cross-role blocking) and a
/// `ValueNotifier` listening to [authStateProvider] AND [mfaFactorsProvider] is
/// wired as `refreshListenable` so auth-state changes AND a resolved/refreshed
/// MFA factor list both re-evaluate the redirect (the D-50 gate reads factors).
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  // Keep RouterNotifier alive (Plan 05 seam; other code documents it). It holds
  // no redirect logic now — the authoritative redirect is [_redirect] below.
  ref.watch(routerProvider.notifier);

  // Refresh GoRouter whenever the auth state changes. This `ref.listen` lives in
  // the provider BODY (which always runs) — NOT in RouterNotifier.build(), which
  // never executes because app_router only watches `.notifier` (watching a
  // Notifier's `.notifier` does not trigger its build()). With the listener here,
  // a sign-in / sign-out re-evaluates `redirect` so the user actually leaves the
  // auth funnel for their role shell (the 01-06 routing-loop fix).
  final refresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (_, __) => refresh.value++);
  // The D-50 gate in [_redirect] reads [mfaFactorsProvider] synchronously; when
  // the factor list resolves (or is invalidated after enroll/challenge), bump
  // the refresh so the redirect re-runs with the fresh factor state — otherwise
  // a staff user could be stranded on /mfa-setup after the list loads.
  ref.listen(mfaFactorsProvider, (_, __) => refresh.value++);
  // Wave 13: the first-run redirect (case (g)) re-runs once the onboarding
  // state or the "Not now" choice lands.
  ref.listen(onboardingStateProvider, (_, __) => refresh.value++);
  ref.listen(welcomeLaterProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: RouteNames.login,
    debugLogDiagnostics: kDebugMode,
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(ref, state),
    routes: [
      ..._authRoutes,
      ..._clinicianRoutes,
      ..._roleShellRoutes,
      if (kDebugMode) ..._debugRoutes,
    ],
  );
}
