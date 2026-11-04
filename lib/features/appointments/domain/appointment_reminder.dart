/// The PURE half of the device reminder (D7-39b): which reminders exist, WHEN
/// each one fires, what it says, and what its notification id is.
///
/// Deliberately free of `flutter_local_notifications`, of Riverpod and of any
/// platform channel, so every rule below is provable in a plain `flutter test`.
/// `lib/core/notifications/notification_service.dart` is the half that talks to
/// the plugin; it consumes [PlannedReminder]s and knows nothing about
/// appointments beyond what this file hands it.
///
/// ## Whose clock? — the question this file exists to answer correctly
///
/// A lead time is subtracted from an **INSTANT**, never from a wall time and
/// never from a formatted string. "24 hours before" is the same real-world
/// moment in every zone on earth, so [PlannedReminder.fireInstantUtc] is pure
/// instant arithmetic and carries **no** zone. This is the same reading 07-10
/// applied server-side (`…0121`'s "Whose clock?" header) and it is the reading
/// that keeps the two halves of D7-39 from disagreeing.
///
/// The appointment's IANA zone is load-bearing for exactly two other things:
///
/// 1. **The `TZDateTime` handed to `zonedSchedule`** — the same instant, but
///    expressed in the appointment's own zone (07-RESEARCH Code Example 8).
///    [PlannedReminder.fireAtZoned] builds it, which is why the zone travels on
///    the plan rather than being re-derived by the plugin layer.
/// 2. **The clock reading inside the body** — the body says the CLINIC's time,
///    with the zone suffix when the phone is somewhere else, because a reminder
///    that fires at the right moment and then names the wrong hour is still a
///    patient standing outside a closed clinic.
///
/// ## D7-24 — the body names a TIME and nothing else
///
/// No provider name, no specialty, no facility, no patient name, and **not the
/// appointment's own `description`** either (it is a free-text purpose label —
/// "Follow-up, chest pain" is exactly the kind of string that must never reach
/// a locked screen). The payload is the appointment id, so the tap deep-links
/// behind auth. Asserted by `test/features/appointments/notification_text_test.dart`,
/// which also proves its own needle can go RED (M-025).
library;

import 'package:timezone/timezone.dart' as tz;

import '../../../l10n/app_localizations.dart';
import 'appointment.dart';
import 'appointment_status.dart';
import 'appointment_time_format.dart';

/// The lead times surface 9 offers, longest first — 1 week · 2 days · 24 hours
/// · 3 hours · 1 hour, as minutes.
///
/// The server accepts anything from 5 minutes to 14 days
/// (`authz.reminder_leads_valid`, `…0121:150`), so this list is the UI's
/// offering rather than the domain's limit. [reminderLeadSweepSpace] is what
/// makes a lead that is no longer offered still cancellable.
const List<int> kReminderLeadChoices = <int>[10080, 2880, 1440, 180, 60];

/// D7-23's defaults: 24 hours and 3 hours. Mirrors
/// `public.reminder_preferences.lead_minutes DEFAULT ARRAY[1440, 180]`
/// (`…0121:190`) — the client must agree with the server about "unset", or a
/// patient who never opens this screen gets a different device reminder from
/// their server one.
const List<int> kDefaultReminderLeads = <int>[1440, 180];

/// The lead space a CANCEL must sweep for one appointment.
///
/// Cancelling an appointment has to kill every reminder that could exist for
/// it, including ones scheduled under a lead the patient has since turned off —
/// so it is the offered choices UNION whatever the account currently holds,
/// never just the current selection.
List<int> reminderLeadSweepSpace(Iterable<int> currentLeads) =>
    <int>{...kReminderLeadChoices, ...currentLeads}.toList(growable: false);

/// A **run-stable** 31-bit notification id for `(appointmentId, leadMinutes)`.
///
/// ## Why this is hand-rolled instead of `Object.hash`
///
/// The deterministic id is the entire mechanism that makes a re-sync REPLACE
/// rather than duplicate, and it has to hold across a **cold restart** — the
/// re-sync's whole job is to reconcile with alarms the OS is already holding
/// from a previous process. Dart's `Object.hash` cannot do that: its seed is
/// process-scoped, so the same arguments give a different answer in every run.
/// **Measured, not assumed** — three separate `dart run` processes over the
/// same `(uuid, 1440)` pair:
///
/// ```
/// Object.hash  ->  162767985   299364559   357983666     (a different id per run)
/// String.hashCode -> 504743817   504743817   504743817   (content-derived, stable)
/// ```
///
/// So an `Object.hash` id would have duplicated every pending reminder on every
/// app restart while looking perfectly deterministic in a single-process test.
/// FNV-1a over the same bytes is stable by construction and is anchored by a
/// cross-process literal in the test.
///
/// Masked to 31 bits because an Android notification id is a Java `int`; a
/// negative or 64-bit value would be truncated by the platform channel.
int reminderNotificationId(String appointmentId, int leadMinutes) {
  // FNV-1a, 32-bit. Chosen for being trivially re-derivable by hand rather than
  // for cryptographic properties — this is an id, not a token.
  const int offsetBasis = 0x811c9dc5;
  const int prime = 0x01000193;
  const int mask32 = 0xffffffff;

  var hash = offsetBasis;
  for (final unit in '$appointmentId#$leadMinutes'.codeUnits) {
    hash = (hash ^ (unit & 0xff)) & mask32;
    hash = (hash * prime) & mask32;
  }
  // Drop the sign bit: Android ids are signed 32-bit and a negative id is legal
  // but needlessly confusing in `adb shell dumpsys notification` output.
  return hash & 0x7fffffff;
}

/// One device reminder, fully resolved: when it fires, what it says, and under
/// which id.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.appointmentId,
    required this.leadMinutes,
    required this.fireInstantUtc,
    required this.zone,
    required this.title,
    required this.body,
  });

  /// [reminderNotificationId] for this `(appointmentId, leadMinutes)` pair.
  final int id;

  /// The payload handed to the plugin — the appointment id and nothing else
  /// (UI-SPEC 16b), so the tap deep-links to the detail BEHIND auth.
  final String appointmentId;

  final int leadMinutes;

  /// The INSTANT the alert fires: `startInstant - leadMinutes`. Zone-free by
  /// construction — see the library doc.
  final DateTime fireInstantUtc;

  /// The APPOINTMENT's IANA zone, carried so the plugin layer can express
  /// [fireInstantUtc] as a `TZDateTime` without re-deriving it.
  final String zone;

  final String title;
  final String body;

  /// [fireInstantUtc] expressed in the appointment's own zone — the exact
  /// argument `zonedSchedule` takes.
  ///
  /// The same instant either way; the zone decides only how it is written down.
  tz.TZDateTime get fireAtZoned =>
      AppointmentTimeFormat.inZone(fireInstantUtc, zone);

  /// The payload string. Split from [appointmentId] only so the plugin layer
  /// reads as what it is.
  String get payload => appointmentId;

  @override
  String toString() =>
      'PlannedReminder(id: $id, appt: $appointmentId, lead: $leadMinutes, '
      'fires: ${fireInstantUtc.toIso8601String()})';
}

/// Composes the plan. Pure, static, and the ONLY producer of device reminder
/// strings.
abstract final class ReminderPlanner {
  /// Every reminder that should currently be pending on this device.
  ///
  /// [nowUtc] is required rather than read from the clock so the whole planner
  /// is deterministic in a test. [deviceUtcOffset] is likewise injectable: it
  /// decides whether the body carries a zone suffix, and a test that could only
  /// exercise the branch its own machine happens to be in would be proving
  /// nothing (07-11's two-zone lesson, applied to the copy).
  ///
  /// Filtering rules, each with a reason:
  /// * **Only `booked`.** Not "not cancelled" — `booked`, exactly. That is not a
  ///   preference: it is the predicate the SERVER half already ships
  ///   (`public.reminders_tick`, `…0121`: `WHERE a.status = 'booked'`), read
  ///   from the migration rather than assumed. The two halves of D7-39 have to
  ///   agree about which appointments produce a reminder, or a patient gets an
  ///   inbox row with no alert or an alert with no row. It also drops
  ///   `fulfilled` and `pending` on their own merits: a completed visit needs no
  ///   reminder, and a staff PROPOSAL the patient has not accepted is not yet
  ///   something they "have".
  /// * A `waitlist` row has **no start time**, so there is nothing to be early
  ///   for.
  /// * A fire instant that has already passed is dropped. The OS cannot hold an
  ///   alarm for the past; scheduling one either fires immediately (an alert
  ///   about an appointment that started yesterday) or is silently discarded.
  ///   Note the appointment itself may still be UPCOMING when its 24-hour lead
  ///   has passed — that is a normal state, not an error.
  static List<PlannedReminder> plan({
    required List<Appointment> appointments,
    required List<int> leadMinutes,
    required DateTime nowUtc,
    required AppLocalizations l10n,
    Duration? deviceUtcOffset,
  }) {
    final now = nowUtc.toUtc();
    final leads = <int>{...leadMinutes}.toList(growable: false)..sort();
    final out = <PlannedReminder>[];
    final seen = <int>{};

    for (final appointment in appointments) {
      if (appointment.status != AppointmentStatus.booked) continue;
      final start = appointment.startTime?.toUtc();
      if (start == null) continue;
      if (!appointment.isUpcoming(now)) continue;

      for (final lead in leads) {
        final fire = start.subtract(Duration(minutes: lead));
        if (!fire.isAfter(now)) continue;

        final id = reminderNotificationId(appointment.id, lead);
        // A duplicate id can only mean a duplicate (appointment, lead) pair,
        // which the server already de-duplicates — but the plan is what the
        // sweep compares against, so it must be a SET or the sweep's arithmetic
        // stops meaning anything.
        if (!seen.add(id)) continue;

        out.add(
          PlannedReminder(
            id: id,
            appointmentId: appointment.id,
            leadMinutes: lead,
            fireInstantUtc: fire,
            zone: appointment.timezone,
            title: composeTitle(l10n),
            body: composeBody(
              l10n,
              startInstantUtc: start,
              zone: appointment.timezone,
              leadMinutes: lead,
              deviceUtcOffset: deviceUtcOffset,
            ),
          ),
        );
      }
    }
    return out;
  }

  /// "Appointment reminder" — one literal for every lead (UI-SPEC 16b).
  static String composeTitle(AppLocalizations l10n) =>
      l10n.reminderNotificationTitle;

  /// The body, in one of four shapes (UI-SPEC 16b).
  ///
  /// The shape is decided on the **appointment-zone calendar date** of the fire
  /// instant versus the appointment, never on a device-local date difference —
  /// the same rule `AppointmentTimeFormat.dayHeader` follows, so the reminder
  /// and the row it is about can never disagree about which day "tomorrow" is.
  ///
  /// A lead of an hour or less drops the clock reading entirely ("in 1 hour"):
  /// at that range the relative form is what the patient actually needs, and it
  /// sidesteps the cross-zone question rather than answering it.
  static String composeBody(
    AppLocalizations l10n, {
    required DateTime startInstantUtc,
    required String? zone,
    required int leadMinutes,
    Duration? deviceUtcOffset,
  }) {
    if (leadMinutes <= 60) {
      return leadMinutes % 60 == 0
          ? l10n.reminderNotificationBodyInHours(leadMinutes ~/ 60)
          : l10n.reminderNotificationBodyInMinutes(leadMinutes);
    }

    final time = _timeWithZoneSuffix(
      l10n,
      startInstantUtc: startInstantUtc,
      zone: zone,
      deviceUtcOffset: deviceUtcOffset,
    );

    final fire = startInstantUtc.subtract(Duration(minutes: leadMinutes));
    final appointmentDay = AppointmentTimeFormat.dayKey(startInstantUtc, zone);
    final fireDay = AppointmentTimeFormat.dayKey(fire, zone);
    final daysAhead = appointmentDay.difference(fireDay).inDays;

    return switch (daysAhead) {
      0 => l10n.reminderNotificationBodyToday(time),
      1 => l10n.reminderNotificationBodyTomorrow(time),
      _ => l10n.reminderNotificationBodyOnDay(
          AppointmentTimeFormat.weekdayDate(startInstantUtc, zone),
          time,
        ),
    };
  }

  /// `9:00 AM`, or `9:00 AM PKT` when the phone is on a different clock.
  ///
  /// The suffix rides on the TIME rather than on the sentence so every body
  /// shape inherits it from one place — and so the cross-zone row of UI-SPEC
  /// 16b ("…tomorrow at 9:00 AM PKT.") is produced by composition rather than
  /// by a fifth hand-written string.
  static String _timeWithZoneSuffix(
    AppLocalizations l10n, {
    required DateTime startInstantUtc,
    required String? zone,
    Duration? deviceUtcOffset,
  }) {
    final time = AppointmentTimeFormat.time(startInstantUtc, zone);
    final differs = AppointmentTimeFormat.deviceRendersDifferently(
      startInstantUtc,
      zone,
      deviceUtcOffset: deviceUtcOffset,
    );
    if (!differs) return time;
    return l10n.appointmentTimeWithZone(
      time,
      AppointmentTimeFormat.zoneAbbreviation(startInstantUtc, zone),
    );
  }
}
