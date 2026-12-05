import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wumi_health/core/notifications/notification_service.dart';
import 'package:wumi_health/core/prefs/wumi_prefs.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_reminder.dart';
import 'package:wumi_health/features/appointments/presentation/reminder_preferences_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 07-15 — reminder preferences (UI-SPEC surface 9) at the REAL TAP layer.
//
// M-010 is why these are tap tests rather than render tests: a green suite over
// an untapped screen is an UNVERIFIED screen. Every row below drives the chip a
// thumb drives and checks the ARGUMENT the repository received.
//
// M-045 is why the save path is asserted against
// `repo.setReminderLeadMinutes(...)` by name: a server-tested RPC with zero
// client call sites is an unbuilt feature that reads as done. 07-10's SUMMARY
// recorded `grep -rn api_set_reminder_preferences lib/` = 0; this file is the
// evidence that it now has a real one.

class _MockRepo extends Mock implements AppointmentRepository {}

/// A gateway that reports a fixed rung, so every ladder state is REACHABLE in a
/// test (M-007). The real rung is decided by the OS, which no fixture can hold
/// open — that is why the seam is here and why the debug entry carries adb
/// commands for the on-device leg.
class _LadderGateway implements NotificationGateway {
  _LadderGateway({
    this.available = true,
    this.enabled = true,
    this.exact = true,
  });

  final bool available;

  /// Mutable: every rung of this ladder is repaired OUTSIDE the app, so a test
  /// has to be able to flip it mid-run to model the patient coming back from
  /// system Settings (F-R1).
  bool enabled;
  bool exact;

  int notificationPrompts = 0;
  int exactPrompts = 0;

  @override
  Future<bool> initialize() async => available;
  @override
  Future<bool> areNotificationsEnabled() async => enabled;
  @override
  Future<bool> requestNotificationsPermission() async {
    notificationPrompts++;
    return enabled;
  }

  @override
  Future<bool> canScheduleExactAlarms() async => exact;
  @override
  Future<bool> requestExactAlarmsPermission() async {
    exactPrompts++;
    return exact;
  }

  @override
  Future<List<int>> pendingIds() async => const <int>[];
  @override
  Future<void> cancel(int id) async {}
  @override
  Future<void> cancelAll() async {}
  @override
  Future<void> schedule(PlannedReminder reminder, {required bool exact}) async {}
}

void main() {
  setUpAll(() {
    registerFallbackValue(<int>[]);
  });

  Widget host(AppointmentRepository repo, {NotificationGateway? gateway}) =>
      ProviderScope(
        // Riverpod 3 auto-retries a failed provider; under pumpAndSettle that
        // heals the failure before the error state can be observed. Off for
        // determinism — the branch under test is unchanged. (ON in production.)
        retry: (_, __) => null,
        overrides: [
          appointmentRepositoryProvider.overrideWithValue(repo),
          notificationServiceProvider.overrideWithValue(
            NotificationService(gateway: gateway ?? _LadderGateway()),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const ReminderPreferencesScreen(),
        ),
      );

  void stubLeads(_MockRepo repo, List<int> leads) {
    when(() => repo.reminderLeadMinutes(
        errorMessage: any(named: 'errorMessage'))).thenAnswer((_) async => leads);
    when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => const <Appointment>[]);
  }

  void stubSave(_MockRepo repo, {bool saved = true, List<int>? stored}) {
    when(() => repo.setReminderLeadMinutes(any(),
            errorMessage: any(named: 'errorMessage')))
        .thenAnswer((invocation) async {
      final requested = invocation.positionalArguments.first as List<int>;
      return ReminderPreferencesResult(
        saved: saved,
        reason: saved ? null : 'invalid_lead_minutes',
        leadMinutes: stored ?? (List<int>.from(requested)..sort()),
      );
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  testWidgets('opens with the D7-23 defaults — 24 hours and 3 hours selected',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440, 180]);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    FilterChip chip(String label) =>
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, label));

    expect(chip('24 hours before').selected, isTrue);
    expect(chip('3 hours before').selected, isTrue);
    expect(chip('1 week before').selected, isFalse);
    expect(chip('2 days before').selected, isFalse);
    expect(chip('1 hour before').selected, isFalse);
  });

  testWidgets('tapping a chip PERSISTS the whole resulting set (M-045)',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440, 180]);
    stubSave(repo);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '1 hour before'));
    await tester.pumpAndSettle();

    final captured = verify(() => repo.setReminderLeadMinutes(
        captureAny(),
        errorMessage: any(named: 'errorMessage'))).captured.single as List<int>;
    // The FULL array, ascending — not a delta. The RPC stores what it is given
    // (normalised), so a delta would leave client and server holding two
    // different pictures of one list.
    expect(captured, <int>[60, 180, 1440]);
    expect(find.text('Reminder settings saved.'), findsOneWidget);
  });

  testWidgets('un-tapping the last chip is ALLOWED and says what still happens',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440]);
    stubSave(repo);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '24 hours before'));
    await tester.pumpAndSettle();

    final captured = verify(() => repo.setReminderLeadMinutes(
        captureAny(),
        errorMessage: any(named: 'errorMessage'))).captured.single as List<int>;
    expect(captured, isEmpty, reason: 'all-off is a legitimate choice');
    expect(
      find.text("Reminders off — you'll still see appointments in the app."),
      findsOneWidget,
    );
  });

  testWidgets('the screen adopts the SERVER\'s normalised array, not the request',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440]);
    // The server dedups and sorts before storing. If the screen echoed its own
    // request back, the chips could drift from what the reminder tick will
    // actually fan out over.
    stubSave(repo, stored: const <int>[180, 1440]);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '1 week before'));
    await tester.pumpAndSettle();

    final chip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '1 week before'));
    expect(chip.selected, isFalse, reason: 'the server did not store it');
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, '3 hours before'))
          .selected,
      isTrue,
    );
  });

  testWidgets('a typed refusal is STATED — and it says nothing was changed',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440, 180]);
    stubSave(repo, saved: false, stored: const <int>[]);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '1 hour before'));
    await tester.pumpAndSettle();

    expect(
      find.text("Those reminder times weren't accepted. Nothing was changed."),
      findsOneWidget,
    );
    // …and the optimistic selection was reverted, so the screen is not showing a
    // choice the server refused.
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, '1 hour before'))
          .selected,
      isFalse,
    );
  });

  testWidgets(
      'the blocked card RE-CHECKS on resume — its own instruction sends the '
      'patient to system Settings, so it must survive the round trip (F-R1)',
      (tester) async {
    // Set IN this row, never inherited: a static mock store makes a
    // neighbour's leftovers read as this test's setup (M-038). The flag is
    // what separates `blocked` from `notRequested` -- without it this screen
    // shows the never-asked rung, which HAS a button and is not the defect.
    SharedPreferences.setMockInitialValues(
      <String, Object>{WumiPrefs.kNotificationsRequested: true},
    );
    final repo = _MockRepo();
    stubLeads(repo, const [180, 1440]);
    final gateway = _LadderGateway(enabled: false);

    await tester.pumpWidget(host(repo, gateway: gateway));
    await tester.pumpAndSettle();

    expect(find.text('Notifications are blocked'), findsOneWidget);

    // The patient follows the card's instruction and turns notifications on.
    // Nothing in the app can observe that happening: this rung deliberately
    // has no button, because Android will not re-prompt once denied.
    gateway.enabled = true;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      find.text('Notifications are blocked'),
      findsNothing,
      reason: 'measured on-device: the card still said "No reminder can reach '
          'you" after POST_NOTIFICATIONS read granted=true, and only an app '
          'kill cleared it',
    );
    expect(find.text('Reminders are on'), findsOneWidget);
  });

  testWidgets('a TRANSPORT failure gets its own copy, not the refusal copy',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440, 180]);
    when(() => repo.setReminderLeadMinutes(any(),
            errorMessage: any(named: 'errorMessage')))
        .thenThrow(const AppointmentException('offline'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '1 hour before'));
    await tester.pumpAndSettle();

    // "we do not know" and "the server looked and said no" are different facts.
    expect(find.text("Couldn't save your reminder settings. Tap Retry."),
        findsOneWidget);
    expect(find.text("Those reminder times weren't accepted. Nothing was changed."),
        findsNothing);
  });

  testWidgets('a failed cold read shows the error + Retry, never a stuck skeleton',
      (tester) async {
    final repo = _MockRepo();
    when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => const <Appointment>[]);
    when(() => repo.reminderLeadMinutes(
            errorMessage: any(named: 'errorMessage')))
        .thenThrow(const AppointmentException('offline'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load your reminder settings."), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a lead the chip set does NOT offer is shown, not silently dropped',
      (tester) async {
    final repo = _MockRepo();
    // The server accepts 5 minutes to 14 days, so an account really can hold a
    // lead this screen has no chip for. Dropping it would delete a setting the
    // patient made, and the next save would write the truncated list back.
    stubLeads(repo, const <int>[1440, 45]);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilterChip, '45 minutes before'), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(
              find.widgetWithText(FilterChip, '45 minutes before'))
          .selected,
      isTrue,
    );
  });

  testWidgets('the on-this-phone residual gap is stated on screen (D7-39)',
      (tester) async {
    final repo = _MockRepo();
    stubLeads(repo, const <int>[1440, 180]);

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(
      find.text('Reminders are scheduled on this phone. If you sign in on '
          'another device, set them there too.'),
      findsOneWidget,
    );
  });

  // ══════════════════════════════════════════════════════════════════════════
  // The permission ladder — every rung rendered, including the good one
  // ══════════════════════════════════════════════════════════════════════════
  group('the permission ladder card', () {
    testWidgets('granted → says reminders are on, and offers no busywork',
        (tester) async {
      final repo = _MockRepo();
      stubLeads(repo, const <int>[1440, 180]);

      await tester.pumpWidget(host(repo,
          gateway: _LadderGateway(enabled: true, exact: true)));
      await tester.pumpAndSettle();

      expect(find.text('Reminders are on'), findsOneWidget);
      expect(find.text('Allow notifications'), findsNothing);
      expect(find.text('Allow exact alarms'), findsNothing);
    });

    testWidgets('exact alarms refused → the DEGRADE is stated, with an action',
        (tester) async {
      final repo = _MockRepo();
      stubLeads(repo, const <int>[1440, 180]);
      final gateway = _LadderGateway(enabled: true, exact: false);

      await tester.pumpWidget(host(repo, gateway: gateway));
      await tester.pumpAndSettle();

      expect(find.text('Reminders may arrive a few minutes late'), findsOneWidget);
      expect(
        find.text('Reminders will arrive within a few minutes of the time you '
            'picked. Allow exact alarms for the exact minute.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Allow exact alarms'));
      await tester.pumpAndSettle();
      expect(gateway.exactPrompts, 1);
    });

    testWidgets('never asked → offers the prompt, and tapping it RUNS it',
        (tester) async {
      // The notRequested/blocked distinction lives in SharedPreferences, so the
      // store must exist and must be EMPTY for this rung. Stated here rather
      // than inherited: a static mock store makes a neighbour's leftovers read
      // as this test's setup (M-038).
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final repo = _MockRepo();
      stubLeads(repo, const <int>[1440, 180]);
      final gateway = _LadderGateway(enabled: false);

      await tester.pumpWidget(host(repo, gateway: gateway));
      await tester.pumpAndSettle();

      expect(find.text('Turn on notifications'), findsOneWidget);
      await tester.tap(find.text('Allow notifications'));
      await tester.pumpAndSettle();
      expect(gateway.notificationPrompts, 1);
    });

    testWidgets(
        'blocked → names the exact settings path, and offers NO dead button',
        (tester) async {
      // The prompt has been spent. Android will not show it again, so
      // requesting once more returns a refusal WITHOUT any UI — a button here
      // would be a tap that visibly does nothing.
      SharedPreferences.setMockInitialValues(
        <String, Object>{WumiPrefs.kNotificationsRequested: true},
      );
      final repo = _MockRepo();
      stubLeads(repo, const <int>[1440, 180]);

      await tester
          .pumpWidget(host(repo, gateway: _LadderGateway(enabled: false)));
      await tester.pumpAndSettle();

      expect(find.text('Notifications are blocked'), findsOneWidget);
      expect(find.textContaining('Settings › Apps › Wumi Health'),
          findsOneWidget);
      expect(find.text('Allow notifications'), findsNothing);
    });

    // ⚠ NOT TESTED HERE, and stated rather than glossed: the SharedPreferences
    // FAILURE path. `NotificationService._hasRequestedNotifications` guards it
    // and defaults to "not yet asked", which was added because an unguarded
    // read really did make this card render NOTHING (the ladder provider went
    // to error and the widget collapsed) — observed while writing this file.
    //
    // It is not asserted because `setMockInitialValues` installs a STATIC store
    // with no uninstall, so "SharedPreferences is unavailable" can only be
    // reproduced by being the first test to run — an order-dependent green,
    // which is not a green (M-038). A test that passed because of a neighbour's
    // leftovers would be worse than this comment.
    //
    // What IS covered: every rung the card can reach renders a statement, and
    // the four rows above assert four of the five.

    testWidgets('an unavailable notification surface is reported honestly',
        (tester) async {
      final repo = _MockRepo();
      stubLeads(repo, const <int>[1440, 180]);

      await tester.pumpWidget(
          host(repo, gateway: _LadderGateway(available: false)));
      await tester.pumpAndSettle();

      expect(find.text("Reminders aren't available on this device"),
          findsOneWidget);
      // Never shown as granted — that is the one lie this card cannot afford.
      expect(find.text('Reminders are on'), findsNothing);
    });
  });
}
