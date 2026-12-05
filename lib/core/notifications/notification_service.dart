import 'dart:async';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/appointments/domain/appointment.dart';
import '../../features/appointments/domain/appointment_reminder.dart';
import '../../features/appointments/domain/appointment_time_format.dart';
import '../../l10n/app_localizations.dart';
import '../prefs/wumi_prefs.dart';
import '../auth/account_scope.dart';
import '../auth/supabase_provider.dart';

part 'notification_service.g.dart';

/// The DEVICE half of the two-part reminder design (D7-39b).
///
/// 07-10 ships the server half: a `pg_cron` tick writing durable, non-PHI
/// `public.notifications` rows. Those rows are the record — but **a database row
/// cannot wake a phone that is asleep with the app force-stopped**, which is
/// what an appointment reminder has to do. This file is what actually fires on
/// the lock screen, and it needs no credential of any kind: everything here is
/// on-device (`flutter_local_notifications` — 07-RESEARCH LBF-2).
///
/// The two halves are **complementary, not alternatives**, and they are wired so
/// they cannot double-notify: the server rows feed the in-app inbox and carry no
/// alert, while the alerts on this side are composed here and never read
/// `notifications.kind` (07-10's explicit client contract — `kind` is a ROUTING
/// key; rendering it would put the word "cancelled" on a lock screen and defeat
/// D7-24).
///
/// ## The permission ladder — every rung, not just the happy path
///
/// A missing non-obvious permission dead-ends a patient who followed every step
/// exactly, with no clue what is wrong. So all four rungs are modelled and each
/// has its own copy on surface 9:
///
/// | Rung | What is true | What we do |
/// |---|---|---|
/// | [ReminderPermission.notRequested] | Android 13+ has not been asked for `POST_NOTIFICATIONS` | offer "Allow notifications" |
/// | [ReminderPermission.blocked] | the user (or the OS) denied it | offer "Open settings"; nothing can fire until then |
/// | [ReminderPermission.exactAlarmsRefused] | notifications allowed, exact alarms refused | **schedule anyway, inexactly** — and say so |
/// | [ReminderPermission.granted] | both allowed | schedule exactly |
///
/// **A refused permission NEVER silently drops the reminder.** Android 14 denies
/// `SCHEDULE_EXACT_ALARM` by default, and the alarm-clock-grade permission that
/// would bypass that prompt is deliberately NOT declared in our manifest — Play
/// restricts it to alarm-clock and calendar apps and reviews the declaration,
/// and an appointment reminder is a *reminder*. The consequence is a few minutes
/// of slack, which a 24-hour reminder tolerates; the consequence of treating a
/// refusal as a failure would be silence, which it does not.
///
/// ## Idempotence is structural, not conventional
///
/// [resyncFromAppointments] computes the FULL desired set, reads what the OS is
/// actually holding, cancels what is no longer wanted and schedules what is
/// missing. Because the id is a pure function of `(appointmentId, leadMinutes)`
/// (see [reminderNotificationId]), re-scheduling an id the OS already holds
/// REPLACES it. Running the sweep ten times therefore leaves exactly the same
/// pending set as running it once — and that is asserted, not claimed
/// (`test/core/notifications/notification_service_test.dart`).

/// Which rung of the ladder this device is on.
enum ReminderPermission {
  /// Android 13+ has never been asked. Distinguished from [blocked] by a
  /// persisted "we asked" flag, because the platform reports both as simply
  /// "notifications are not enabled" and the two need different copy and a
  /// different button.
  notRequested,

  /// Notifications are refused. Nothing can fire until the patient changes it
  /// in system settings — the app can no longer re-prompt.
  blocked,

  /// Notifications allowed, exact alarms refused (the Android 14 default).
  /// Reminders still schedule, inexactly.
  exactAlarmsRefused,

  /// Both allowed.
  granted,

  /// No Android notification surface here — iOS/desktop/test, or the plugin is
  /// unavailable. Reported honestly rather than reported as "granted".
  unsupported;

  /// Whether an alert can reach the patient at all on this rung.
  bool get canNotify =>
      this == ReminderPermission.granted ||
      this == ReminderPermission.exactAlarmsRefused;

  /// Whether the OS will honour the requested minute exactly.
  bool get isExact => this == ReminderPermission.granted;
}

/// What a re-sync did. Returned rather than logged so a caller — and a test —
/// can see the arithmetic instead of inferring it from the OS.
@immutable
class ReminderSyncOutcome {
  const ReminderSyncOutcome({
    required this.permission,
    required this.scheduled,
    required this.cancelled,
    required this.exact,
    this.skippedReason,
  });

  /// Nothing was attempted, and why. Never an exception: a failed device
  /// re-sync is silent to the patient and retries on the next list load
  /// (UI-SPEC surface 16 § States → Error).
  const ReminderSyncOutcome.skipped(this.skippedReason, {required this.permission})
      : scheduled = 0,
        cancelled = 0,
        exact = false;

  final ReminderPermission permission;

  /// How many reminders are pending after the sweep.
  final int scheduled;

  /// How many stale pendings the sweep removed.
  final int cancelled;

  /// Whether they were scheduled exactly or degraded to inexact.
  final bool exact;

  final String? skippedReason;

  bool get ran => skippedReason == null;
}

/// The seam between this service and `flutter_local_notifications`.
///
/// It exists so the sweep's arithmetic — the thing that makes a re-sync replace
/// rather than duplicate — can be proven against a recording fake instead of
/// against a real Android alarm manager. Per **M-029**: an automated test
/// asserts the SCHEDULING CALL and the computed fire instant; whether the OS
/// actually rings at that moment is a MANUAL-ONLY leg and belongs to 07-16.
abstract class NotificationGateway {
  /// True once the plugin is usable. False on any platform or harness where it
  /// is not — never throws.
  Future<bool> initialize();

  Future<bool> areNotificationsEnabled();

  Future<bool> requestNotificationsPermission();

  Future<bool> canScheduleExactAlarms();

  Future<bool> requestExactAlarmsPermission();

  Future<List<int>> pendingIds();

  Future<void> cancel(int id);

  /// Remove scheduled and already-presented app notifications.
  Future<void> cancelAll();

  Future<void> schedule(PlannedReminder reminder, {required bool exact});
}

/// The real gateway.
///
/// Every method is individually guarded: a `MissingPluginException` (a unit-test
/// harness, a platform without the plugin) or any platform error must degrade to
/// "this capability is unavailable", never to an exception escaping into a
/// provider's `build()` and blanking the patient's appointment list.
class LocalNotificationsGateway implements NotificationGateway {
  LocalNotificationsGateway([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// UI-SPEC 16b. Both strings are user-visible in Android's own notification
  /// settings, so they are copy and live in the ARB — they are supplied by the
  /// caller through [initializeChannel] rather than hard-coded here.
  static const String channelId = 'appointments';

  bool _initialized = false;
  String? _channelName;
  String? _channelDescription;

  /// Supplies the localized channel strings before [initialize].
  void initializeChannel({required String name, required String description}) {
    _channelName = name;
    _channelDescription = description;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android {
    try {
      return _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> initialize() async {
    if (_initialized) return true;
    try {
      // `@mipmap/ic_launcher` is the app icon this project already ships
      // (`android/app/src/main/AndroidManifest.xml`); a notification with no
      // small icon does not post at all on Android.
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      final android = _android;
      if (android != null && _channelName != null) {
        // Created up front so the channel exists in system settings before the
        // first reminder — a patient who wants to mute reminders should not have
        // to receive one first in order to find the switch.
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            channelId,
            _channelName!,
            description: _channelDescription,
            importance: Importance.high,
          ),
        );
      }
      _initialized = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    try {
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestNotificationsPermission() async {
    try {
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> canScheduleExactAlarms() async {
    try {
      return await _android?.canScheduleExactNotifications() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestExactAlarmsPermission() async {
    try {
      return await _android?.requestExactAlarmsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<int>> pendingIds() async {
    try {
      final pending = await _plugin.pendingNotificationRequests();
      return pending.map((r) => r.id).toList(growable: false);
    } catch (_) {
      return const <int>[];
    }
  }

  @override
  Future<void> cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } catch (_) {
      // Cancelling something that is not pending is a no-op, not a failure.
    }
  }

  @override
  Future<void> cancelAll() async {
    if (_android != null) await _plugin.cancelAll();
  }

  @override
  Future<void> schedule(PlannedReminder reminder, {required bool exact}) async {
    await _plugin.zonedSchedule(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      scheduledDate: reminder.fireAtZoned,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          _channelName ?? channelId,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
        ),
      ),
      // The degrade, in one expression. `inexactAllowWhileIdle` still fires in
      // Doze — it just does not promise the minute.
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: reminder.payload,
    );
  }
}

/// Schedules, re-syncs and cancels the patient's own device reminders.
class NotificationService {
  NotificationService({NotificationGateway? gateway, WumiPrefs? prefs, this.currentOwner})
      : _gateway = gateway ?? LocalNotificationsGateway(),
        _prefs = prefs;

  final NotificationGateway _gateway;
  WumiPrefs? _prefs;

  bool? _available;
  final String? Function()? currentOwner;
  int _generation = 0;
  bool _closing = false;
  Future<void> _writes = Future<void>.value();

  /// Capture before fetching account-specific appointment rows or preferences.
  bool Function() accountGuard() {
    final generation = _generation;
    final owner = currentOwner?.call();
    return () => !_closing && generation == _generation &&
        (currentOwner == null || (owner != null && owner == currentOwner!()));
  }

  Future<T> _serialize<T>(Future<T> Function() work) {
    final result = _writes.then((_) => work());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> clearForSignOut() {
    _closing = true;
    _generation++;
    return _serialize(_gateway.cancelAll);
  }

  void changeAccount() {
    final cleanup = clearForSignOut();
    _closing = false;
    // A subsequent resync also removes obsolete scheduled reminders.
    unawaited(cleanup.catchError((Object _) {}));
  }

  /// Loads tzdata + the plugin exactly once. Safe to call on every path.
  ///
  /// `AppointmentTimeFormat.ensureInitialized` is what loads the IANA database;
  /// calling it here rather than duplicating `tz.initializeTimeZones()` keeps
  /// ONE initialiser for the whole feature, so a screen and a background sweep
  /// can never end up with different tzdata state.
  Future<bool> ensureInitialized(AppLocalizations l10n) async {
    if (_available != null) return _available!;
    AppointmentTimeFormat.ensureInitialized();
    final gateway = _gateway;
    if (gateway is LocalNotificationsGateway) {
      gateway.initializeChannel(
        name: l10n.reminderChannelName,
        description: l10n.reminderChannelDescription,
      );
    }
    _available = await gateway.initialize();
    return _available!;
  }

  /// Has the Android 13+ prompt been shown at least once?
  ///
  /// Guarded, and it defaults to **false** on any failure. If SharedPreferences
  /// is unavailable, an unguarded read would throw out of [readPermission], the
  /// ladder provider would go to error, and the card would render NOTHING —
  /// leaving the patient with no statement at all about whether a reminder can
  /// reach them, which is the one thing this screen exists to tell them.
  ///
  /// False (= "not yet asked") is the safer of the two defaults because it
  /// offers the button that can still WORK: running the system prompt is
  /// harmless if it turns out to be spent, whereas defaulting to "blocked"
  /// would send a never-prompted patient into system settings for nothing.
  Future<bool> _hasRequestedNotifications() async {
    try {
      final prefs = _prefs ??= await WumiPrefs.load();
      return prefs.getBool(WumiPrefs.kNotificationsRequested);
    } catch (_) {
      return false;
    }
  }

  /// Records that the prompt has been shown. Guarded for the same reason: a
  /// failure here costs the notRequested/blocked distinction on the next read,
  /// never the prompt itself.
  Future<void> _markNotificationsRequested() async {
    try {
      final prefs = _prefs ??= await WumiPrefs.load();
      await prefs.setBool(WumiPrefs.kNotificationsRequested, true);
    } catch (_) {
      // Non-fatal — see above.
    }
  }

  /// Which rung of the ladder this device is currently on.
  ///
  /// The `notRequested` / `blocked` distinction is NOT available from the
  /// platform — Android reports both as "notifications are not enabled" — so it
  /// is carried by a persisted "we have asked at least once" flag. Without it
  /// the screen would show "Allow notifications" to someone whose only remaining
  /// path is system settings, and the button would do nothing when tapped.
  Future<ReminderPermission> readPermission(AppLocalizations l10n) async {
    if (!await ensureInitialized(l10n)) return ReminderPermission.unsupported;

    if (await _gateway.areNotificationsEnabled()) {
      return await _gateway.canScheduleExactAlarms()
          ? ReminderPermission.granted
          : ReminderPermission.exactAlarmsRefused;
    }
    return await _hasRequestedNotifications()
        ? ReminderPermission.blocked
        : ReminderPermission.notRequested;
  }

  /// Runs the Android 13+ `POST_NOTIFICATIONS` prompt and records that we asked.
  ///
  /// The flag is written whether or not the patient allowed it — "we asked" is
  /// the fact the ladder needs, and a refusal is exactly the case that must not
  /// be mistaken for "not yet asked" on the next open.
  Future<ReminderPermission> requestNotifications(AppLocalizations l10n) async {
    if (!await ensureInitialized(l10n)) return ReminderPermission.unsupported;
    await _gateway.requestNotificationsPermission();
    await _markNotificationsRequested();
    return readPermission(l10n);
  }

  /// Runs the Android 14 exact-alarm prompt (a settings screen, not a dialog).
  ///
  /// A refusal is not an error and produces no error copy: it moves the ladder
  /// to [ReminderPermission.exactAlarmsRefused], which still schedules.
  Future<ReminderPermission> requestExactAlarms(AppLocalizations l10n) async {
    if (!await ensureInitialized(l10n)) return ReminderPermission.unsupported;
    await _gateway.requestExactAlarmsPermission();
    return readPermission(l10n);
  }

  /// Reconciles the OS's pending alarms with what [appointments] × [leadMinutes]
  /// says should exist.
  ///
  /// The sweep, in order:
  /// 1. build the desired plan (pure — [ReminderPlanner.plan]);
  /// 2. read the ids the OS is actually holding;
  /// 3. **cancel every pending id that is not desired** — this is what makes a
  ///    cancelled, rescheduled or now-past appointment stop reminding;
  /// 4. schedule the desired set. An id the OS already holds is REPLACED, so
  ///    step 4 is safe to run over ids that survived step 3.
  ///
  /// ⚠ **Step 3 assumes this service is the only local-notification producer in
  /// the app**, which is true today (`grep -rn "flutter_local_notifications"
  /// lib/` reaches only this file). If a second producer is ever added it must
  /// either route through here or carry a distinguishable payload, and this
  /// sweep must filter on it — otherwise this method will cancel its alarms.
  ///
  /// Never throws. Every failure returns a skipped outcome, because the patient
  /// is not the right person to tell about a background reconcile that will
  /// retry by itself on the next list load.
  Future<ReminderSyncOutcome> resyncFromAppointments({
    required List<Appointment> appointments,
    required List<int> leadMinutes,
    required AppLocalizations l10n,
    DateTime? nowUtc,
    Duration? deviceUtcOffset,
    bool Function()? accountStillActive,
  }) {
    final active = accountStillActive ?? accountGuard();
    return _serialize(() async {
    const changed = ReminderSyncOutcome.skipped('account-changed', permission: ReminderPermission.unsupported);
    if (!active()) return changed;
    try {
      if (!await ensureInitialized(l10n)) {
        return const ReminderSyncOutcome.skipped(
          'notifications-unavailable',
          permission: ReminderPermission.unsupported,
        );
      }
      final permission = await readPermission(l10n);

      final desired = ReminderPlanner.plan(
        appointments: appointments,
        leadMinutes: leadMinutes,
        nowUtc: nowUtc ?? DateTime.now().toUtc(),
        l10n: l10n,
        deviceUtcOffset: deviceUtcOffset,
      );
      final desiredIds = desired.map((r) => r.id).toSet();

      // Stale FIRST. Doing it after scheduling would momentarily hold both the
      // old and the new alarm for a rescheduled appointment.
      var cancelled = 0;
      for (final id in await _gateway.pendingIds()) {
        if (!active()) return changed;
        if (desiredIds.contains(id)) continue;
        await _gateway.cancel(id);
        cancelled++;
      }

      // A blocked or never-requested device cannot post anything, so scheduling
      // would be theatre — but the CANCEL above still runs, because a stale
      // alarm from before the block must not survive a later re-grant.
      if (!permission.canNotify) {
        return ReminderSyncOutcome(
          permission: permission,
          scheduled: 0,
          cancelled: cancelled,
          exact: false,
        );
      }

      final exact = permission.isExact;
      var scheduled = 0;
      for (final reminder in desired) {
        if (!active()) return changed;
        try {
          await _gateway.schedule(reminder, exact: exact);
          scheduled++;
        } catch (_) {
          // One bad reminder must not cost the patient the other four.
        }
      }

      return ReminderSyncOutcome(
        permission: permission,
        scheduled: scheduled,
        cancelled: cancelled,
        exact: exact,
      );
    } catch (_) {
      return const ReminderSyncOutcome.skipped(
        'resync-failed',
        permission: ReminderPermission.unsupported,
      );
    }
    });
  }

  /// Immediately kills every reminder that could exist for [appointmentId].
  ///
  /// Called the moment a cancel succeeds, rather than waiting for the next list
  /// load: if the app is killed in between, a reminder for an appointment the
  /// patient has already cancelled would still ring. The sweep in
  /// [resyncFromAppointments] would eventually remove it, but "eventually" is
  /// not good enough for an alert that says *"You have an appointment
  /// tomorrow"* about a visit that is not happening.
  ///
  /// Sweeps the lead SPACE, not the current selection — a reminder scheduled
  /// under a lead the patient has since switched off is still pending
  /// ([reminderLeadSweepSpace]).
  Future<int> cancelForAppointment(
    String appointmentId,
    AppLocalizations l10n, {
    Iterable<int> currentLeads = const <int>[],
  }) async {
    try {
      if (!await ensureInitialized(l10n)) return 0;
      final pending = (await _gateway.pendingIds()).toSet();
      var cancelled = 0;
      for (final lead in reminderLeadSweepSpace(currentLeads)) {
        final id = reminderNotificationId(appointmentId, lead);
        if (!pending.contains(id)) continue;
        await _gateway.cancel(id);
        cancelled++;
      }
      return cancelled;
    } catch (_) {
      return 0;
    }
  }
}

/// Resolves an [AppLocalizations] with no `BuildContext`.
///
/// The re-sync runs from a provider's `build()`, which has no context — and the
/// alternative (hand-built English strings in the service) would put
/// user-visible copy outside `app_en.arb`, which UI-CONVENTIONS §3.2 forbids and
/// which would silently stop translating the day the app ships a second locale.
///
/// Falls back to the first supported locale when the device's language is not
/// one we ship, which is the same resolution `MaterialApp` performs.
AppLocalizations reminderL10nForDevice() {
  final device = PlatformDispatcher.instance.locale;
  final match = AppLocalizations.supportedLocales.any(
    (l) => l.languageCode == device.languageCode,
  );
  return lookupAppLocalizations(
    match ? Locale(device.languageCode) : AppLocalizations.supportedLocales.first,
  );
}

/// keepAlive: the OS's pending alarms are process-independent state, so the
/// object that reconciles them must not be torn down and rebuilt with every
/// screen — and the initialization it caches (tzdata + the plugin + the channel)
/// is per-process, not per-screen.
@Riverpod(keepAlive: true)
NotificationService notificationService(Ref ref) {
  final auth = ref.watch(supabaseClientProvider).auth;
  final service = NotificationService(currentOwner: () => auth.currentUser?.id);
  ref.listen(localAccountIdProvider, (previous, next) {
    if (previous != next) service.changeAccount();
  });
  if (auth.currentUser == null) service.changeAccount();
  return service;
}
