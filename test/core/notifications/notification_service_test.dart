// ═══════════════════════════════════════════════════════════════════════════
// Plan 07-15 — the device reminder SWEEP and the D7-39 permission ladder.
// ═══════════════════════════════════════════════════════════════════════════
// `notification_text_test.dart` proves what the strings SAY and when they fire.
// This file proves what the service DOES with them: that a re-sync replaces
// rather than duplicates, that a cancelled appointment's alarms die, and that a
// refused permission degrades instead of dropping the reminder.
//
// ── M-029 ──────────────────────────────────────────────────────────────────
// Nothing here asserts real notification DELIVERY. `flutter_test` has no alarm
// manager, and a pump clock is not one. What is asserted is the SCHEDULING CALL
// — its id, its fire instant, its exactness — against a recording fake. Whether
// Android actually rings at that moment is a MANUAL-ONLY leg owned by 07-16.
//
// The fake is what makes the sweep's arithmetic observable at all: a real
// gateway would hide the cancel/schedule sequence behind a platform channel,
// and "it did not duplicate" would be an assertion about something nobody
// looked at.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wumi_health/core/notifications/notification_service.dart';
import 'package:wumi_health/core/prefs/wumi_prefs.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_reminder.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/l10n/app_localizations.dart';
import 'package:wumi_health/l10n/app_localizations_en.dart';

const String kKarachi = 'Asia/Karachi';

/// A recording gateway that behaves like the OS: ids are unique, re-scheduling
/// an id REPLACES it, and cancelling one that is not pending is a no-op.
///
/// Modelling replacement rather than append is the whole point — an
/// append-only fake would make the duplicate test pass for the wrong reason.
class _FakeGateway implements NotificationGateway {
  _FakeGateway({
    this.notificationsEnabled = true,
    this.exactAllowed = true,
    this.available = true,
  });

  bool notificationsEnabled;
  bool exactAllowed;
  bool available;

  /// The OS's pending set, id-keyed.
  final Map<int, PlannedReminder> pending = <int, PlannedReminder>{};

  /// Every call, in order — so a test can assert the SEQUENCE (cancel before
  /// schedule), not merely the end state.
  final List<String> calls = <String>[];
  final List<int> cancelledIds = <int>[];
  final List<bool> scheduledExactness = <bool>[];

  int notificationPrompts = 0;
  int exactPrompts = 0;

  @override
  Future<bool> initialize() async => available;

  @override
  Future<bool> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool> requestNotificationsPermission() async {
    notificationPrompts++;
    return notificationsEnabled;
  }

  @override
  Future<bool> canScheduleExactAlarms() async => exactAllowed;

  @override
  Future<bool> requestExactAlarmsPermission() async {
    exactPrompts++;
    return exactAllowed;
  }

  @override
  Future<List<int>> pendingIds() async => pending.keys.toList(growable: false);

  @override
  Future<void> cancelAll() async {
    calls.add('cancelAll');
    pending.clear();
  }

  @override
  Future<void> cancel(int id) async {
    calls.add('cancel:$id');
    cancelledIds.add(id);
    pending.remove(id);
  }

  @override
  Future<void> schedule(PlannedReminder reminder, {required bool exact}) async {
    calls.add('schedule:${reminder.id}');
    scheduledExactness.add(exact);
    pending[reminder.id] = reminder; // replaces, exactly as the OS does
  }
}

Appointment booked({
  String id = 'appt-1',
  required DateTime startUtc,
  AppointmentStatus status = AppointmentStatus.booked,
}) =>
    Appointment(
      id: id,
      patientId: 'p1',
      organizationId: 'o1',
      practitionerId: 'pr1',
      status: status,
      timezone: kKarachi,
      startTime: startUtc,
      endTime: startUtc.add(const Duration(minutes: 30)),
    );

void main() {
  final AppLocalizations l10n = AppLocalizationsEn();

  // A fixed "now" and a fixed appointment 10 days out, so all five offered
  // leads are still in the future and the arithmetic below is stable forever.
  final now = DateTime.utc(2026, 7, 28, 12);
  final start = DateTime.utc(2026, 8, 7, 4); // 09:00 Karachi, 10 days ahead
  const leads = <int>[1440, 180];

  test('switching accounts clears posted reminders and rejects a delayed old list', () async {
    final gateway = _FakeGateway();
    String? actor = 'first';
    final service = NotificationService(gateway: gateway, currentOwner: () => actor);
    final original = service.accountGuard();
    Future<ReminderSyncOutcome> request(bool Function() guard) =>
        service.resyncFromAppointments(appointments: [booked(startUtc: start)], leadMinutes: leads,
        l10n: l10n, nowUtc: now, accountStillActive: guard);
    expect((await request(original)).scheduled, 2);
    actor = 'second';
    service.changeAccount();
    expect((await request(original)).skippedReason, 'account-changed');
    expect(gateway.calls, contains('cancelAll'));
    expect(gateway.pending, isEmpty);
    expect((await request(service.accountGuard())).scheduled, 2);
    final pending = request(service.accountGuard());
    final clear = service.clearForSignOut();
    expect((await pending).skippedReason, 'account-changed');
    await clear;
    expect(gateway.pending, isEmpty);
  });

  setUpAll(AppointmentTimeFormat.ensureInitialized);

  // The SharedPreferences mock store is STATIC, so without this every test
  // inherits whatever the previous one wrote — and the ladder's
  // notRequested/blocked distinction is carried in exactly that store. An
  // order-dependent green is not a green (M-038): this reset is what makes each
  // rung below assert its own state rather than its neighbour's leftovers.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ReminderSyncOutcome> sync(
    NotificationService service, {
    required List<Appointment> rows,
    List<int> leadMinutes = leads,
  }) =>
      service.resyncFromAppointments(
        appointments: rows,
        leadMinutes: leadMinutes,
        l10n: l10n,
        nowUtc: now,
        deviceUtcOffset: const Duration(hours: 5),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // 1 · IDEMPOTENCE — the property the deterministic id exists to deliver
  // ══════════════════════════════════════════════════════════════════════════
  group('re-sync is idempotent', () {
    test('a second identical sweep changes NOTHING', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      final rows = <Appointment>[booked(startUtc: start)];

      final first = await sync(service, rows: rows);
      expect(first.scheduled, 2);
      expect(first.cancelled, 0);
      expect(gateway.pending.keys.toSet(), <int>{
        reminderNotificationId('appt-1', 1440),
        reminderNotificationId('appt-1', 180),
      });

      gateway.calls.clear();
      final second = await sync(service, rows: rows);

      expect(second.scheduled, 2, reason: 'it re-asserts the same two');
      expect(second.cancelled, 0, reason: 'nothing became stale');
      expect(gateway.pending, hasLength(2),
          reason: 'REPLACED, not duplicated — this is the whole contract');
      expect(gateway.calls.where((c) => c.startsWith('cancel')), isEmpty);
    });

    test('ten sweeps leave exactly the same pending set as one', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      final rows = <Appointment>[
        booked(id: 'a', startUtc: start),
        booked(id: 'b', startUtc: start.add(const Duration(days: 1))),
      ];

      await sync(service, rows: rows, leadMinutes: kReminderLeadChoices);
      final afterOne = gateway.pending.keys.toSet();
      expect(afterOne, hasLength(10)); // 2 appointments x 5 leads

      for (var i = 0; i < 9; i++) {
        await sync(service, rows: rows, leadMinutes: kReminderLeadChoices);
      }
      expect(gateway.pending.keys.toSet(), afterOne);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2 · The SWEEP — what stops reminding
  // ══════════════════════════════════════════════════════════════════════════
  group('the sweep cancels what is no longer wanted', () {
    test('a CANCELLED appointment loses every pending reminder', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);

      await sync(service, rows: <Appointment>[booked(startUtc: start)]);
      expect(gateway.pending, hasLength(2));

      // The row does not vanish from the patient's list — it comes back with
      // status `cancelled`, which is exactly how the real list behaves.
      final after = await sync(
        service,
        rows: <Appointment>[
          booked(startUtc: start, status: AppointmentStatus.cancelled),
        ],
      );

      expect(after.cancelled, 2);
      expect(after.scheduled, 0);
      expect(gateway.pending, isEmpty);
    });

    test('a RESCHEDULE moves the alarms rather than adding a second set',
        () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);

      await sync(service, rows: <Appointment>[booked(startUtc: start)]);
      final before = Map<int, PlannedReminder>.from(gateway.pending);

      // What `api_reschedule_appointment` actually produces: the original goes
      // `cancelled`, and a NEW linked row carries the new time.
      final moved = start.add(const Duration(days: 1));
      await sync(
        service,
        rows: <Appointment>[
          booked(id: 'appt-1', startUtc: start, status: AppointmentStatus.cancelled),
          booked(id: 'appt-2', startUtc: moved),
        ],
      );

      expect(gateway.pending, hasLength(2), reason: 'two, not four');
      expect(gateway.pending.keys.toSet().intersection(before.keys.toSet()),
          isEmpty);
      expect(
        gateway.pending.values.map((r) => r.appointmentId).toSet(),
        <String>{'appt-2'},
      );
      // And the surviving alarms really do point at the NEW moment.
      expect(
        gateway.pending.values.map((r) => r.fireInstantUtc).toSet(),
        <DateTime>{
          moved.subtract(const Duration(minutes: 1440)),
          moved.subtract(const Duration(minutes: 180)),
        },
      );
    });

    test('turning a lead OFF cancels only that lead', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      final rows = <Appointment>[booked(startUtc: start)];

      await sync(service, rows: rows, leadMinutes: const <int>[1440, 180]);
      await sync(service, rows: rows, leadMinutes: const <int>[1440]);

      expect(gateway.pending.keys.toList(),
          <int>[reminderNotificationId('appt-1', 1440)]);
    });

    test('"reminders off" cancels everything and schedules nothing', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      final rows = <Appointment>[booked(startUtc: start)];

      await sync(service, rows: rows);
      final off = await sync(service, rows: rows, leadMinutes: const <int>[]);

      expect(off.cancelled, 2);
      expect(off.scheduled, 0);
      expect(gateway.pending, isEmpty);
    });

    test('stale alarms are cancelled BEFORE the new ones are scheduled',
        () async {
      // Order matters: scheduling first would briefly hold both the old and the
      // new alarm for a rescheduled appointment, and a phone that dies in that
      // window keeps both.
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);

      await sync(service, rows: <Appointment>[booked(id: 'old', startUtc: start)]);
      gateway.calls.clear();
      await sync(service, rows: <Appointment>[booked(id: 'new', startUtc: start)]);

      final firstSchedule =
          gateway.calls.indexWhere((c) => c.startsWith('schedule'));
      final lastCancel =
          gateway.calls.lastIndexWhere((c) => c.startsWith('cancel'));
      expect(lastCancel, lessThan(firstSchedule));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 3 · cancelForAppointment — the immediate kill
  // ══════════════════════════════════════════════════════════════════════════
  group('cancelForAppointment', () {
    test('kills that appointment and leaves every other one alone', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      await sync(
        service,
        rows: <Appointment>[
          booked(id: 'a', startUtc: start),
          booked(id: 'b', startUtc: start),
        ],
      );
      expect(gateway.pending, hasLength(4));

      final killed = await service.cancelForAppointment('a', l10n,
          currentLeads: leads);

      expect(killed, 2);
      expect(
        gateway.pending.values.map((r) => r.appointmentId).toSet(),
        <String>{'b'},
      );
    });

    test('reaches a lead the patient has since switched OFF', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      // Scheduled under a 1-week lead…
      await sync(service,
          rows: <Appointment>[booked(startUtc: start)],
          leadMinutes: const <int>[10080]);
      expect(gateway.pending, hasLength(1));

      // …and cancelled while the account's CURRENT selection is 24h+3h. A sweep
      // scoped to the current selection would miss it entirely.
      final killed = await service.cancelForAppointment('appt-1', l10n,
          currentLeads: const <int>[1440, 180]);

      expect(killed, 1);
      expect(gateway.pending, isEmpty);
    });

    test('is a no-op when nothing is pending', () async {
      final gateway = _FakeGateway();
      final service = NotificationService(gateway: gateway);
      expect(await service.cancelForAppointment('nobody', l10n), 0);
      expect(gateway.cancelledIds, isEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 4 · The permission ladder — every rung, and the DEGRADE
  // ══════════════════════════════════════════════════════════════════════════
  group('the permission ladder', () {
    test('granted → exact alarms', () async {
      final gateway = _FakeGateway(notificationsEnabled: true, exactAllowed: true);
      final service = NotificationService(gateway: gateway);

      expect(await service.readPermission(l10n), ReminderPermission.granted);
      final outcome = await sync(service, rows: <Appointment>[booked(startUtc: start)]);

      expect(outcome.exact, isTrue);
      expect(gateway.scheduledExactness, everyElement(isTrue));
    });

    test('exact alarms refused → DEGRADES to inexact, never drops', () async {
      // The Android 14 default. This is the row that matters most: the reminder
      // must still exist.
      final gateway =
          _FakeGateway(notificationsEnabled: true, exactAllowed: false);
      final service = NotificationService(gateway: gateway);

      expect(await service.readPermission(l10n),
          ReminderPermission.exactAlarmsRefused);
      final outcome = await sync(service, rows: <Appointment>[booked(startUtc: start)]);

      expect(outcome.scheduled, 2, reason: 'a refusal must NOT drop reminders');
      expect(outcome.exact, isFalse);
      expect(gateway.scheduledExactness, everyElement(isFalse));
      expect(gateway.pending, hasLength(2));
    });

    test('never asked → notRequested, and asking records that we asked',
        () async {
      final gateway = _FakeGateway(notificationsEnabled: false);
      final service = NotificationService(
        gateway: gateway,
        prefs: await WumiPrefs.load(),
      );

      expect(
          await service.readPermission(l10n), ReminderPermission.notRequested);

      await service.requestNotifications(l10n);
      expect(gateway.notificationPrompts, 1);

      // Still refused — but now it reads as BLOCKED, which is the distinction
      // the whole flag exists for: the copy and the button both change, because
      // the app can no longer re-prompt.
      expect(await service.readPermission(l10n), ReminderPermission.blocked);
    });

    test('blocked → schedules nothing, but STILL sweeps stale alarms', () async {
      // The prompt has been spent, so a later refusal reads as BLOCKED. Stated
      // explicitly rather than inherited from the previous test — otherwise this
      // row's verdict would be decided by test ORDER, not by the code.
      SharedPreferences.setMockInitialValues(
        <String, Object>{WumiPrefs.kNotificationsRequested: true},
      );
      final gateway = _FakeGateway();
      final service =
          NotificationService(gateway: gateway, prefs: await WumiPrefs.load());
      await sync(service, rows: <Appointment>[booked(startUtc: start)]);
      expect(gateway.pending, hasLength(2));

      // The patient turns notifications off in system settings.
      gateway.notificationsEnabled = false;
      final outcome = await sync(
        service,
        rows: <Appointment>[
          booked(startUtc: start, status: AppointmentStatus.cancelled),
        ],
      );

      expect(outcome.permission, ReminderPermission.blocked);
      expect(outcome.scheduled, 0);
      expect(outcome.cancelled, 2,
          reason: 'a stale alarm must not survive to a later re-grant');
      expect(gateway.pending, isEmpty);
    });

    test('an unavailable plugin is reported, not pretended away', () async {
      final gateway = _FakeGateway(available: false);
      final service = NotificationService(gateway: gateway);

      expect(await service.readPermission(l10n), ReminderPermission.unsupported);
      final outcome = await sync(service, rows: <Appointment>[booked(startUtc: start)]);

      expect(outcome.ran, isFalse);
      expect(outcome.skippedReason, 'notifications-unavailable');
      expect(gateway.pending, isEmpty);
    });
  });
}
