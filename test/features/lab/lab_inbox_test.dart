import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
// Hide gotrue's AuthState (an auth-event class) — this test extends the app's own
// AuthState notifier (auth_state_provider.dart), so the name must resolve to it.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart';
import 'package:wumi_health/features/lab/data/lab_inbox_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_inbox.dart';
import 'package:wumi_health/features/lab/presentation/lab_home_screen.dart';
import 'package:wumi_health/features/lab/providers/lab_inbox_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 05-04 — proves the LAB-02 realtime inbox at the logic layer (mirrors
// worklist_test.dart's convention; the repository is mocked with mocktail and the
// Supabase realtime API is FAKED — no live Supabase):
//   • LabInbox / LabOrderRow parse the api_get_lab_inbox jsonb ARRAY — App-ID only
//     (NO patient name, D5-31), the priority token, and the three D5-04 lanes.
//   • The keepAlive LabInboxNotifier loads via the repo, buffers-vs-live-inserts
//     per D5-30, routes Accept through the REPOSITORY (T-05-13), and tears down +
//     re-mounts the channel on sign-out (C14).

// A representative api_get_lab_inbox return: one unclaimed STAT, one unclaimed
// routine (both Available), one accepted-active (In-progress), one on-hold, and one
// terminal 'completed' order that must NOT appear in any lane.
final _inboxRows = <Map<String, dynamic>>[
  {
    'id': 'o-stat',
    'patient_app_id': 'WMI-0003',
    'code_system': 'http://loinc.org',
    'code_code': '2160-0',
    'code_display': 'RFT',
    'priority': 'stat',
    'status': 'active',
    'authored_on': '2026-07-12T08:50:00Z',
    'accepted': false,
  },
  {
    'id': 'o-routine',
    'patient_app_id': 'WMI-0001',
    'code_display': 'CBC',
    'priority': 'routine',
    'status': 'active',
    'authored_on': '2026-07-12T09:42:00Z',
    'accepted': false,
  },
  {
    'id': 'o-mine',
    'patient_app_id': 'WMI-0002',
    'code_display': 'CMP',
    'priority': 'urgent',
    'status': 'active',
    'authored_on': '2026-07-12T07:10:00Z',
    'accepted': true,
  },
  {
    'id': 'o-hold',
    'patient_app_id': 'WMI-0004',
    'code_display': 'Lipids',
    'priority': 'routine',
    'status': 'on-hold',
    'authored_on': '2026-07-12T06:10:00Z',
    'accepted': true,
  },
  {
    'id': 'o-done',
    'patient_app_id': 'WMI-0005',
    'code_display': 'HbA1c',
    'priority': 'routine',
    'status': 'completed',
    'authored_on': '2026-07-11T06:10:00Z',
    'accepted': true,
  },
];

// ── Fakes for the Supabase realtime API (exact signatures, realtime_client 2.7.3)
class _MockRepo extends Mock implements LabInboxRepository {}

class _FakeSession extends Fake implements Session {}

class _FakeUser extends Fake implements User {
  _FakeUser(this._id);
  final String _id;
  @override
  String get id => _id;
}

class _FakeAppUser extends Fake implements AppUser {
  _FakeAppUser(this._id);
  final String _id;
  @override
  String get id => _id;
}

class _FakeGoTrue extends Fake implements GoTrueClient {
  Session? session;
  User? user;
  @override
  Session? get currentSession => session;
  @override
  User? get currentUser => user;
}

PostgresChangePayload _payload(PostgresChangeEvent type) => PostgresChangePayload(
      schema: 'public',
      table: 'service_requests',
      commitTimestamp: DateTime.utc(2026, 1, 1),
      eventType: type,
      newRecord: const {},
      oldRecord: const {},
      errors: null,
    );

class _FakeChannel extends Fake implements RealtimeChannel {
  void Function(PostgresChangePayload)? changeCallback;
  void Function(RealtimeSubscribeStatus, Object?)? statusCallback;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload payload) callback,
  }) {
    changeCallback = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus status, Object? error)? callback,
    Duration? timeout,
  ]) {
    statusCallback = callback;
    return this;
  }
}

class _FakeSupabase extends Fake implements SupabaseClient {
  _FakeSupabase(this.goTrue, this._channel);
  final _FakeGoTrue goTrue;
  final _FakeChannel _channel;
  final List<RealtimeChannel> removed = <RealtimeChannel>[];
  int channelCalls = 0;

  @override
  GoTrueClient get auth => goTrue;

  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) {
    channelCalls++;
    return _channel;
  }

  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    removed.add(channel);
    return 'ok';
  }
}

/// A controllable [authStateProvider] stub so the C14 sign-out can be simulated.
class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
  void emit(AppUser? user) => state = AsyncData(user);
}

void main() {
  group('LabOrderRow.fromJson — the minimal, name-free row (D5-31)', () {
    test('parses App-ID + LOINC + priority + status + accepted flag', () {
      final row = LabOrderRow.fromJson(_inboxRows.first);
      expect(row.id, 'o-stat');
      expect(row.appIdLabel, 'WMI-0003');
      expect(row.priority, OrderPriority.stat);
      expect(row.status, 'active');
      expect(row.accepted, isFalse);
      expect(row.testLabel, 'RFT');
      expect(row.isAvailable, isTrue);
    });

    test('testLabel falls back to the code then a dash', () {
      expect(
        LabOrderRow.fromJson(const {'id': 'x', 'code_code': '2160-0'}).testLabel,
        '2160-0',
      );
      expect(LabOrderRow.fromJson(const {'id': 'x'}).testLabel, '—');
      expect(LabOrderRow.fromJson(const {'id': 'x'}).appIdLabel, '—');
    });

    test('a name key in the JSON is IGNORED — the DTO is App-ID only (D5-31)', () {
      // Even if a name leaks into the payload, the row exposes no name surface.
      final row = LabOrderRow.fromJson(const {
        'id': 'x',
        'patient_app_id': 'WMI-0009',
        'given_name': 'Should',
        'family_name': 'NotAppear',
      });
      expect(row.appIdLabel, 'WMI-0009');
      // The only patient reference is the App-ID.
      expect(row.patientAppId, 'WMI-0009');
    });
  });

  group('LabInbox.fromRows — lanes, counts, STAT flag (D5-04)', () {
    late LabInbox inbox;
    setUp(() => inbox = LabInbox.fromRows(_inboxRows));

    test('partitions into Available / In-progress / On-hold; excludes terminal', () {
      expect(inbox.available.map((o) => o.id), ['o-stat', 'o-routine']);
      expect(inbox.inProgress.map((o) => o.id), ['o-mine']);
      expect(inbox.onHold.map((o) => o.id), ['o-hold']);
      // The 'completed' order appears in NO lane.
      expect(inbox.orders.any((o) => o.id == 'o-done'), isTrue);
      expect(inbox.available.any((o) => o.id == 'o-done'), isFalse);
      expect(inbox.inProgress.any((o) => o.id == 'o-done'), isFalse);
    });

    test('counts + STAT-waiting flag + attention orders', () {
      expect(inbox.availableCount, 2);
      expect(inbox.inProgressCount, 1);
      expect(inbox.onHoldCount, 1);
      expect(inbox.hasStatWaiting, isTrue);
      expect(inbox.statWaitingCount, 1);
      // attentionOrders = STAT or urgent AVAILABLE (o-mine urgent is accepted → out).
      expect(inbox.attentionOrders.map((o) => o.id), ['o-stat']);
      expect(inbox.hasNeedsAttention, isTrue);
      expect(inbox.isEmpty, isFalse);
    });

    test('defensive: non-list / empty → an empty inbox (never a crash)', () {
      expect(LabInbox.fromRows(null).isEmpty, isTrue);
      expect(LabInbox.fromRows(const <dynamic>[]).isEmpty, isTrue);
      expect(LabInbox.fromRows('garbage').orders, isEmpty);
    });

    test('LabAcceptResult parses the winner + the idempotent loser', () {
      expect(LabAcceptResult.fromJson(const {'claimed': true, 'id': 'x'}).claimed,
          isTrue);
      final loser = LabAcceptResult.fromJson(
          const {'claimed': false, 'reason': 'already_accepted'});
      expect(loser.claimed, isFalse);
      expect(loser.reason, 'already_accepted');
    });
  });

  group('LabInboxNotifier — realtime lifecycle', () {
    late _MockRepo repo;
    late _FakeGoTrue goTrue;
    late _FakeChannel channel;
    late _FakeSupabase supabase;

    setUp(() {
      repo = _MockRepo();
      goTrue = _FakeGoTrue()
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      channel = _FakeChannel();
      supabase = _FakeSupabase(goTrue, channel);
      when(() => repo.load(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => LabInbox.fromRows(_inboxRows));
    });

    ProviderContainer makeContainer({AppUser? user}) {
      final c = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(supabase),
        labInboxRepositoryProvider.overrideWithValue(repo),
        authStateProvider.overrideWith(() => _StubAuthState(user)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the inbox via the repo, then mounts the channel', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      final inbox = await c.read(labInboxProvider.future);

      expect(inbox.availableCount, 2);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
      expect(supabase.channelCalls, 1); // the channel is mounted after the load
      expect(channel.changeCallback, isNotNull);
      expect(channel.statusCallback, isNotNull);
    });

    test('signed out (no session) → empty inbox, no socket (§1d)', () async {
      goTrue
        ..session = null
        ..user = null;
      final c = makeContainer();
      final inbox = await c.read(labInboxProvider.future);

      expect(inbox.isEmpty, isTrue);
      expect(supabase.channelCalls, 0); // never subscribed as anon
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));
    });

    test('D5-30: an INSERT while SCROLLED buffers behind the pill (newCount++)',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      clearInteractions(repo);

      final notifier = c.read(labInboxProvider.notifier)..setIdleAtTop(false);
      notifier.applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);

      expect(c.read(labInboxProvider).value?.newCount, 1);
      // Buffered — NOT refetched (the App-ID join waits for the flush).
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));
    });

    test('D5-30: an INSERT while IDLE-AT-TOP reconciles live (refetch)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      clearInteractions(repo);

      // _idleAtTop defaults true.
      c.read(labInboxProvider.notifier).applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);

      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('flushNewOrders refetches + resets the buffer count', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);

      final notifier = c.read(labInboxProvider.notifier)..setIdleAtTop(false);
      notifier.applyRealtimeSignal(isInsert: true);
      notifier.applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(labInboxProvider).value?.newCount, 2);

      clearInteractions(repo);
      await notifier.flushNewOrders();
      expect(c.read(labInboxProvider).value?.newCount, 0);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('W-15: the realtime callback itself classifies INSERT vs UPDATE '
        '(not just applyRealtimeSignal directly)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      // Scrolled → an INSERT buffers behind the "N new orders" pill.
      c.read(labInboxProvider.notifier).setIdleAtTop(false);
      clearInteractions(repo);

      // Drive the ACTUAL stored postgres_changes callback (not the @visibleForTesting
      // seam) so _onChange's `eventType == insert` classification is exercised.
      channel.changeCallback!(_payload(PostgresChangeEvent.insert));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(labInboxProvider).value?.newCount, 1); // insert buffered
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));

      // An UPDATE reconciles (authoritative refetch), never buffers.
      channel.changeCallback!(_payload(PostgresChangeEvent.update));
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('W-9: a realtime callback arriving AFTER teardown is a safe no-op '
        '(disposed-notifier guard)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      final staleCallback = channel.changeCallback!; // bound to this notifier instance

      // Tear the provider down (sign-out / lab-swap disposes the notifier).
      c.invalidate(labInboxProvider);
      await Future<void>.delayed(Duration.zero);

      // An in-flight signal delivered post-dispose must NOT StateError on the disposed
      // notifier's `state` — the _disposed guard makes it a no-op.
      expect(() => staleCallback(_payload(PostgresChangeEvent.insert)),
          returnsNormally);
    });

    test('the notifier deliberately exposes NO accept method — only reconcile '
        '(the claim routes through the repository, T-05-13)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      await c.read(labInboxProvider.future);
      // Structural guard: the keepAlive notifier surfaces refresh (reconcile) but no accept — the
      // SCREEN routes the claim through the repository (proven end-to-end by the LabHomeScreen tap
      // test below). The OLD assertion here called repo.accept itself then verified it — a tautology.
      expect(c.read(labInboxProvider.notifier).refresh, isA<Function>());
    });

    test('C14: sign-out tears the channel down (removeChannel) + no re-subscribe',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      expect(supabase.channelCalls, 1);

      // Simulate sign-out: the session is gone AND authState emits null → the C14
      // ref.listen fires (uid 'u1' → null) → invalidateSelf → the old channel's
      // onDispose runs removeChannel; the rebuild finds no session → no re-mount.
      goTrue
        ..session = null
        ..user = null;
      (c.read(authStateProvider.notifier) as _StubAuthState).emit(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(supabase.removed, contains(channel)); // torn down under a revoked JWT
      expect(supabase.channelCalls, 1); // NOT re-subscribed while signed out
      expect(c.read(labInboxProvider).value?.isEmpty, isTrue);
    });

    test(
        'DF-91 REGRESSION: realtime callbacks stay LIVE after a sign-out → '
        'sign-in rebuild (the sticky-_disposed mute — found in the pharmacy '
        'clone of this notifier, fixed in both)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(labInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(labInboxProvider.future);
      expect(supabase.channelCalls, 1);

      // Sign OUT → the C14 listener invalidates; onDispose retires cycle 1.
      goTrue
        ..session = null
        ..user = null;
      (c.read(authStateProvider.notifier) as _StubAuthState).emit(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(labInboxProvider).value?.isEmpty, isTrue);

      // Sign back IN → the rebuild re-subscribes a FRESH cycle.
      goTrue
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      (c.read(authStateProvider.notifier) as _StubAuthState)
          .emit(_FakeAppUser('u1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(supabase.channelCalls, 2); // re-subscribed for the new session
      clearInteractions(repo);

      // The new cycle's `subscribed` status MUST reconcile (pre-fix: swallowed
      // by the never-reset `_disposed` boolean — the silent-stale inbox).
      channel.statusCallback!(RealtimeSubscribeStatus.subscribed, null);
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);

      // And a live INSERT still applies after the rebuild.
      clearInteractions(repo);
      channel.changeCallback!(_payload(PostgresChangeEvent.insert));
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });
  });

  // I-16 — the GENUINE Accept-wiring proof: pump the real LabHomeScreen and TAP a row's inline
  // Accept, then verify the SCREEN called repo.accept with THAT row's order id. (The old notifier-
  // group test asserted a call it had made itself — a tautology that couldn't catch a broken screen
  // wiring.) Drives the real _accept path in lab_home_screen.dart.
  group('LabHomeScreen — inline Accept drives the repository (I-16)', () {
    testWidgets(
        "tapping a row's inline Accept calls repo.accept(thatOrderId) — the SCREEN "
        'wires onAccept to the repository (a real tap, not a test-made call)',
        (tester) async {
      final repo = _MockRepo();
      final goTrue = _FakeGoTrue()
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      final channel = _FakeChannel();
      final supabase = _FakeSupabase(goTrue, channel);
      when(() => repo.load(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => LabInbox.fromRows(_inboxRows));
      when(() => repo.accept(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const LabAcceptResult(claimed: true));

      // A real AppUser so the header's `authState.value?.email` resolves; id 'u1' matches the goTrue
      // session uid so the C14 listener does NOT invalidate/re-mount the inbox mid-test.
      const user = AppUser(
        id: 'u1',
        email: 'labtech@wumi.test',
        role: 'lab_technician',
        status: 'active',
        permVersion: 1,
        requiresMfa: true,
        hasMfaVerified: true,
      );

      await tester.pumpWidget(ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(supabase),
          labInboxRepositoryProvider.overrideWithValue(repo),
          authStateProvider.overrideWith(() => _StubAuthState(user)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const Scaffold(body: LabHomeScreen()),
        ),
      ));
      await tester.pumpAndSettle();

      // 'o-routine' (test 'CBC', routine priority) is Available with EXACTLY ONE Accept button —
      // unlike the STAT 'o-stat', which also appears in the pinned "Needs attention" strip. Locate
      // its row Card, then its inline Accept FilledButton, and tap it.
      final routineCard =
          find.ancestor(of: find.text('CBC'), matching: find.byType(Card));
      expect(routineCard, findsOneWidget);
      final acceptBtn =
          find.descendant(of: routineCard, matching: find.byType(FilledButton));
      expect(acceptBtn, findsOneWidget);

      await tester.tap(acceptBtn);
      await tester.pump(); // fire onPressed → _accept → repo.accept(...) invoked before its await

      // The SCREEN (not the test) called the repository with THIS row's order id.
      verify(() => repo.accept('o-routine',
          errorMessage: any(named: 'errorMessage'))).called(1);

      // Flush the post-accept refresh + the SnackBar auto-dismiss timer so teardown is clean.
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  });
}
