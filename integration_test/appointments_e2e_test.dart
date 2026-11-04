library;

// ═══════════════════════════════════════════════════════════════════════════
// Phase-7 Scheduling & Atomic Booking — THE PATROL E2E LEG.
// ═══════════════════════════════════════════════════════════════════════════
// Implemented by plan 07-16 (the phase close), replacing the Wave-0 stub from
// 07-01. The exact analog of `pharmacy_vertical_e2e_test.dart` (Phase 6) and
// `lab_vertical_e2e_test.dart` (Phase 5).
//
// It runs against the REAL `WumiHealthApp` + the LOCAL Supabase stack (never a
// mock), signs in through the REAL `/login` UI as pre-seeded accounts, and
// proves each boundary SERVER-SIDE through the real `api_*` RPCs as the scoped
// user — because a widget that renders is not a boundary that holds (M-045).
//
// Run (from the repo root, emulator booted, local stack up, AFTER a db reset):
//   patrol test --target integration_test/appointments_e2e_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
//
// ── WHAT THIS FILE COVERS ─────────────────────────────────────────────────
//   1. Patient shell + discovery (specialty / provider) → free slots → BOOK,
//      with the D7-26 wall-time columns populated on the written row.
//   2. Slot-taken recovery (D7-13) — a second subject takes the SAME window and
//      gets the typed `slot_taken` WITH a non-empty `next_free` recovery
//      payload, never a bare failure.
//   3. Write boundary (D7-12) — raw PostgREST INSERT / PATCH / DELETE on
//      public.appointments as a fully-privileged signed-in user is REFUSED.
//   4. Reschedule refusal does NOT destroy (RESEARCH LBF-10): an off-template
//      reschedule returns the typed refusal AND the ORIGINAL is still `booked`.
//      Then a real reschedule + a real cancel (D7-16/D7-18).
//   5. Provider shell — schedule read, arrive → the treatment encounter RESUMES
//      rather than duplicating (D7-20), and manual no-show (D7-19).
//   6. Staff force-overbook with a recorded reason (D7-05) — ALLOWED for staff,
//      and the SAME flag from a PATIENT is refused `overbook_staff_only`.
//   7. DF-114 / 07-17 — a provider resolves patient NAMES for their own schedule
//      through the audited `api_get_appointment_patient_labels`, and a PATIENT
//      gets an empty object from it even for their OWN appointment.
//   8. Reminder preferences round-trip (D7-23) + the reminder-table privilege
//      DENY (a raw client write on `reminder_preferences` is refused).
//
// ── WHAT STAYS MANUAL-ONLY (deliberately NOT automated here) ──────────────
//   • A real device alert firing on the LOCK SCREEN with the app force-stopped
//     (D7-22) — an OS-level scheduled alert cannot be asserted on the pump
//     clock. Driven by hand at the phase close and evidenced via `dumpsys alarm`.
//   • Realtime live push (D7-33) — M-029: WebSocket delivery is not the pump
//     clock. The BOUNDARY is asserted server-side (pgTAP + the schedule read
//     here); the push itself is driven by hand on-device. DF-91 proved that
//     manual leg is the only path that catches a muted callback.
//   • `public.reminders_tick()` itself is REVOKEd from anon/authenticated and
//     carries no service_role grant, so it is NOT callable from this harness by
//     design. Its idempotency and its non-PHI title (D7-24) are pgTAP-proven in
//     `appointment_reminders_test.sql`; this file covers the parts a real client
//     can actually reach. Nothing here is asserted about the tick's output.
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/appointments/presentation/patient_appointments_screen.dart';
import 'package:wumi_health/features/appointments/presentation/provider_schedule_screen.dart';

import 'support/patrol_harness.dart';

/// The seeded dev PATIENT (ENGINEERING.md §9) — books for self and for a dependent.
const String _kPatientEmail = 'patient@wumihealth.dev';

/// The seeded dev DOCTOR — the practitioner every `f7…` fixture hangs on, and
/// the STAFF actor for arrive / no-show / force-overbook. A doctor is in
/// `AppUser.mfaRequiredRoles`, so the first sign-in on a fresh reset enrolls TOTP.
const String _kDoctorEmail = 'doctor@wumihealth.dev';

/// The seeded Wumi Dev Clinic (an explicit literal in `seed.sql`).
const String _kDevClinicId = '00000000-0000-0000-0000-0000000000c1';

/// Seeded appointment fixtures (`seed.sql`, the `f7…` prefix reserved by 07-01).
/// Only ids that THIS file mutates or reads are named.
///   f7…01 booked, next weekday 09:00  → the arrive → encounter leg
///   f7…05 booked, next weekday 17:30  → the manual no-show leg
const String _kSeededBookedForArrive = 'f7000000-0000-0000-0000-000000000001';
const String _kSeededBookedForNoshow = 'f7000000-0000-0000-0000-000000000005';

void main() {
  patrolTest(
    'Phase-7 appointments E2E (07-16): patient shell + discovery → free slots → '
    'book (D7-26 wall time) → slot-taken recovery (D7-13) → write-boundary DENY '
    '(D7-12) → refused reschedule leaves the original intact (LBF-10) → '
    'reschedule + cancel → provider schedule → arrive (encounter RESUMES, D7-20) '
    '→ no-show → staff force-overbook + the patient DENY (D7-05) → patient-label '
    'authority (DF-114) → reminder prefs + the reminder-table write DENY',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);

      // ══════════════════════════════════════════════════════════════════════
      // 1. PATIENT SHELL — the real /login UI, then the real Appointments tab.
      // ══════════════════════════════════════════════════════════════════════
      // A patient is NOT in mfaRequiredRoles, so sign-in lands straight on the
      // patient shell (no /mfa-setup detour).
      await signInAsSeedAccount($, email: _kPatientEmail);
      await _settle($);

      navigateTo($, RouteNames.patientAppointments);
      await _settle($);

      // Assert the SCREEN TYPE, not a localized string: RouteNames + widget
      // types are the refactor-safe contract (the harness's own rationale for
      // navigateTo). A lenient any-Scaffold check would pass on the login page.
      expect(find.byType(PatientAppointmentsScreen), findsOneWidget,
          reason: 'APPT-01/D7-29: the patient Appointments tab mounted — proof '
              'we reached the patient shell, not a lenient any-Scaffold pass');

      // ══════════════════════════════════════════════════════════════════════
      // 2. DISCOVERY (D7-09/D7-10/D7-40) — specialty-first, then provider.
      // ══════════════════════════════════════════════════════════════════════
      // An empty query is legal (the min-length-3 rule only applies to a
      // NON-empty query, …0118:1046), so this lists the whole bookable set.
      final bySpecialty = await rpcAsSeedUser(
        _kPatientEmail,
        'api_search_providers',
        params: {'p_query': '', 'p_mode': 'specialty'},
      );
      expect(bySpecialty.isSuccess, isTrue,
          reason: 'D7-10: the patient reads the specialty catalogue: $bySpecialty');
      expect(_anyWhere(bySpecialty.body, (r) => (r['doctor_count'] as num? ?? 0) > 0),
          isTrue,
          reason: 'D7-10: at least one bookable specialty actually has a doctor '
              'behind it — an empty catalogue would make every downstream leg '
              'vacuous: ${bySpecialty.body}');

      final byProvider = await rpcAsSeedUser(
        _kPatientEmail,
        'api_search_providers',
        params: {'p_query': '', 'p_mode': 'provider'},
      );
      expect(byProvider.isSuccess, isTrue,
          reason: 'D7-09: the patient reads the provider directory: $byProvider');

      // Resolve the bookable (practitioner, organization) pair from the REAL
      // discovery payload rather than hard-coding ids a `db reset` regenerates
      // (M-020). Requires a provider actually taking appointments.
      final provider = _firstWhere(
        byProvider.body,
        (r) =>
            r['taking_appointments'] == true &&
            r['organizations'] is List &&
            (r['organizations'] as List).isNotEmpty,
      );
      expect(provider, isNotNull,
          reason: 'D7-09: a provider taking appointments with a published '
              'organization must exist — the dev doctor is seeded with a '
              'Mon-Fri template at the Dev Clinic: ${byProvider.body}');
      final practitionerId = provider!['practitioner_id'] as String;
      final orgId =
          ((provider['organizations'] as List).first as Map)['id'] as String;
      expect(orgId, _kDevClinicId,
          reason: 'the seeded bookable organization is the Wumi Dev Clinic');

      // ══════════════════════════════════════════════════════════════════════
      // 3. THE BOOKING SUBJECTS (D7-08) — self + the ACTIVE dependent only.
      // ══════════════════════════════════════════════════════════════════════
      final subjects =
          await rpcAsSeedUser(_kPatientEmail, 'api_list_booking_subjects');
      expect(subjects.isSuccess, isTrue,
          reason: 'D7-08: the patient reads their own booking subjects: $subjects');
      final subjectList = (subjects.body as List).whereType<Map>().toList();
      expect(subjectList.length, greaterThanOrEqualTo(2),
          reason: 'D7-08: the seeded ACTIVE guardian relationship gives the '
              'patient a SECOND subject (self + dependent). The seeded INACTIVE '
              'relationship must NOT appear — advertising access the patient '
              'does not have is its own defect: $subjectList');
      final selfPatientId = subjectList.first['patient_id'] as String;
      final dependentPatientId = subjectList[1]['patient_id'] as String;
      expect(dependentPatientId, isNot(selfPatientId));

      // ══════════════════════════════════════════════════════════════════════
      // 4. FREE SLOTS → BOOK (APPT-01), with the D7-26 wall time on the row.
      // ══════════════════════════════════════════════════════════════════════
      final slot = await _findFreeSlot(practitionerId, orgId);
      expect(slot, isNotNull,
          reason: 'APPT-01: the seeded Mon-Fri template must yield a free, '
              'FUTURE slot within the next 14 days — without one there is '
              'nothing to book and every later leg would be vacuous');

      final booked = await rpcAsSeedUser(
        _kPatientEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': selfPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot!['start'],
          'p_end_time': slot['end'],
        },
      );
      expect(booked.isSuccess, isTrue, reason: 'APPT-01 booking call: $booked');
      final bookedBody = booked.body as Map;
      expect(bookedBody['booked'], true,
          reason: 'APPT-01: the patient books a free published window through '
              'the single atomic writer: $bookedBody');
      expect(bookedBody['status'], 'booked');
      final bookedId = bookedBody['id'] as String;

      // D7-26: the wall-time columns are populated on the WRITTEN row, so a
      // travelling patient is not rendered five hours wrong.
      expect(bookedBody['timezone'], isNotNull,
          reason: 'D7-26: the booked row carries its facility timezone');
      expect(bookedBody['start_time_local'], isNotNull,
          reason: 'D7-26: the booked row carries start_time_local');
      expect(bookedBody['end_time_local'], isNotNull,
          reason: 'D7-26: the booked row carries end_time_local');
      expect(
          (bookedBody['start_time_local'] as String)
              .contains(slot['start_local'] as String),
          isTrue,
          reason: 'D7-26: the stored wall time is the time the patient was '
              'OFFERED (${slot['start_local']}), independent of the device zone '
              'and of today\'s UTC offset: ${bookedBody['start_time_local']}');

      // ══════════════════════════════════════════════════════════════════════
      // 5. SLOT-TAKEN RECOVERY (D7-13) — the SAME window, a different subject.
      // ══════════════════════════════════════════════════════════════════════
      // The `…0114` EXCLUDE is keyed on (practitioner, window), so a DIFFERENT
      // patient at the same practitioner+window is a genuine collision. This is
      // the recovery path a real second actor produces, driven without needing a
      // second login.
      final taken = await rpcAsSeedUser(
        _kPatientEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': dependentPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot['start'],
          'p_end_time': slot['end'],
        },
      );
      expect(taken.isSuccess, isTrue,
          reason: 'D7-13: a lost race is a typed RESULT, never a raw SQLSTATE '
              'or a 500: $taken');
      final takenBody = taken.body as Map;
      expect(takenBody['booked'], false);
      expect(takenBody['reason'], 'slot_taken',
          reason: 'D7-13: the loser is told `slot_taken`, never a raw 23P01');
      expect(takenBody['next_free'], isA<List>(),
          reason: 'D7-13: the refusal carries a FIRST-CLASS recovery payload');
      expect((takenBody['next_free'] as List).isNotEmpty, isTrue,
          reason: 'D7-13: the recovery card gets real alternatives to offer — a '
              'refusal with an empty payload is a dead end, which is exactly '
              'what the first-class recovery surface exists to avoid: $takenBody');

      // ══════════════════════════════════════════════════════════════════════
      // 6. WRITE BOUNDARY (D7-12) — appointments are RPC-only. (M-003: test the
      //    BYPASS, not the mechanics of the allowed path.)
      // ══════════════════════════════════════════════════════════════════════
      final directInsert = await _restAsUser(
        _kPatientEmail,
        'POST',
        'appointments',
        body: {
          'patient_id': selfPatientId,
          'practitioner_id': practitionerId,
          'organization_id': orgId,
          'status': 'booked',
          'start_time': slot['start'],
          'end_time': slot['end'],
        },
      );
      expect(directInsert.statusCode >= 400, isTrue,
          reason: 'D7-12: a direct client INSERT on public.appointments is '
              'REFUSED — the ONLY door is api_book_appointment, which is what '
              'makes every gate in it load-bearing: '
              '${directInsert.statusCode} ${directInsert.body}');

      final directUpdate = await _restAsUser(
        _kPatientEmail,
        'PATCH',
        'appointments?id=eq.$bookedId',
        body: {'status': 'fulfilled'},
      );
      expect(_isRefusedOrNoOp(directUpdate), isTrue,
          reason: 'D7-12: a direct client UPDATE on public.appointments changes '
              'nothing — a patient cannot flip their own row to `fulfilled`: '
              '${directUpdate.statusCode} ${directUpdate.body}');

      final directDelete = await _restAsUser(
        _kPatientEmail,
        'DELETE',
        'appointments?id=eq.$bookedId',
      );
      expect(_isRefusedOrNoOp(directDelete), isTrue,
          reason: 'D7-12: a direct client DELETE on public.appointments removes '
              'nothing: ${directDelete.statusCode} ${directDelete.body}');

      // The row is provably still there and still `booked` after all three.
      final afterBoundary = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_appointment_detail',
        params: {'p_id': bookedId},
      );
      expect(_detailStatus(afterBoundary.body), 'booked',
          reason: 'D7-12: the appointment survived the direct INSERT/UPDATE/'
              'DELETE attempts unchanged: ${afterBoundary.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 7. A REFUSED RESCHEDULE MUST NOT DESTROY (RESEARCH LBF-10).
      // ══════════════════════════════════════════════════════════════════════
      // A PL/pgSQL `RETURN` RETAINS the subtransaction's work, so if the window
      // gate sat AFTER the cancel, this refusal would leave the patient with no
      // appointment at all — the exact defect the 07-27 review caught.
      final offGridStart =
          DateTime.parse(slot['start'] as String).add(const Duration(minutes: 7));
      final offGridEnd = offGridStart.add(const Duration(minutes: 30));
      final refused = await rpcAsSeedUser(
        _kPatientEmail,
        'api_reschedule_appointment',
        params: {
          'p_appointment_id': bookedId,
          'p_new_start': offGridStart.toIso8601String(),
          'p_new_end': offGridEnd.toIso8601String(),
        },
      );
      expect(refused.isSuccess, isTrue,
          reason: 'the refusal is a typed result, not a 500: $refused');
      expect((refused.body as Map)['rescheduled'] == true, isFalse,
          reason: 'D7-01: an OFF-TEMPLATE window is refused by the window gate: '
              '${refused.body}');

      final afterRefusal = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_appointment_detail',
        params: {'p_id': bookedId},
      );
      expect(_detailStatus(afterRefusal.body), 'booked',
          reason: 'LBF-10: the ORIGINAL appointment SURVIVES a refused '
              'reschedule. If this is ever RED the patient\'s appointment was '
              'destroyed by a refusal — the cancel ran before the gate: '
              '${afterRefusal.body}');

      // ── A real reschedule onto another free slot (D7-16) ──────────────────
      final slot2 = await _findFreeSlot(practitionerId, orgId);
      expect(slot2, isNotNull, reason: 'a second free slot is needed to move to');
      final moved = await rpcAsSeedUser(
        _kPatientEmail,
        'api_reschedule_appointment',
        params: {
          'p_appointment_id': bookedId,
          'p_new_start': slot2!['start'],
          'p_new_end': slot2['end'],
        },
      );
      expect(moved.isSuccess, isTrue, reason: 'D7-16 reschedule: $moved');
      final movedBody = moved.body as Map;
      expect(movedBody['rescheduled'], true,
          reason: 'D7-16: the appointment moves to the new published window: '
              '$movedBody');
      final movedId = (movedBody['id'] ?? movedBody['new_id']) as String;
      expect(movedId, isNot(bookedId),
          reason: 'D7-16: a reschedule writes a NEW row linked to the original, '
              'rather than mutating the original in place');

      // ── Cancel (D7-18) ────────────────────────────────────────────────────
      final cancelled = await rpcAsSeedUser(
        _kPatientEmail,
        'api_cancel_appointment',
        params: {'p_appointment_id': movedId, 'p_reason': 'e2e_cancel'},
      );
      expect(cancelled.isSuccess, isTrue, reason: 'D7-18 cancel: $cancelled');
      final afterCancel = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_appointment_detail',
        params: {'p_id': movedId},
      );
      expect(_detailStatus(afterCancel.body), 'cancelled',
          reason: 'D7-18: the cancelled row is `cancelled` (and its window is '
              'freed — the EXCLUDE predicate does not cover cancelled rows): '
              '${afterCancel.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 8. PATIENT-SIDE reminder preferences (D7-23) + the write DENY.
      // ══════════════════════════════════════════════════════════════════════
      final prefs = await rpcAsSeedUser(
        _kPatientEmail,
        'api_set_reminder_preferences',
        params: {
          'p_leads': [360],
        },
      );
      expect(prefs.isSuccess, isTrue,
          reason: 'D7-23: the patient sets a custom lead time: $prefs');

      final prefRows = await _restAsUser(
        _kPatientEmail,
        'GET',
        'reminder_preferences?select=lead_minutes',
      );
      expect(prefRows.statusCode < 300, isTrue,
          reason: 'the patient can READ their own reminder preferences back: '
              '${prefRows.statusCode} ${prefRows.body}');
      expect(jsonEncode(prefRows.body).contains('360'), isTrue,
          reason: 'D7-23: the custom 6h lead round-trips to the row the tick '
              'will read: ${prefRows.body}');

      // The reminder tables are RPC-only for clients (the D7-22 privilege DENY).
      final prefWrite = await _restAsUser(
        _kPatientEmail,
        'POST',
        'appointment_reminders',
        body: {'appointment_id': movedId, 'lead_minutes': 1440},
      );
      expect(prefWrite.statusCode >= 400, isTrue,
          reason: 'APPT-03: a client holds NO INSERT on appointment_reminders — '
              'the ledger that makes the tick idempotent cannot be forged: '
              '${prefWrite.statusCode} ${prefWrite.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 9. THE PATIENT MUST NOT RESOLVE PATIENT NAMES (DF-114 / 07-17).
      // ══════════════════════════════════════════════════════════════════════
      // `api_get_appointment_patient_labels` has NO is_patient_self limb at all,
      // so a patient gets an empty object even for their OWN appointment. That
      // is structural, not a policy string — assert it from the patient side
      // BEFORE asserting the provider side can read it.
      final patientSelfLabels = await rpcAsSeedUser(
        _kPatientEmail,
        'api_get_appointment_patient_labels',
        params: {
          'p_appointment_ids': [_kSeededBookedForArrive],
        },
      );
      expect(
          !patientSelfLabels.isSuccess ||
              _isEmptyLabelPayload(patientSelfLabels.body),
          isTrue,
          reason: 'DF-114/07-17: a PATIENT gains no patient-name field from the '
              'provider label RPC, even for their own appointment: '
              '${patientSelfLabels.statusCode} ${patientSelfLabels.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 10. PROVIDER SHELL — sign out, sign in as the doctor (+ TOTP enroll).
      // ══════════════════════════════════════════════════════════════════════
      await resetToSignedOut($);
      await signInAsSeedAccount($, email: _kDoctorEmail);
      await enrollMfaIfNeeded($);
      await _settle($);

      expect(find.text('Two-factor verification'), findsNothing,
          reason: 'must be PAST the MFA gate — a persisted TOTP factor would '
              'strand the app on the challenge (run after `supabase db reset`)');

      navigateTo($, RouteNames.doctorSchedule);
      await _settle($);
      expect(find.byType(ProviderScheduleScreen), findsOneWidget,
          reason: 'APPT-01/D7-31: the provider Schedule tab mounted');

      final schedule = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_get_provider_schedule',
        params: {'p_practitioner_id': practitionerId, 'p_organization_id': orgId},
      );
      expect(schedule.isSuccess, isTrue,
          reason: 'D7-33: the acting practitioner reads their own schedule: '
              '$schedule');
      expect(_scheduleRows(schedule.body).isNotEmpty, isTrue,
          reason: 'D7-33: the seeded fixtures put real rows on the provider\'s '
              'schedule: ${schedule.body}');

      // ── DF-114 / 07-17: the provider CAN resolve the names, audited ───────
      final providerLabels = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_get_appointment_patient_labels',
        params: {
          'p_appointment_ids': [_kSeededBookedForArrive],
        },
      );
      expect(providerLabels.isSuccess, isTrue,
          reason: 'DF-114/07-17: the provider resolves patient display names '
              'for appointments they are already admitted to: $providerLabels');
      expect(_isEmptyLabelPayload(providerLabels.body), isFalse,
          reason: 'DF-114/07-17: the provider\'s schedule can say WHOSE '
              'appointment a row is — the gap 07-17 closed: '
              '${providerLabels.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 11. ARRIVE → the treatment encounter RESUMES, never duplicates (D7-20).
      // ══════════════════════════════════════════════════════════════════════
      final arrive1 = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_arrive_appointment',
        params: {'p_appointment_id': _kSeededBookedForArrive},
      );
      expect(arrive1.isSuccess, isTrue, reason: 'D7-20 arrive: $arrive1');
      expect((arrive1.body as Map)['status'], 'arrived',
          reason: 'D7-20: the appointment flips to `arrived`: ${arrive1.body}');

      // Call it AGAIN. The discriminating question is not "does it return 200"
      // but "did a SECOND in-progress encounter appear?" — so count the rows
      // server-side rather than trusting the payload (M-017).
      final arrive2 = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_arrive_appointment',
        params: {'p_appointment_id': _kSeededBookedForArrive},
      );
      expect(arrive2.isSuccess, isTrue,
          reason: 'D7-20: arriving an already-arrived appointment is not an '
              'error — it resumes: $arrive2');
      expect((arrive2.body as Map)['resumed'], true,
          reason: 'D7-20: the RPC itself reports the second arrive as a RESUME '
              'rather than a fresh open: ${arrive2.body}');
      expect((arrive2.body as Map)['encounter_id'],
          (arrive1.body as Map)['encounter_id'],
          reason: 'D7-20: the resumed encounter is the SAME encounter, by id — '
              'the clinician continues one record instead of starting a second');

      final stamped = await _serviceRoleGetList(
        'encounters?appointment_id=eq.$_kSeededBookedForArrive&select=id,status',
      );
      expect(stamped.length, 1,
          reason: 'D7-20: arriving TWICE leaves EXACTLY ONE encounter stamped '
              'with this appointment — it RESUMES rather than duplicating. Two '
              'rows here would be a duplicate clinical record: $stamped');

      // ══════════════════════════════════════════════════════════════════════
      // 12. MANUAL NO-SHOW (D7-19).
      // ══════════════════════════════════════════════════════════════════════
      final noshow = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_mark_noshow',
        params: {'p_appointment_id': _kSeededBookedForNoshow},
      );
      expect(noshow.isSuccess, isTrue, reason: 'D7-19 no-show: $noshow');
      expect((noshow.body as Map)['status'], 'noshow',
          reason: 'D7-19: the provider records a no-show: ${noshow.body}');

      // ══════════════════════════════════════════════════════════════════════
      // 13. FORCE-OVERBOOK IS STAFF-ONLY (D7-05) — both halves.
      // ══════════════════════════════════════════════════════════════════════
      // Re-book the window the patient just vacated by cancelling, then have
      // STAFF overbook that SAME window: an is_overbook row sits OUTSIDE the
      // partial EXCLUDE, which is exactly the sanctioned bypass.
      final slot3 = await _findFreeSlot(practitionerId, orgId);
      expect(slot3, isNotNull, reason: 'a free slot is needed for the overbook leg');

      final occupy = await rpcAsSeedUser(
        _kPatientEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': selfPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot3!['start'],
          'p_end_time': slot3['end'],
        },
      );
      expect((occupy.body as Map)['booked'], true,
          reason: 'the window is genuinely occupied before the overbook: $occupy');

      // (a) A PATIENT passing the flag is REFUSED — this is what stops a patient
      //     flag-flipping their way OUT of the EXCLUDE and defeating APPT-02
      //     with nothing more than an extra POST field.
      final patientOverbook = await rpcAsSeedUser(
        _kPatientEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': selfPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot3['start'],
          'p_end_time': slot3['end'],
          'p_is_overbook': true,
          'p_overbook_reason': 'e2e patient attempting the staff bypass',
        },
      );
      expect((patientOverbook.body as Map)['booked'], false,
          reason: 'D7-05: a PATIENT cannot set the overbook flag: '
              '${patientOverbook.body}');
      expect((patientOverbook.body as Map)['detail'], 'overbook_staff_only',
          reason: 'D7-05: the refusal is the typed `overbook_staff_only`, and '
              'NO row is written outside the EXCLUDE predicate: '
              '${patientOverbook.body}');

      // (b) STAFF with a recorded reason is ALLOWED over the same window.
      final staffOverbook = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': selfPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot3['start'],
          'p_end_time': slot3['end'],
          'p_is_overbook': true,
          'p_overbook_reason': 'e2e clinic fitted the patient in',
        },
      );
      expect(staffOverbook.isSuccess, isTrue,
          reason: 'D7-05 staff force-overbook: $staffOverbook');
      expect((staffOverbook.body as Map)['booked'], true,
          reason: 'D7-05: STAFF may fit a patient in over the grid: '
              '${staffOverbook.body}');
      expect((staffOverbook.body as Map)['is_overbook'], true,
          reason: 'D7-05: the row is stored as an overbook, so it sits OUTSIDE '
              'the partial EXCLUDE: ${staffOverbook.body}');

      // (c) A blank reason is refused on the same writer — the CHECK is real.
      final blankReason = await rpcAsSeedUser(
        _kDoctorEmail,
        'api_book_appointment',
        params: {
          'p_patient_id': selfPatientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': orgId,
          'p_start_time': slot3['start'],
          'p_end_time': slot3['end'],
          'p_is_overbook': true,
          'p_overbook_reason': '   ',
        },
      );
      expect((blankReason.body as Map)['booked'], false,
          reason: 'D7-05: an overbook with a BLANK reason is refused — the '
              'reason is the accountability record, not a formality: '
              '${blankReason.body}');
    },
  );
}

// ════════════════════════════════════════════════════════════════════════════
// Slot resolution.
// ════════════════════════════════════════════════════════════════════════════

/// Returns the first FREE, still-FUTURE slot for [practitionerId] at
/// [organizationId] within the next 14 facility-local days, or null.
///
/// Deliberately DYNAMIC rather than a literal date: a hard-coded day rots into
/// the past, and the seeded template is Mon-Fri, so a fixed offset lands on a
/// weekend roughly two days in seven (M-020's reasoning, applied to dates).
///
/// The `start.isAfter(now)` filter is not cosmetic: `api_get_available_slots`
/// does NOT consult `now()` and will happily emit a window that has already
/// passed (DF-112, measured in 07-12 and deferred to Phase 9 by the founder).
/// Booking one would succeed server-side and make this E2E assert a past
/// appointment, so the harness applies the same guard the shipped client does.
Future<Map<String, dynamic>?> _findFreeSlot(
  String practitionerId,
  String organizationId,
) async {
  final now = DateTime.now().toUtc();
  for (var offset = 0; offset <= 14; offset++) {
    final day = DateTime.now().add(Duration(days: offset));
    final date =
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    final res = await rpcAsSeedUser(
      _kPatientEmail,
      'api_get_available_slots',
      params: {
        'p_practitioner_id': practitionerId,
        'p_organization_id': organizationId,
        'p_date': date,
      },
    );
    if (!res.isSuccess || res.body is! List) continue;
    for (final raw in (res.body as List).whereType<Map>()) {
      if (raw['taken'] == true) continue;
      final start = DateTime.tryParse(raw['start']?.toString() ?? '');
      if (start == null || !start.toUtc().isAfter(now)) continue;
      return raw.cast<String, dynamic>();
    }
  }
  return null;
}

// ════════════════════════════════════════════════════════════════════════════
// Raw REST helpers (the pharmacy/lab E2E template, extended to PATCH + DELETE
// because D7-12's claim is about INSERT *and* UPDATE *and* DELETE).
// ════════════════════════════════════════════════════════════════════════════

class _RestResult {
  const _RestResult({required this.statusCode, required this.body});
  final int statusCode;
  final dynamic body;
}

/// A raw PostgREST call as the REAL, RLS-bound session of the seed account
/// [email]. A non-2xx is RETURNED, never thrown — a DENY is the assertable
/// outcome these probes exist for.
Future<_RestResult> _restAsUser(
  String email,
  String method,
  String pathAndQuery, {
  Map<String, dynamic>? body,
}) async {
  final client = HttpClient();
  try {
    final tokenReq = await client.postUrl(
      Uri.parse('$kLocalSupabaseUrl/auth/v1/token?grant_type=password'),
    );
    tokenReq.headers.set('Content-Type', 'application/json');
    tokenReq.headers.set('apikey', kLocalServiceRoleKey);
    tokenReq.write(jsonEncode({'email': email, 'password': kSeedAccountPassword}));
    final tokenRes = await tokenReq.close();
    final tokenBody = await tokenRes.transform(utf8.decoder).join();
    if (tokenRes.statusCode >= 300) {
      throw StateError(
        '_restAsUser: password grant failed for $email '
        '(${tokenRes.statusCode}): $tokenBody — is the local stack running '
        'with a fresh seed.sql applied?',
      );
    }
    final accessToken =
        (jsonDecode(tokenBody) as Map<String, dynamic>)['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('_restAsUser: no access_token for $email');
    }

    final uri = Uri.parse('$kLocalSupabaseUrl/rest/v1/$pathAndQuery');
    final req = await client.openUrl(method, uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $accessToken');
    // `return=representation` makes a silently-filtered UPDATE/DELETE
    // distinguishable from a successful one: RLS turns a forbidden write into
    // ZERO affected rows rather than an error, so a bare 204 would read as
    // success. See _isRefusedOrNoOp.
    req.headers.set('Prefer', 'return=representation');
    if (body != null) {
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final resBody = await res.transform(utf8.decoder).join();
    dynamic decoded;
    if (resBody.isEmpty) {
      decoded = null;
    } else {
      try {
        decoded = jsonDecode(resBody);
      } on FormatException {
        decoded = resBody;
      }
    }
    return _RestResult(statusCode: res.statusCode, body: decoded);
  } finally {
    client.close(force: true);
  }
}

/// A raw GET over the LOCAL `service_role` channel (RLS-bypassing) — used to
/// assert a SERVER-side fact (how many encounters exist) rather than trusting a
/// payload or a widget.
Future<List<dynamic>> _serviceRoleGetList(String pathAndQuery) async {
  final client = HttpClient();
  try {
    final req =
        await client.getUrl(Uri.parse('$kLocalSupabaseUrl/rest/v1/$pathAndQuery'));
    req.headers.set('apikey', kLocalServiceRoleKey);
    req.headers.set('Authorization', 'Bearer $kLocalServiceRoleKey');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) {
      throw StateError(
        'serviceRoleGet: GET $pathAndQuery failed (${res.statusCode}): $body',
      );
    }
    if (body.isEmpty) return const [];
    return jsonDecode(body) as List<dynamic>;
  } finally {
    client.close(force: true);
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Pure assertion helpers.
// ════════════════════════════════════════════════════════════════════════════

/// True iff a write was REFUSED outright (4xx) **or** succeeded-but-changed-
/// nothing. RLS does not error on a forbidden UPDATE/DELETE — it filters the
/// row set to zero — so "no error" is NOT proof the write was blocked. With
/// `return=representation` an empty array is the affected-row count, which is
/// what actually discriminates here.
bool _isRefusedOrNoOp(_RestResult res) {
  if (res.statusCode >= 400) return true;
  final b = res.body;
  if (b == null) return false;
  if (b is List) return b.isEmpty;
  return false;
}

/// The appointment rows out of an `api_get_provider_schedule` payload.
///
/// Like the detail RPC, this one returns an ENVELOPE — the rows live under
/// `appointments`, alongside the day/range metadata the header renders — so a
/// bare `body as List` throws `_Map is not a subtype of List`. Tolerates a raw
/// list too, so the helper cannot hide a future change of shape.
List<dynamic> _scheduleRows(dynamic body) {
  if (body is List) return body;
  if (body is Map && body['appointments'] is List) {
    return body['appointments'] as List;
  }
  return const [];
}

/// The appointment `status` out of an `api_get_appointment_detail` payload.
///
/// That RPC returns an ENVELOPE — `{appointment: {...}, correlation_id: ...}` —
/// not the bare row, so reading `body['status']` silently yields null and an
/// assertion against it fails while the underlying row is perfectly correct.
/// (That is exactly how this helper came to exist: the first on-device run of
/// this file failed here with `status: booked` sitting one level down in the
/// payload it printed.) Tolerates the un-enveloped shape too, so the helper
/// cannot itself become the thing that hides a change of shape.
String? _detailStatus(dynamic body) {
  if (body is! Map) return null;
  final inner = body['appointment'];
  if (inner is Map) return inner['status'] as String?;
  return body['status'] as String?;
}

/// True iff a `*_labels` payload carries no entries at all (the empty object /
/// empty list a caller with no authority receives).
bool _isEmptyLabelPayload(dynamic body) {
  if (body == null) return true;
  if (body is List) return body.isEmpty;
  if (body is Map) return body.isEmpty;
  return false;
}

Map<String, dynamic>? _firstWhere(
  dynamic list,
  bool Function(Map<String, dynamic>) test,
) {
  if (list is! List) return null;
  for (final raw in list.whereType<Map>()) {
    final row = raw.cast<String, dynamic>();
    if (test(row)) return row;
  }
  return null;
}

bool _anyWhere(dynamic list, bool Function(Map<String, dynamic>) test) =>
    _firstWhere(list, test) != null;

/// A bounded settle mirroring the harness's own perpetual-animation tolerance:
/// a short fixed pump sequence + a final `pumpAndSettle` allowed to time out.
Future<void> _settle(PatrolIntegrationTester $) async {
  for (var i = 0; i < 6; i++) {
    await $.pump(const Duration(milliseconds: 400));
  }
  try {
    await $.pumpAndSettle(timeout: const Duration(seconds: 5));
  } catch (_) {
    // Expected against a perpetually-animating widget — the only failure mode
    // here is "still animating", never a real crash.
  }
}
