import 'appointment_status.dart';
import 'appointment_time_format.dart';

/// One appointment, as the patient's own read path discloses it.
///
/// **Plain-immutable with a defensive `fromJson`, deliberately NOT `@freezed`** —
/// the same call the Phase-5/6 DTOs made (`lib/features/pharmacist/domain/
/// pharmacy_inbox.dart:18-20`): Freezed 3 auto-adds json delegation, which breaks
/// a hand-written `fromJson`. Matching the neighbourhood beats matching the
/// plan's word "freezed" here.
///
/// ## What this carries, and what it honestly cannot
///
/// Every field below is a column the shipped read path actually returns — the
/// patient-self branch of `p_appointments_select` (`…0116:211`) for the list, and
/// `api_get_appointment_detail`'s explicit allow-list (`…0116:493-513`) for the
/// detail.
///
/// **There is no practitioner name, specialty or clinic name, because no shipped
/// read path gives a patient one.** `p_practitioners_select` (`…0047:95`) is
/// self / `staff.view` / bypass and `facilities_select` (`…0010:64`) requires
/// facility membership — a patient satisfies neither — and the detail RPC's
/// projection carries `practitioner_id` / `organization_id` as opaque uuids. So
/// the fields are absent rather than nullable-and-always-null, and the screens
/// render what is real (when · status · purpose · markers) instead of a
/// fabricated or blank name (ENGINEERING.md §2.1). Registered as **DF-111**; the
/// enriched patient-facing read lands with it.
class Appointment {
  const Appointment({
    required this.id,
    required this.patientId,
    required this.organizationId,
    required this.status,
    required this.timezone,
    this.practitionerId,
    this.startTime,
    this.endTime,
    this.description,
    this.isOverbook = false,
    this.overbookReason,
    this.cancellationReason,
    this.previousAppointmentId,
    this.bookedByUid,
    this.bookedBySelf,
    this.desiredDate,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String organizationId;
  final String? practitionerId;

  final AppointmentStatus status;

  /// The INSTANT the appointment starts. Null only for a `waitlist` row, which
  /// carries [desiredDate] and no time at all (D7-17 / LBF-9).
  final DateTime? startTime;
  final DateTime? endTime;

  /// The appointment's own IANA zone (`…0113` / D7-26) — the zone EVERY time on
  /// this row renders in. Never the device's.
  final String timezone;

  /// A short appointment purpose label. `…0037:43-46` states in source that this
  /// is NOT a clinical narrative, which is why it is safe to show on a list row.
  final String? description;

  final bool isOverbook;

  /// The staff-authored justification for an overbook (D7-05).
  ///
  /// **T-07-33: never rendered to a patient.** It is parsed so the staff rail
  /// (07-13/07-14) has it, and the patient surfaces in this plan do not read it.
  final String? overbookReason;

  /// Server-set: `'rescheduled'` when this row was superseded by a move,
  /// otherwise the cancel reason. Never client free text (`…0119:409`).
  final String? cancellationReason;

  /// FHIR R5 `Appointment.previousAppointment` — set on the REPLACEMENT row,
  /// pointing back at the one it moved from (D7-16).
  final String? previousAppointmentId;

  /// The uid that created the row. Differs from the patient's own uid when staff
  /// booked it — the "Booked by clinic staff" line.
  final String? bookedByUid;

  /// DF-136 — did the PATIENT book this themselves? Server-computed.
  ///
  /// Tri-state on purpose: `true` the patient booked it, `false` someone else
  /// did, `null` unknowable (no `booked_by_uid` recorded, or the patient record
  /// has no linked account). The UI must render NOTHING for null — "we don't
  /// know" and "staff booked it" are different statements.
  ///
  /// This cannot be derived on the client, which is the whole reason it exists.
  /// [bookedByUid] is an auth uid and [patientId] is a `patients` row id, and no
  /// payload maps one to the other; comparing [bookedByUid] against the SIGNED-IN
  /// user answers the question only on the patient rail, which is exactly the
  /// inversion DF-135 shipped on the staff rail. `…0126` does the comparison
  /// server-side and returns only the answer — never the patient's own uid.
  final bool? bookedBySelf;

  /// A `waitlist` row's wanted DAY. A calendar date, not an instant.
  final DateTime? desiredDate;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// True when this row was superseded — i.e. a later appointment points at it.
  ///
  /// Cannot be read off this row alone (the pointer lives on the replacement),
  /// so the list resolves it by looking across the set; see
  /// [PatientAppointmentsView.movedToIdFor].
  bool get wasCancelledByReschedule => cancellationReason == 'rescheduled';

  /// Terminal states: nothing about them can change any more.
  bool get isCancelled =>
      status == AppointmentStatus.cancelled || status == AppointmentStatus.noshow;

  /// The D7-18 eligibility the server enforces (`…0119:397`), mirrored so the UI
  /// does not offer an action the RPC will refuse. UI gating is cosmetic — the
  /// DEFINER RPC is the authority.
  bool get isCancellable =>
      status == AppointmentStatus.booked ||
      status == AppointmentStatus.arrived ||
      status == AppointmentStatus.pending;

  /// The D7-16 patient-path eligibility (`…0119` step 5: `booked`/`pending` for a
  /// patient; `arrived` is staff-only, so it is excluded here).
  bool get isReschedulable =>
      status == AppointmentStatus.booked || status == AppointmentStatus.pending;

  /// True while [nowUtc] falls inside the appointment's own window — the pinned
  /// "Happening now" strip (surface 1).
  bool happeningNow(DateTime nowUtc) {
    final start = startTime;
    final end = endTime;
    if (start == null || end == null) return false;
    if (status != AppointmentStatus.booked &&
        status != AppointmentStatus.arrived) {
      return false;
    }
    final now = nowUtc.toUtc();
    return !now.isBefore(start.toUtc()) && now.isBefore(end.toUtc());
  }

  /// Whether this row belongs in the Upcoming rail: not cancelled, and either
  /// still running or still ahead. A `waitlist` row has no time and is upcoming
  /// by definition (it is a standing request).
  bool isUpcoming(DateTime nowUtc) {
    if (isCancelled) return false;
    if (status == AppointmentStatus.waitlist) return true;
    final end = endTime ?? startTime;
    if (end == null) return true;
    return !end.toUtc().isBefore(nowUtc.toUtc());
  }

  /// The day this row groups under, in its OWN zone. Null for a timeless
  /// `waitlist` row.
  DateTime? dayKey() {
    final start = startTime;
    if (start == null) return null;
    return AppointmentTimeFormat.dayKey(start, timezone);
  }

  factory Appointment.fromJson(Map<String, dynamic> json) => Appointment(
        id: json['id'] as String,
        patientId: json['patient_id'] as String? ?? '',
        organizationId: json['organization_id'] as String? ?? '',
        practitionerId: json['practitioner_id'] as String?,
        // A status outside the D7-17 set is a CHECK-constraint violation that
        // should be impossible; `booked` would be a plausible-looking lie, so
        // an unknown value falls to `pending` ("Awaiting confirmation"), the one
        // label that is true of anything the client cannot classify.
        status: AppointmentStatus.tryFromWire(json['status'] as String? ?? '') ??
            AppointmentStatus.pending,
        startTime: _instant(json['start_time']),
        endTime: _instant(json['end_time']),
        timezone: (json['timezone'] as String?)?.trim().isNotEmpty == true
            ? (json['timezone'] as String).trim()
            : AppointmentTimeFormat.fallbackZone,
        description: _text(json['description']),
        isOverbook: json['is_overbook'] == true,
        overbookReason: _text(json['overbook_reason']),
        cancellationReason: _text(json['cancellation_reason']),
        previousAppointmentId: json['previous_appointment_id'] as String?,
        bookedByUid: json['booked_by_uid'] as String?,
        // Absent on every read path except the audited detail RPC (`…0126`), and
        // absent is not false — see [bookedBySelf].
        bookedBySelf: json['booked_by_self'] as bool?,
        desiredDate: _calendarDate(json['desired_date']),
        createdAt: _instant(json['created_at']),
        updatedAt: _instant(json['updated_at']),
      );
}

/// Parses a `timestamptz` into an INSTANT.
///
/// PostgREST emits an offset-bearing ISO string, so `DateTime.parse` already
/// yields the right moment; `.toUtc()` only normalises the representation so
/// every comparison downstream is instant-vs-instant.
DateTime? _instant(dynamic v) {
  if (v is! String) return null;
  final parsed = DateTime.tryParse(v);
  return parsed?.toUtc();
}

/// Parses a `date` column. Kept as a plain local `DateTime(y, m, d)` and never
/// zone-converted — a date is a calendar fact, not an instant (contract § 1).
DateTime? _calendarDate(dynamic v) {
  if (v is! String) return null;
  final parsed = DateTime.tryParse(v);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

String? _text(dynamic v) {
  if (v is! String) return null;
  final trimmed = v.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// The three rails the patient tab filters by (surface 1). "Happening now" is a
/// pinned STRIP, not a fourth filter — D7-29's "current" appointments live above
/// the list, so they are never hidden by the selected rail.
enum PatientAppointmentFilter { upcoming, past, cancelled }

/// One day's worth of rows under a shared header.
class AppointmentDayGroup {
  const AppointmentDayGroup({required this.day, required this.appointments});

  /// `DateTime.utc(y, m, d)` — an identity token. Render it via
  /// [AppointmentTimeFormat.dayHeader] from a row's instant, never by formatting
  /// this value.
  final DateTime? day;

  final List<Appointment> appointments;
}

/// The pure, widget-free partition of a patient's appointment list.
///
/// Lives in the domain (not in the screen and not in the notifier) so the rail
/// rules, the ordering and the Happening-now selection are unit-testable without
/// a widget tree or a Riverpod container — which is what
/// `test/features/appointments/patient_appointments_provider_test.dart` asserts.
class PatientAppointmentsView {
  PatientAppointmentsView({
    required List<Appointment> appointments,
    required this.nowUtc,
  }) : _all = List<Appointment>.unmodifiable(appointments);

  final List<Appointment> _all;
  final DateTime nowUtc;

  List<Appointment> get all => _all;

  /// Upcoming, soonest first. A timeless `waitlist` row sorts last: it has no
  /// time to compete with, and putting it first would push a real appointment
  /// below the fold.
  List<Appointment> get upcoming {
    final rows = _all.where((a) => a.isUpcoming(nowUtc)).toList()
      ..sort(_byStartAscending);
    return List.unmodifiable(rows);
  }

  /// Past, most recent first — the natural reading order for history.
  List<Appointment> get past {
    final rows = _all
        .where((a) => !a.isCancelled && !a.isUpcoming(nowUtc))
        .toList()
      ..sort((a, b) => _byStartAscending(b, a));
    return List.unmodifiable(rows);
  }

  /// Cancelled AND no-show, most recent first. Both mean "this visit did not
  /// happen", which is the question this rail answers; keeping `noshow` out of
  /// Past stops a missed visit from reading as a completed one.
  List<Appointment> get cancelled {
    final rows = _all.where((a) => a.isCancelled).toList()
      ..sort((a, b) => _byStartAscending(b, a));
    return List.unmodifiable(rows);
  }

  List<Appointment> forFilter(PatientAppointmentFilter filter) =>
      switch (filter) {
        PatientAppointmentFilter.upcoming => upcoming,
        PatientAppointmentFilter.past => past,
        PatientAppointmentFilter.cancelled => cancelled,
      };

  /// The single appointment whose window contains [nowUtc], if any.
  Appointment? get happeningNow {
    for (final a in upcoming) {
      if (a.happeningNow(nowUtc)) return a;
    }
    return null;
  }

  /// The id of the appointment that [appointment] was MOVED TO, if this set
  /// contains it.
  ///
  /// `previous_appointment_id` lives on the REPLACEMENT, so the "Moved to" link
  /// on the original can only be resolved by looking across the set — which is
  /// why it is computed here rather than on the row.
  String? movedToIdFor(Appointment appointment) {
    for (final a in _all) {
      if (a.previousAppointmentId == appointment.id) return a.id;
    }
    return null;
  }

  /// [rows] grouped by their own-zone calendar day, preserving the incoming
  /// order. Timeless rows collect under a single `day: null` group at the end.
  static List<AppointmentDayGroup> groupByDay(List<Appointment> rows) {
    final groups = <DateTime, List<Appointment>>{};
    final timeless = <Appointment>[];
    for (final row in rows) {
      final key = row.dayKey();
      if (key == null) {
        timeless.add(row);
      } else {
        groups.putIfAbsent(key, () => <Appointment>[]).add(row);
      }
    }
    return [
      for (final entry in groups.entries)
        AppointmentDayGroup(
          day: entry.key,
          appointments: List.unmodifiable(entry.value),
        ),
      if (timeless.isNotEmpty)
        AppointmentDayGroup(
          day: null,
          appointments: List.unmodifiable(timeless),
        ),
    ];
  }

  List<AppointmentDayGroup> groupedFor(PatientAppointmentFilter filter) =>
      groupByDay(forFilter(filter));
}

/// Sorts by start instant, nulls last (a timeless waitlist row has nothing to
/// compare and must not win the "soonest" slot).
int _byStartAscending(Appointment a, Appointment b) {
  final x = a.startTime;
  final y = b.startTime;
  if (x == null && y == null) return 0;
  if (x == null) return 1;
  if (y == null) return -1;
  return x.compareTo(y);
}
