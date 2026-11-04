// ═══════════════════════════════════════════════════════════════════════════
// Phase-7 — D7-24, the CLIENT half of the non-PHI reminder rule (plan 07-15).
// ═══════════════════════════════════════════════════════════════════════════
// The Wave-0 skip gate this file shipped behind (plan 07-01) is GONE, and its
// brief is answered row by row below.
//
// ── WHY THIS FILE IS SEPARATE FROM THE SERVER ASSERTION ────────────────────
// D7-24 ("the alert names no provider, no specialty, no facility") governs TWO
// INDEPENDENTLY-FAILING surfaces:
//
//   • the SERVER `notifications.title` written by the pg_cron tick — asserted in
//     `supabase/tests/appointment_reminders_test.sql` rows 12-13 (plan 07-10,
//     mutation-proven by its M5); and
//   • the DART-COMPOSED strings this app hands to `flutter_local_notifications`
//     `zonedSchedule` on the patient's own device (this plan, D7-39b).
//
// The device half never passes through the server, so proving the server title
// is clean says NOTHING about what shows on the lock screen. One clean layer is
// not a boundary.
//
// ── M-029 ──────────────────────────────────────────────────────────────────
// Nothing here asserts that an alert actually FIRES at the computed moment.
// A `flutter_test` pump clock is not an Android alarm manager. What IS asserted
// is the composed STRING and the computed fire INSTANT; whether the OS rings is
// a MANUAL-ONLY leg and belongs to 07-16.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_reminder.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/l10n/app_localizations.dart';
import 'package:wumi_health/l10n/app_localizations_en.dart';

/// The PHI needles.
///
/// Every one is DISTINCTIVE on purpose (the "Efavirenz never renders" idiom from
/// the 06-09 mask test): a leak cannot hide inside a word the copy would use
/// anyway. "Zaklinski" is not a substring of anything in the reminder register,
/// and neither is "Marigold" or "Interventional Cardiology".
const String kProviderNeedle = 'Zaklinski';
const String kSpecialtyNeedle = 'Interventional Cardiology';
const String kFacilityNeedle = 'Marigold Diagnostic Centre';
const String kPatientNeedle = 'Bushra Iqbal';

/// The purpose label the fixture actually carries.
///
/// This is the strongest needle in the set, because it is a REAL field on the
/// row the composer is handed — `appointments.description`. It is free text a
/// clinic types, so it is exactly the string that would leak if the body were
/// ever "helpfully" enriched. Every needle above is inside it.
const String kLeakyDescription =
    'Follow-up with Dr $kProviderNeedle ($kSpecialtyNeedle) '
    'at $kFacilityNeedle for $kPatientNeedle';

const List<String> kAllNeedles = <String>[
  kProviderNeedle,
  kSpecialtyNeedle,
  kFacilityNeedle,
  kPatientNeedle,
  kLeakyDescription,
];

/// Which needles [text] leaks. Returns a LIST rather than a bool so a failure
/// names what leaked instead of only that something did.
List<String> leaksIn(String text) => kAllNeedles
    .where((needle) => text.toLowerCase().contains(needle.toLowerCase()))
    .toList(growable: false);

/// `Asia/Karachi` is UTC+5 and never observes DST; `America/New_York` is UTC-4
/// in July. Nine hours apart, so no machine on earth can satisfy both
/// expectations by accident (the 07-11 two-zone contract, reused).
const String kKarachi = 'Asia/Karachi';
const String kNewYork = 'America/New_York';

/// Device UTC offsets, injected so BOTH branches of the cross-zone rule are
/// provable on any machine. A test that could only exercise the branch its own
/// runner happens to fall in would be proving nothing.
const Duration kOnKarachiTime = Duration(hours: 5);
const Duration kOnNewYorkTime = Duration(hours: -4);

Appointment fixture({
  String id = 'appt-42',
  required DateTime startUtc,
  String zone = kKarachi,
  AppointmentStatus status = AppointmentStatus.booked,
  String? description = kLeakyDescription,
}) =>
    Appointment(
      id: id,
      patientId: 'p1',
      organizationId: 'o1',
      practitionerId: 'pr1',
      status: status,
      timezone: zone,
      startTime: startUtc,
      endTime: startUtc.add(const Duration(minutes: 30)),
      description: description,
    );

void main() {
  final AppLocalizations l10n = AppLocalizationsEn();

  setUpAll(AppointmentTimeFormat.ensureInitialized);

  // ══════════════════════════════════════════════════════════════════════════
  // 1 · D7-24 — the device strings name a TIME and nothing else
  // ══════════════════════════════════════════════════════════════════════════
  group('D7-24 · the composed device strings carry no PHI', () {
    // 09:00 Karachi on 29 Jul 2026 = 04:00Z.
    final startUtc = DateTime.utc(2026, 7, 29, 4);

    test('every lead the UI offers leaks nothing, in the appointment zone', () {
      for (final lead in kReminderLeadChoices) {
        final title = ReminderPlanner.composeTitle(l10n);
        final body = ReminderPlanner.composeBody(
          l10n,
          startInstantUtc: startUtc,
          zone: kKarachi,
          leadMinutes: lead,
          deviceUtcOffset: kOnKarachiTime,
        );
        expect(leaksIn(title), isEmpty, reason: 'title leaked at lead $lead');
        expect(leaksIn(body), isEmpty, reason: 'body leaked at lead $lead');
      }
    });

    test('and leaks nothing on the CROSS-ZONE branch either', () {
      // The branch that appends "PKT". A leak hiding in the branch nobody's
      // machine happens to take is exactly the shape that ships.
      for (final lead in kReminderLeadChoices) {
        final body = ReminderPlanner.composeBody(
          l10n,
          startInstantUtc: startUtc,
          zone: kKarachi,
          leadMinutes: lead,
          deviceUtcOffset: kOnNewYorkTime,
        );
        expect(leaksIn(body), isEmpty,
            reason: 'cross-zone body leaked at lead $lead');
      }
    });

    test('a custom, non-offered lead is covered too (server allows 5m..14d)',
        () {
      for (final lead in <int>[5, 45, 90, 20160]) {
        final body = ReminderPlanner.composeBody(
          l10n,
          startInstantUtc: startUtc,
          zone: kKarachi,
          leadMinutes: lead,
          deviceUtcOffset: kOnKarachiTime,
        );
        expect(leaksIn(body), isEmpty,
            reason: 'body leaked at custom lead $lead');
      }
    });

    test('the whole PLAN — every reminder the sweep would schedule', () {
      final plan = ReminderPlanner.plan(
        appointments: <Appointment>[fixture(startUtc: startUtc)],
        leadMinutes: kReminderLeadChoices,
        nowUtc: DateTime.utc(2026, 7, 1),
        l10n: l10n,
        deviceUtcOffset: kOnKarachiTime,
      );
      expect(plan, hasLength(kReminderLeadChoices.length));
      for (final reminder in plan) {
        expect(leaksIn(reminder.title), isEmpty);
        expect(leaksIn(reminder.body), isEmpty);
        // The PAYLOAD is the id and nothing else (UI-SPEC 16b / T-07-51): the
        // deep-link target is auth-gated, so the handle may travel; the content
        // may not.
        expect(reminder.payload, 'appt-42');
        expect(leaksIn(reminder.payload), isEmpty);
      }
    });

    // ── M-025: a guard that cannot go RED is not a guard ────────────────────
    test('THE NEEDLE CAN GO RED — a leaky composer trips the same check', () {
      // Not a hypothetical: this is the body someone writes the day they decide
      // the reminder would be "more useful" with the doctor's name in it.
      const leaky = 'You have an appointment with Dr $kProviderNeedle '
          'at $kFacilityNeedle tomorrow at 9:00 AM.';
      expect(
        leaksIn(leaky),
        containsAll(<String>[kProviderNeedle, kFacilityNeedle]),
        reason: 'the PHI needle must detect a real leak, or the passes above '
            'are decoration',
      );
      // And the fixture's own description is a needle the composer is HANDED,
      // so the check is live against a field that really is in scope.
      expect(leaksIn(kLeakyDescription), isNotEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2 · The body shapes (UI-SPEC 16b)
  // ══════════════════════════════════════════════════════════════════════════
  group('the body shapes', () {
    final startUtc = DateTime.utc(2026, 7, 29, 4); // 09:00 Karachi

    String body(
      int lead, {
      Duration? device = kOnKarachiTime,
      String zone = kKarachi,
    }) =>
        ReminderPlanner.composeBody(
          l10n,
          startInstantUtc: startUtc,
          zone: zone,
          leadMinutes: lead,
          deviceUtcOffset: device,
        );

    test('24-hour lead says "tomorrow at 9:00 AM"', () {
      expect(body(1440), 'You have an appointment tomorrow at 9:00 AM.');
    });

    test('3-hour lead says "at 9:00 AM today"', () {
      expect(body(180), 'You have an appointment at 9:00 AM today.');
    });

    test('1-hour lead drops the clock reading entirely', () {
      expect(body(60), 'You have an appointment in 1 hour.');
    });

    test('a sub-hour custom lead counts minutes', () {
      expect(body(45), 'You have an appointment in 45 minutes.');
    });

    test('a 2-day lead NAMES the day — "tomorrow" would be false', () {
      expect(
        body(2880),
        'You have an appointment on Wed, 29 Jul 2026 at 9:00 AM.',
      );
    });

    test('a 1-week lead names the day too', () {
      expect(
        body(10080),
        'You have an appointment on Wed, 29 Jul 2026 at 9:00 AM.',
      );
    });

    test('CROSS-ZONE: the clinic clock plus the zone suffix', () {
      // Same instant, same appointment; only the PHONE moved.
      expect(
        body(1440, device: kOnNewYorkTime),
        'You have an appointment tomorrow at 9:00 AM PKT.',
      );
      // …and the same-zone branch does NOT carry the noise.
      expect(body(1440, device: kOnKarachiTime), isNot(contains('PKT')));
    });

    test('the body renders the CLINIC clock, never the phone clock', () {
      // 09:00 in Karachi is 00:00 in New York at the same instant. If the
      // composer ever read the device zone, this expectation flips to 12:00 AM.
      expect(body(1440, device: kOnNewYorkTime), contains('9:00 AM'));
      expect(body(1440, device: kOnNewYorkTime), isNot(contains('12:00 AM')));
    });

    test('an appointment in ANOTHER zone renders in ITS zone', () {
      // 04:00Z is 00:00 in New York — a different calendar DAY from Karachi's
      // 29 Jul. The day the body names must follow the appointment's own zone.
      expect(
        body(1440, zone: kNewYork, device: kOnNewYorkTime),
        'You have an appointment tomorrow at 12:00 AM.',
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 3 · The FIRE INSTANT — the whole point of this plan
  // ══════════════════════════════════════════════════════════════════════════
  group('the fire instant', () {
    test('is the appointment INSTANT minus the lead, exactly', () {
      final startUtc = DateTime.utc(2026, 7, 29, 4);
      final plan = ReminderPlanner.plan(
        appointments: <Appointment>[fixture(startUtc: startUtc)],
        leadMinutes: const <int>[1440, 180],
        nowUtc: DateTime.utc(2026, 7, 1),
        l10n: l10n,
      );
      final byLead = {for (final r in plan) r.leadMinutes: r};
      expect(byLead[1440]!.fireInstantUtc, DateTime.utc(2026, 7, 28, 4));
      expect(byLead[180]!.fireInstantUtc, DateTime.utc(2026, 7, 29, 1));
    });

    test(
        'is the SAME instant whatever zone the row carries — a lead is '
        'subtracted from an instant, never from a wall time', () {
      final startUtc = DateTime.utc(2026, 7, 29, 4);
      DateTime fireIn(String zone) => ReminderPlanner.plan(
            appointments: <Appointment>[
              fixture(startUtc: startUtc, zone: zone),
            ],
            leadMinutes: const <int>[1440],
            nowUtc: DateTime.utc(2026, 7, 1),
            l10n: l10n,
          ).single.fireInstantUtc;

      // Karachi and New York are nine hours apart. If the lead were ever
      // applied to a WALL time — the classic version of this bug — these two
      // would differ by nine hours.
      expect(fireIn(kKarachi), fireIn(kNewYork));
      expect(fireIn(kKarachi), DateTime.utc(2026, 7, 28, 4));
    });

    test('is expressed to the plugin in the APPOINTMENT zone, same instant', () {
      // `zonedSchedule` takes a TZDateTime. Which zone it is written in does not
      // move the moment, and this asserts both halves: the wall reading is the
      // clinic's, and the underlying instant is unchanged.
      final startUtc = DateTime.utc(2026, 7, 29, 4);
      final reminder = ReminderPlanner.plan(
        appointments: <Appointment>[fixture(startUtc: startUtc)],
        leadMinutes: const <int>[1440],
        nowUtc: DateTime.utc(2026, 7, 1),
        l10n: l10n,
      ).single;

      final zoned = reminder.fireAtZoned;
      expect(zoned.location.name, kKarachi);
      expect(zoned.hour, 9); // 04:00Z the day before = 09:00 Karachi
      expect(zoned.day, 28);
      expect(zoned.toUtc(), reminder.fireInstantUtc);
    });

    test('a device in ANOTHER zone gets the identical fire instant', () {
      // The patient travels. The alert must still ring 24 hours before the real
      // moment — the copy changes (the PKT suffix), the instant does not.
      final startUtc = DateTime.utc(2026, 7, 29, 4);
      List<PlannedReminder> planWith(Duration offset) => ReminderPlanner.plan(
            appointments: <Appointment>[fixture(startUtc: startUtc)],
            leadMinutes: const <int>[1440],
            nowUtc: DateTime.utc(2026, 7, 1),
            l10n: l10n,
            deviceUtcOffset: offset,
          );
      final home = planWith(kOnKarachiTime).single;
      final away = planWith(kOnNewYorkTime).single;

      expect(away.fireInstantUtc, home.fireInstantUtc);
      expect(away.id, home.id); // and it REPLACES rather than adding a second
      expect(home.body, isNot(contains('PKT')));
      expect(away.body, contains('PKT'));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 4 · Which reminders exist at all
  // ══════════════════════════════════════════════════════════════════════════
  group('the plan filters', () {
    final now = DateTime.utc(2026, 7, 28, 12);

    List<PlannedReminder> planFor(List<Appointment> rows, {List<int>? leads}) =>
        ReminderPlanner.plan(
          appointments: rows,
          leadMinutes: leads ?? kReminderLeadChoices,
          nowUtc: now,
          l10n: l10n,
        );

    test('drops a cancelled appointment entirely', () {
      final rows = <Appointment>[
        fixture(
          startUtc: DateTime.utc(2026, 8, 5, 4),
          status: AppointmentStatus.cancelled,
        ),
      ];
      expect(planFor(rows), isEmpty);
    });

    test('reminds for `booked` and for NOTHING else — the server predicate', () {
      // `public.reminders_tick` (…0121) gates on `WHERE a.status = 'booked'`.
      // Read from the migration, not assumed: if the device half reminded for a
      // wider set, a patient would get a lock-screen alert with no matching
      // inbox row, and the two halves of D7-39 would be describing different
      // appointments.
      //
      // Each fixture below is FUTURE-dated on purpose. A "not cancelled and in
      // the future" filter — the obvious way to write this — passes every one of
      // them; only the status gate turns them RED.
      for (final status in AppointmentStatus.values) {
        if (status == AppointmentStatus.waitlist) continue; // no start time
        final rows = <Appointment>[
          fixture(startUtc: DateTime.utc(2026, 8, 5, 4), status: status),
        ];
        final plan = planFor(rows);
        if (status == AppointmentStatus.booked) {
          expect(plan, isNotEmpty, reason: 'booked MUST remind');
        } else {
          expect(plan, isEmpty, reason: '$status must not remind');
        }
      }
    });

    test('drops a past appointment', () {
      expect(
        planFor(<Appointment>[fixture(startUtc: DateTime.utc(2026, 7, 20, 4))]),
        isEmpty,
      );
    });

    test('drops a waitlist row — no start time means nothing to be early for',
        () {
      final waitlisted = Appointment(
        id: 'w1',
        patientId: 'p1',
        organizationId: 'o1',
        status: AppointmentStatus.waitlist,
        timezone: kKarachi,
        desiredDate: DateTime.utc(2026, 8, 5),
      );
      expect(planFor(<Appointment>[waitlisted]), isEmpty);
    });

    test('drops leads whose fire moment has already passed, keeps the rest', () {
      // now = 12:00Z on 28 Jul; the appointment is 04:00Z on 29 Jul (16 hours
      // away). 1 week / 2 days / 24 hours all fire in the past; 3 hours and 1
      // hour do not. The appointment itself is still perfectly UPCOMING — that
      // is a normal state, not an error.
      final plan =
          planFor(<Appointment>[fixture(startUtc: DateTime.utc(2026, 7, 29, 4))]);
      expect(plan.map((r) => r.leadMinutes).toList(), <int>[60, 180]);
    });

    test('an empty lead list — "reminders off" — plans nothing', () {
      final plan = planFor(
        <Appointment>[fixture(startUtc: DateTime.utc(2026, 8, 5, 4))],
        leads: const <int>[],
      );
      expect(plan, isEmpty);
    });

    test('duplicate leads cannot produce duplicate reminders', () {
      final plan = planFor(
        <Appointment>[fixture(startUtc: DateTime.utc(2026, 8, 5, 4))],
        leads: const <int>[1440, 1440, 180, 180, 1440],
      );
      expect(plan.map((r) => r.leadMinutes).toList(), <int>[180, 1440]);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 5 · The deterministic id — what makes a re-sync REPLACE
  // ══════════════════════════════════════════════════════════════════════════
  group('reminderNotificationId', () {
    // ⚠ These literals are the POINT of this group and are NOT recordings of
    // this implementation's own output. They were computed by an INDEPENDENT
    // FNV-1a implementation (a Python one, run outside the Dart VM entirely),
    // so they anchor two things a same-process `expect(f(x), f(x))` cannot:
    //
    //   1. the id is RUN-STABLE — it depends on no process-scoped seed;
    //   2. the id is the DOCUMENTED algorithm, not merely some function.
    //
    // This matters because `Object.hash` — the obvious way to write
    // `hash(appointmentId, leadMinutes)` — is seeded per process. MEASURED, in
    // three separate `dart run` processes over the same arguments:
    //
    //     Object.hash     -> 162767985  299364559  357983666  (different EVERY run)
    //     String.hashCode -> 504743817  504743817  504743817
    //
    // An `Object.hash` id looks perfectly deterministic inside one test process
    // and silently DUPLICATES every pending reminder on every app restart —
    // precisely the failure the deterministic id exists to prevent. Swap this
    // function for `Object.hash` and these rows go RED.
    const seeded = 'f7000000-0000-0000-0000-000000000001';

    test('matches an independent FNV-1a implementation, id by id', () {
      expect(reminderNotificationId(seeded, 10080), 1658947157);
      expect(reminderNotificationId(seeded, 2880), 1078879356);
      expect(reminderNotificationId(seeded, 1440), 264586823);
      expect(reminderNotificationId(seeded, 180), 2102831933);
      expect(reminderNotificationId(seeded, 60), 1628476824);
      expect(reminderNotificationId('appt-42', 1440), 5018871);
      expect(reminderNotificationId('appt-42', 180), 1936330797);
    });

    test('differs per lead and per appointment', () {
      expect(
        reminderNotificationId('appt-42', 1440),
        isNot(reminderNotificationId('appt-42', 180)),
      );
      expect(
        reminderNotificationId('appt-42', 1440),
        isNot(reminderNotificationId('appt-99', 1440)),
      );
      expect(reminderNotificationId('appt-99', 1440), 876834015);
    });

    test('always fits a positive Java int (the Android notification id type)',
        () {
      for (final lead in <int>[5, 60, 180, 1440, 2880, 10080, 20160]) {
        for (final id in <String>[seeded, 'appt-42', 'x', '']) {
          final value = reminderNotificationId(id, lead);
          expect(value, greaterThanOrEqualTo(0));
          expect(value, lessThanOrEqualTo(0x7fffffff));
        }
      }
    });

    test("the sweep space covers offered leads UNION the account's own", () {
      // A reminder scheduled under a lead the patient has since switched OFF is
      // still pending; cancelling must reach it.
      final space = reminderLeadSweepSpace(const <int>[45]);
      expect(space, containsAll(kReminderLeadChoices));
      expect(space, contains(45));
    });
  });
}
