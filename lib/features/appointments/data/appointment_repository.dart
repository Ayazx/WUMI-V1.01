import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';
import '../domain/appointment.dart';
import '../domain/appointment_reminder.dart';
import '../domain/appointment_time_format.dart';
import '../domain/free_slot.dart';
import '../domain/provider_search.dart';

part 'appointment_repository.g.dart';

/// A non-localized fallback used ONLY if a failure escapes a path whose caller
/// supplied no localized message; every user-initiated action passes one.
const String _fallbackMessage = 'Could not load your appointments.';

/// Why an appointment call failed, for screens that must say something more
/// useful than one generic line.
///
/// [offline] means the request never reached the server — `looksOffline(e)`
/// matched a transport failure. It is deliberately NOT the same as a server
/// refusal: the copywriting contract (07-UI-SPEC, surfaces 1/3/4/10) requires
/// an offline user to be told what still works ("you can see your saved
/// appointments") rather than being handed the same message as a 500.
enum AppointmentErrorKind { offline, generic }

/// A typed failure carrying a user-safe, already-localized message. Mirrors
/// [PharmacyInboxException] / [LabInboxException], and carries [kind] the way
/// [LabOrderException] does so the screen can branch without string-matching.
class AppointmentException implements Exception {
  const AppointmentException(
    this.message, {
    this.kind = AppointmentErrorKind.generic,
  });

  final String message;

  /// What went wrong, for screens that branch on it. Defaults to
  /// [AppointmentErrorKind.generic] so every existing call site is unchanged.
  final AppointmentErrorKind kind;

  bool get isOffline => kind == AppointmentErrorKind.offline;

  @override
  String toString() => 'AppointmentException: $message';
}

/// The outcome of `api_cancel_appointment` (`…0119:345`).
///
/// A refusal is **not** an exception: the RPC RETURNs
/// `{cancelled:false, reason:'not_cancellable'}` when the row has moved on
/// (someone else cancelled it, or the visit already completed). Only an
/// authority/transport failure RAISEs. The caller states what happened either
/// way — never a silent snackbar (T-07-35).
class AppointmentCancelResult {
  const AppointmentCancelResult({
    required this.cancelled,
    this.reason,
    this.status,
  });

  final bool cancelled;

  /// `'not_cancellable'` on a refusal; null on success.
  final String? reason;

  /// The row's status as the server saw it.
  final String? status;

  factory AppointmentCancelResult.fromJson(Map<String, dynamic> json) =>
      AppointmentCancelResult(
        cancelled: json['cancelled'] == true,
        reason: json['reason'] as String?,
        status: json['status'] as String?,
      );
}

/// The outcome of `api_reschedule_appointment` (`…0119:477`).
///
/// Three shapes, and the difference matters:
/// * **success** — [rescheduled] true, [newAppointmentId] set. The original is
///   `cancelled` and the replacement carries `previous_appointment_id`.
/// * **slot_taken** — the race loser. The subtransaction unwound BOTH writes, so
///   **the original is still booked** (LBF-10). [nextFree] carries the advisory
///   alternatives for the D7-13 recovery card.
/// * **any other typed reason** (`not_reschedulable`, `not_bookable`,
///   `bad_duration`, `overbook_staff_only`, …) — nothing was written.
class AppointmentRescheduleResult {
  const AppointmentRescheduleResult({
    required this.rescheduled,
    this.reason,
    this.detail,
    this.newAppointmentId,
    this.previousAppointmentId,
    this.nextFree = const [],
  });

  final bool rescheduled;
  final String? reason;

  /// The `not_bookable` sub-reason, in the SAME vocabulary the booking writer
  /// uses (`day_closed` · `in_the_past` · `bad_duration` · `off_template`).
  /// Parsed so a reschedule refusal can say the same true sentence a booking
  /// refusal says; without it every non-`slot_taken` loss collapsed into one
  /// generic "can't be rescheduled".
  final String? detail;

  /// The REPLACEMENT row's id on success — what the "Moved to" link points at.
  final String? newAppointmentId;
  final String? previousAppointmentId;

  /// `authz.advisory_next_free`'s payload on a `slot_taken` loss. Advisory only:
  /// the EXCLUDE constraint remains the authority (LBF-6).
  final List<Map<String, dynamic>> nextFree;

  /// [nextFree] parsed into the SAME model the free-times list and the booking
  /// loser use, so the D7-13 recovery card renders one shape whether the loss
  /// came from a fresh booking or from a reschedule. The raw list is kept as-is
  /// because 07-11's tests assert against it.
  List<FreeSlot> get nextFreeSlots => FreeSlot.listFrom(nextFree);

  /// True iff this loss left the ORIGINAL appointment untouched — the fact the
  /// recovery card must state out loud ("Your original appointment is still
  /// booked.").
  bool get originalStillBooked => !rescheduled && reason == 'slot_taken';

  factory AppointmentRescheduleResult.fromJson(Map<String, dynamic> json) =>
      AppointmentRescheduleResult(
        rescheduled: json['rescheduled'] == true,
        reason: json['reason'] as String?,
        detail: json['detail'] as String?,
        newAppointmentId:
            json['rescheduled'] == true ? json['id'] as String? : null,
        previousAppointmentId: json['previous_appointment_id'] as String?,
        nextFree: (json['next_free'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList(growable: false),
      );
}

/// The outcome of `api_book_appointment` (`…0117:204`).
///
/// **Every refusal here is a RESULT, never an exception.** `…0117` returns a
/// typed payload for every request-shape problem and RAISEs only for
/// identity/authority — deliberately, because a RAISE aborts the whole PostgREST
/// transaction (the `…0042` lesson). The one that matters most is [slotTaken]:
/// D7-13 specifies a first-class one-tap recovery, so the loser of a race must
/// arrive here as data the recovery card can render, never as an error toast and
/// never as a raw SQLSTATE.
class BookingResult {
  const BookingResult({
    required this.booked,
    this.id,
    this.reason,
    this.detail,
    this.nextFree = const [],
  });

  final bool booked;

  /// The new appointment's id on success.
  final String? id;

  /// `slot_taken` · `not_bookable` · `not_authorized` · `overbook_reason_required`.
  final String? reason;

  /// The `not_bookable` sub-reason (`day_closed` · `bad_duration` ·
  /// `off_template` · `practitioner_not_at_facility`) or `overbook_staff_only`.
  /// Derived server-side from the SAME `authz.resolve_day_rules` the gate uses,
  /// so it can never disagree with the refusal it explains.
  final String? detail;

  /// `authz.advisory_next_free`'s alternatives — projected from the same
  /// derivation as the free-times list, so the recovery card can never offer a
  /// window the RPC would then refuse. Still advisory: nothing is held.
  final List<FreeSlot> nextFree;

  /// The D7-13 race loser: someone committed this exact window first.
  bool get slotTaken => !booked && reason == 'slot_taken';

  factory BookingResult.fromJson(Map<String, dynamic> json) => BookingResult(
        booked: json['booked'] == true,
        id: json['id'] as String?,
        reason: json['reason'] as String?,
        detail: json['detail'] as String?,
        nextFree: FreeSlot.listFrom(json['next_free']),
      );
}

/// The outcome of `api_arrive_appointment` (`…0119:787`).
///
/// The RPC does THREE things in one call (D7-20): flips the appointment to
/// `arrived`, opens **or resumes** the caller's treatment encounter through the
/// `…0069` bootstrap, and stamps `encounters.appointment_id` under the DEFINER
/// marker. So this result carries everything the caller needs to navigate
/// straight into the record without a second audited read — which is exactly
/// what the worklist's own "Start encounter" does with
/// `api_start_treatment_encounter`.
///
/// [resumed] is MEASURED server-side before the bootstrap runs, not inferred,
/// which is what lets the UI say "Resuming {Patient}'s open visit." honestly
/// rather than guessing (DF-57: two arrives yield ONE in-progress encounter).
class AppointmentArriveResult {
  const AppointmentArriveResult({
    required this.arrived,
    this.reason,
    this.status,
    this.encounterId,
    this.correlationId,
    this.resumed = false,
    this.record = const {},
  });

  final bool arrived;

  /// `'not_arrivable'` on a refusal (the row has moved on) — a RESULT, never an
  /// exception. Only identity/authority failures RAISE.
  final String? reason;

  final String? status;

  /// The opened or resumed encounter. Null only on a refusal.
  final String? encounterId;

  /// Ties the bootstrap's single audited READ row.
  final String? correlationId;

  /// True when an in-progress encounter already existed and was RESUMED.
  final bool resumed;

  /// The identity projection the bootstrap read under the fresh grant — the
  /// same payload `api_start_treatment_encounter` returns, so the record screen
  /// renders without a second audited read.
  final Map<String, dynamic> record;

  /// The patient's name as the bootstrap disclosed it, or null when the record
  /// carries none. Used for the "Resuming {Patient}'s open visit." line — and
  /// null is a legitimate answer there, not a blank to paper over: the caller
  /// falls back to the generic wording rather than inventing a name.
  String? get patientName {
    final parts = <String>[
      if (record['given_name'] is String) (record['given_name'] as String).trim(),
      if (record['family_name'] is String)
        (record['family_name'] as String).trim(),
    ].where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(' ');
  }

  factory AppointmentArriveResult.fromJson(Map<String, dynamic> json) =>
      AppointmentArriveResult(
        arrived: json['arrived'] == true,
        reason: json['reason'] as String?,
        status: json['status'] as String?,
        encounterId: json['encounter_id'] as String?,
        correlationId: json['correlation_id'] as String?,
        resumed: json['resumed'] == true,
        record: (json['record'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

/// The outcome of `api_mark_noshow` (`…0119:927`).
///
/// A refusal (`not_noshowable` — the row already moved to a terminal status) is
/// a RESULT, not an exception, so the caller states which one happened.
class AppointmentNoShowResult {
  const AppointmentNoShowResult({
    required this.marked,
    this.reason,
    this.status,
  });

  final bool marked;
  final String? reason;
  final String? status;

  factory AppointmentNoShowResult.fromJson(Map<String, dynamic> json) =>
      AppointmentNoShowResult(
        marked: json['marked'] == true,
        reason: json['reason'] as String?,
        status: json['status'] as String?,
      );
}

/// The outcome of `api_set_reminder_preferences` (`…0121:335`).
///
/// A malformed lead list is a typed RESULT (`{saved:false,
/// reason:'invalid_lead_minutes'}`), not an exception — only identity/authority
/// failures RAISE. The screen states which one happened rather than showing one
/// generic failure for both.
///
/// [leadMinutes] is the **normalised** array the server actually stored
/// (deduplicated, ascending), never the raw parameter. The client adopts it
/// verbatim so what the chips show can never drift from what the reminder tick
/// will fan out over.
class ReminderPreferencesResult {
  const ReminderPreferencesResult({
    required this.saved,
    this.reason,
    this.leadMinutes = const <int>[],
  });

  final bool saved;

  /// `'invalid_lead_minutes'` on a refusal; null on success.
  final String? reason;

  final List<int> leadMinutes;

  factory ReminderPreferencesResult.fromJson(Map<String, dynamic> json) =>
      ReminderPreferencesResult(
        saved: json['saved'] == true,
        reason: json['reason'] as String?,
        leadMinutes: _leadsFrom(json['lead_minutes']),
      );
}

/// Parses a `lead_minutes` payload defensively.
///
/// PostgREST hands an `int[]` back as a JSON array; a stray non-integer would
/// otherwise crash the whole read for a preferences list. Anything unparseable
/// is dropped rather than defaulted, because inventing a lead time would
/// silently schedule a reminder the patient never chose.
List<int> _leadsFrom(dynamic value) {
  if (value is! List) return const <int>[];
  return value
      .map((e) => e is int ? e : int.tryParse('$e'))
      .whereType<int>()
      .toList(growable: false)
    ..sort();
}

/// One practitioner's schedule for a range, as `api_get_provider_schedule`
/// (`…0116:291`) returns it.
///
/// The RPC carries the FACILITY's own IANA zone in the payload, which is the
/// only reason the provider surfaces can render in the facility's clock: no
/// other shipped read path discloses `facilities.timezone` to a client, and the
/// appointment rows' own `timezone` is written FROM the facility at booking
/// time, so the two agree — but the payload's is the authoritative one for the
/// DAY BOUNDARY (D7-27 / `authz.facility_day_start`).
class ProviderScheduleRange {
  const ProviderScheduleRange({
    required this.timezone,
    required this.from,
    required this.to,
    required this.appointments,
  });

  final String timezone;
  final DateTime from;
  final DateTime to;
  final List<Appointment> appointments;

  factory ProviderScheduleRange.fromJson(Map<String, dynamic> json) {
    final zone = (json['timezone'] as String?)?.trim();
    return ProviderScheduleRange(
      timezone: zone == null || zone.isEmpty
          ? AppointmentTimeFormat.fallbackZone
          : zone,
      from: _rangeInstant(json['from']),
      to: _rangeInstant(json['to']),
      appointments: (json['appointments'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((row) => Appointment.fromJson(row.cast<String, dynamic>()))
          .toList(growable: false),
    );
  }
}

DateTime _rangeInstant(dynamic v) =>
    (v is String ? DateTime.tryParse(v)?.toUtc() : null) ??
    DateTime.now().toUtc();

/// The appointment read/write seam. NO business logic, NO Riverpod state.
///
/// ## Why this is `keepAlive` and why the screens call it directly
///
/// Cancel and reschedule are fired from TRANSIENT widgets — a confirm bottom
/// sheet that is popped before the RPC settles. Calling an autoDispose
/// notifier's method from there is the DF-56/DF-63 disposed-`Ref` foot-gun
/// (ledger **M-012**): the `Ref` is already gone, so the call silently never
/// runs or its success is discarded. Both write paths therefore route through
/// THIS keepAlive repository, exactly as the pharmacy inline-Accept does
/// (T-06-24), and the list provider is invalidated afterwards.
///
/// ## Two read paths, deliberately different
///
/// * [listMine] is a **direct `.select()`** on `public.appointments`, riding the
///   patient-self branch of `p_appointments_select` (`…0116:217`). There is no
///   patient list RPC, and routing a list through the audited detail RPC would
///   write one `authz.audit_log` READ row per row rendered.
/// * [detail] is `api_get_appointment_detail`, which IS audited — opening one
///   appointment is a record access and belongs in the patient's own access
///   history (`…0116:472`).
class AppointmentRepository {
  const AppointmentRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The columns the patient list renders. An explicit allow-list rather than
  /// `select()`: it keeps `overbook_reason` — a STAFF accountability field
  /// (T-07-33) — out of the patient's payload entirely, so it cannot be shown by
  /// accident, and it means a future column is not auto-published to this
  /// screen.
  static const String _listColumns = 'id, patient_id, practitioner_id, '
      'organization_id, status, start_time, end_time, timezone, description, '
      'is_overbook, cancellation_reason, previous_appointment_id, '
      'booked_by_uid, desired_date, created_at, updated_at';

  /// Every appointment the caller may see as a patient, soonest-first.
  ///
  /// RLS does the scoping — this query deliberately carries **no** `patient_id`
  /// filter, because a client-supplied scope on a clinical read is the IDOR
  /// shape. The policy admits exactly the caller's own rows.
  Future<List<Appointment>> listMine({String? errorMessage}) async {
    try {
      final rows = await _supabase
          .from('appointments')
          .select(_listColumns)
          .order('start_time', ascending: true, nullsFirst: false);
      return rows
          .map((row) => Appointment.fromJson(row))
          .toList(growable: false);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// The AUDITED single-appointment open (`api_get_appointment_detail`).
  ///
  /// The RPC raises the same `not_authorized` for an absent row and an
  /// unauthorized one — deliberately no existence oracle (`…0116:423`) — so the
  /// caller shows one honest "couldn't open this" state for both.
  Future<Appointment> detail(String id, {String? errorMessage}) async {
    try {
      final result = await _supabase.rpc(
        'api_get_appointment_detail',
        params: {'p_id': id},
      ) as Map<String, dynamic>;
      final row = result['appointment'];
      if (row is! Map) {
        throw AppointmentException(errorMessage ?? _fallbackMessage);
      }
      return Appointment.fromJson(row.cast<String, dynamic>());
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (e is AppointmentException) rethrow;
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// WHO and WHERE for [appointmentIds] (`api_get_appointment_labels`, `…0122`
  /// — DF-111).
  ///
  /// Returns an id-keyed map. An id the caller may not see is **absent** rather
  /// than present-with-nulls (no existence oracle), so a missing key is a normal
  /// outcome and the caller renders the row without a name — exactly as 07-11
  /// shipped it — instead of treating it as a failure.
  ///
  /// Bounded at 200 ids server-side; over that it RAISEs rather than silently
  /// truncating, and the caller chunks rather than sending a long list.
  Future<Map<String, AppointmentLabel>> labels(
    List<String> appointmentIds, {
    String? errorMessage,
  }) async {
    if (appointmentIds.isEmpty) return const {};
    try {
      final out = <String, AppointmentLabel>{};
      // Chunked at the server's own cap. A 201st id must never turn the whole
      // list name-less because of a limit the patient cannot see.
      for (var i = 0; i < appointmentIds.length; i += 200) {
        final chunk = appointmentIds.sublist(
          i,
          i + 200 > appointmentIds.length ? appointmentIds.length : i + 200,
        );
        final result = await _supabase.rpc<dynamic>(
          'api_get_appointment_labels',
          params: {'p_appointment_ids': chunk},
        );
        out.addAll(AppointmentLabel.mapFrom(result));
      }
      return out;
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// WHOSE appointment each of [appointmentIds] is
  /// (`api_get_appointment_patient_labels`, `…0123` — DF-114).
  ///
  /// **A STAFF read, and an AUDITED one.** Unlike [labels] — whose four strings
  /// are the same directory labels `api_search_providers` already gives any
  /// signed-in user — a patient's name is PHI, so every call that discloses one
  /// writes an `authz.audit_log` READ row. That has two consequences the callers
  /// must respect: it is **one audit row per call**, so a screen batches the
  /// whole day into ONE request rather than asking per row; and it must not be
  /// called from a patient surface, where the server returns an empty map
  /// anyway (the RPC has no patient limb at all).
  ///
  /// Returns an id-keyed map of display names. An id the caller may not label is
  /// **absent** rather than present-with-null — the same no-existence-oracle
  /// stance [labels] takes — so a missing key is a normal outcome and the row
  /// renders without a name, exactly as 07-13 shipped it.
  Future<Map<String, String>> patientLabels(
    List<String> appointmentIds, {
    String? errorMessage,
  }) async {
    if (appointmentIds.isEmpty) return const {};
    try {
      final out = <String, String>{};
      // Chunked at the server's own 200-id cap, which RAISEs rather than
      // truncating: a 201st id must never turn the whole day name-less.
      for (var i = 0; i < appointmentIds.length; i += 200) {
        final chunk = appointmentIds.sublist(
          i,
          i + 200 > appointmentIds.length ? appointmentIds.length : i + 200,
        );
        final result = await _supabase.rpc<dynamic>(
          'api_get_appointment_patient_labels',
          params: {'p_appointment_ids': chunk},
        );
        if (result is Map) {
          for (final entry in result.entries) {
            final value = entry.value;
            if (value is! Map) continue;
            final label = value['patient_label'];
            // A blank name is stored server-side as NULL rather than a
            // placeholder, so there is nothing to render and nothing to invent.
            if (label is String && label.isNotEmpty) {
              out[entry.key.toString()] = label;
            }
          }
        }
      }
      return out;
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Books a new appointment (`api_book_appointment`, D7-06 — confirming books
  /// immediately as `booked`, with no staff approval step).
  ///
  /// [patientId] is the SUBJECT, which is the caller themselves or an active
  /// dependent chosen in the "Booking for…" selector; the RPC re-checks the proxy
  /// relationship server-side (T-07-38), so the selector is convenience and never
  /// authority.
  ///
  /// [isOverbook] / [overbookReason] are the D7-05 STAFF force-overbook pair,
  /// wired by 07-14. They are `false` / null on every patient call and the
  /// patient rail never sets them: `…0117:303` refuses a non-staff caller with
  /// `overbook_staff_only`, and `…0117:319` refuses a blank reason with
  /// `overbook_reason_required`, so the UI gate (Confirm disabled until a coded
  /// reason is chosen) is convenience over an enforced server rule and never
  /// the authority.
  ///
  /// [overbookReason] carries the CODED token first, then the optional note —
  /// see `OverbookDecision.wireValue`. The column is what the audit row records.
  Future<BookingResult> book({
    required String patientId,
    required String practitionerId,
    required String organizationId,
    required DateTime start,
    required DateTime end,
    String? description,
    bool isOverbook = false,
    String? overbookReason,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_book_appointment',
        params: {
          'p_patient_id': patientId,
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_start_time': start.toUtc().toIso8601String(),
          'p_end_time': end.toUtc().toIso8601String(),
          'p_description': description,
          'p_is_overbook': isOverbook,
          'p_overbook_reason': overbookReason,
        },
      ) as Map<String, dynamic>;
      return BookingResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Cancels an appointment (`api_cancel_appointment`, D7-18 — allowed at any
  /// time, no cut-off; the freed window re-enters the bookable pool immediately).
  ///
  /// [reason] is optional and server-normalised; the patient rail sends none, so
  /// the row records the server's own `'cancelled'` literal rather than client
  /// free text.
  Future<AppointmentCancelResult> cancel(
    String appointmentId, {
    String? reason,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_cancel_appointment',
        params: {'p_appointment_id': appointmentId, 'p_reason': reason},
      ) as Map<String, dynamic>;
      return AppointmentCancelResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Moves an appointment to a new window (`api_reschedule_appointment`, D7-16).
  ///
  /// The server cancels the original and inserts the LINKED replacement inside
  /// ONE subtransaction, so a `23P01` loss unwinds both and leaves the original
  /// `booked`. The client must never emulate that as cancel-then-book: doing so
  /// is precisely how a patient loses their slot.
  ///
  /// [isOverbook] / [overbookReason] exist because the RPC takes them; a PATIENT
  /// passing `isOverbook` is REFUSED server-side (`overbook_staff_only`), and the
  /// patient rail never sets it. They are wired for the staff rail (07-14).
  Future<AppointmentRescheduleResult> reschedule({
    required String appointmentId,
    required DateTime newStart,
    required DateTime newEnd,
    bool isOverbook = false,
    String? overbookReason,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_reschedule_appointment',
        params: {
          'p_appointment_id': appointmentId,
          'p_new_start': newStart.toUtc().toIso8601String(),
          'p_new_end': newEnd.toUtc().toIso8601String(),
          'p_is_overbook': isOverbook,
          'p_overbook_reason': overbookReason,
        },
      ) as Map<String, dynamic>;
      return AppointmentRescheduleResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  // ── Reminder preferences (07-15 / D7-23) ──────────────────────────────────

  /// The caller's own reminder lead times, in minutes before the start INSTANT.
  ///
  /// A direct `.select()` rather than an RPC: `authenticated` holds SELECT on
  /// `public.reminder_preferences` and `p_reminder_preferences_select`
  /// (`…0121:312`) admits exactly the caller's own row, so there is nothing for
  /// an RPC to add — and reading a non-PHI integer array is not a record access
  /// worth an audit row.
  ///
  /// **An absent row is not an error and not "off".** The table's own column
  /// default is `ARRAY[1440, 180]` (`…0121:190`), so an account that has never
  /// opened this screen is reminded at 24 hours and 3 hours — and the server
  /// tick already behaves that way. Returning [kDefaultReminderLeads] here is
  /// what keeps the two halves of D7-39 agreeing about "unset"; returning an
  /// empty list would show a patient "reminders off" while the server was
  /// cheerfully sending them.
  Future<List<int>> reminderLeadMinutes({String? errorMessage}) async {
    try {
      final row = await _supabase
          .from('reminder_preferences')
          .select('lead_minutes')
          .maybeSingle();
      if (row == null) return kDefaultReminderLeads;
      return _leadsFrom(row['lead_minutes']);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Sets the caller's reminder lead times (`api_set_reminder_preferences`).
  ///
  /// The ONLY client write path: `reminder_preferences` holds no INSERT/UPDATE
  /// grant for `authenticated` at all (`…0121:323`), so this is not a
  /// convenience wrapper — it is the door.
  ///
  /// An **empty** list is legitimate and means "reminders off" (`…0121:173`
  /// states it in the CHECK's own comment). It is passed through untouched.
  Future<ReminderPreferencesResult> setReminderLeadMinutes(
    List<int> leadMinutes, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_set_reminder_preferences',
        params: {'p_leads': leadMinutes},
      ) as Map<String, dynamic>;
      return ReminderPreferencesResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  // ── The PROVIDER side (07-13) ──────────────────────────────────────────────

  /// The AUDITED provider schedule for a range (`api_get_provider_schedule`).
  ///
  /// [from]/[to] are optional: omitting BOTH lets the server default to the
  /// FACILITY-local day through `authz.facility_day_start` (D7-27), which is the
  /// only correct answer for "today" — the client does not know the facility's
  /// zone before it has seen a payload, and computing the boundary from the
  /// device's midnight is the exact `…0072` defect this phase exists downstream
  /// of. Every OTHER day is therefore derived from the zone the FIRST response
  /// reported, never from `DateTime.now()`'s local date.
  ///
  /// The server caps the span at 62 days and refuses `to <= from`; both raise,
  /// so they arrive here as an [AppointmentException] rather than as an empty
  /// day that would read as "nothing booked".
  Future<ProviderScheduleRange> providerSchedule({
    required String practitionerId,
    required String organizationId,
    DateTime? from,
    DateTime? to,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_get_provider_schedule',
        params: {
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_from': from?.toUtc().toIso8601String(),
          'p_to': to?.toUtc().toIso8601String(),
        },
      ) as Map<String, dynamic>;
      return ProviderScheduleRange.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Marks the patient arrived AND opens/resumes the encounter
  /// (`api_arrive_appointment`, D7-20).
  ///
  /// **One call, not two.** The RPC is what stamps `encounters.appointment_id`
  /// under the transaction-local DEFINER marker; a client that flipped the
  /// status and then called `api_start_treatment_encounter` separately would
  /// produce an UNLINKED encounter, and the finalize→`fulfilled` trigger would
  /// never close the appointment. STAFF ONLY — a non-staff caller RAISEs.
  Future<AppointmentArriveResult> arrive(
    String appointmentId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_arrive_appointment',
        params: {'p_appointment_id': appointmentId},
      ) as Map<String, dynamic>;
      return AppointmentArriveResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Records non-attendance (`api_mark_noshow`, D7-19) — staff, manual, always.
  ///
  /// There is deliberately **no automated sweep**, so no surface may imply one
  /// will happen. `noshow` sits OUTSIDE the `…0114` EXCLUDE predicate (which
  /// covers only `booked`/`arrived`/`fulfilled`) and outside `…0115`'s `taken`
  /// anti-join, so the window really does return to the bookable pool — the
  /// confirmation copy states that rather than leaving it ambiguous.
  Future<AppointmentNoShowResult> markNoShow(
    String appointmentId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_mark_noshow',
        params: {'p_appointment_id': appointmentId},
      ) as Map<String, dynamic>;
      return AppointmentNoShowResult.fromJson(result);
    } on PostgrestException {
      throw AppointmentException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AppointmentException(errorMessage ?? _fallbackMessage,
            kind: AppointmentErrorKind.offline);
      }
      rethrow;
    }
  }
}

/// keepAlive — see the class doc: this is the surface a transient confirm sheet
/// calls into, so it must outlive the sheet (M-012).
@Riverpod(keepAlive: true)
AppointmentRepository appointmentRepository(Ref ref) =>
    AppointmentRepository(ref.watch(supabaseClientProvider));
