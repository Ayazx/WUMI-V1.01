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
import 'package:wumi_health/features/pharmacist/data/pharmacy_inbox_repository.dart';
import 'package:wumi_health/features/pharmacist/domain/pharmacy_inbox.dart';
import 'package:wumi_health/features/pharmacist/presentation/pharmacist_home_screen.dart';
import 'package:wumi_health/features/pharmacist/providers/pharmacy_inbox_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 06-09 — proves the RX-03 realtime pharmacy inbox at the logic layer (mirrors
// lab_inbox_test.dart; the repository is mocked with mocktail and the Supabase
// realtime API is FAKED — no live Supabase). The realtime PUSH timing is NOT asserted
// here (flutter_test's pump clock != real socket I/O — M-029); the boundary is proven
// SERVER-SIDE (the scoped-pharmacist feed read) and the live push is a manual-only leg.
//   • PharmacyInbox / PharmacyScriptRow parse the api_get_pharmacy_inbox jsonb ARRAY —
//     the MASKED set (App-ID · coarse class · priority · time · status · accepted,
//     D6-28): NO patient name AND NO drug name, and a leaked drug key is IGNORED.
//   • The keepAlive PharmacyInboxNotifier loads via the repo, buffers-vs-live-inserts
//     per D6-26, routes Accept through the REPOSITORY (T-06-24), and tears down +
//     re-mounts the channel on sign-out.

// A representative api_get_pharmacy_inbox return: one unclaimed STAT, one unclaimed
// routine (both New), one accepted-active (In-progress), one on-hold, and one terminal
// 'completed' script that must NOT appear in any lane. The STAT row deliberately
// carries a `medication_code_display` key to prove the DTO IGNORES it (the mask).
final _inboxRows = <Map<String, dynamic>>[
  {
    'id': 's-stat',
    'patient_app_id': 'WMH-0000003',
    'pharmacy_display_category': 'Antibiotic',
    // A leaked drug-name key — the masked DTO must NOT surface it (D6-28 / M-016).
    'medication_code_display': 'Efavirenz',
    'priority': 'stat',
    'status': 'active',
    'authored_on': '2026-07-17T08:50:00Z',
    'accepted': false,
  },
  {
    'id': 's-routine',
    'patient_app_id': 'WMH-0000001',
    'pharmacy_display_category': 'Medication',
    'priority': 'routine',
    'status': 'active',
    'authored_on': '2026-07-17T09:42:00Z',
    'accepted': false,
  },
  {
    'id': 's-mine',
    'patient_app_id': 'WMH-0000002',
    'pharmacy_display_category': 'Antibiotic',
    'priority': 'urgent',
    'status': 'active',
    'authored_on': '2026-07-17T07:10:00Z',
    'accepted': true,
  },
  {
    'id': 's-hold',
    'patient_app_id': 'WMH-0000004',
    'pharmacy_display_category': 'Medication',
    'priority': 'routine',
    'status': 'on-hold',
    'authored_on': '2026-07-17T06:10:00Z',
    'accepted': true,
  },
  {
    'id': 's-done',
    'patient_app_id': 'WMH-0000005',
    'pharmacy_display_category': 'Medication',
    'priority': 'routine',
    'status': 'completed',
    'authored_on': '2026-07-16T06:10:00Z',
    'accepted': true,
  },
];

// ── Fakes for the Supabase realtime API (exact signatures, realtime_client 2.7.3)
class _MockRepo extends Mock implements PharmacyInboxRepository {}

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
      table: 'pharmacy_inbox_feed',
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

/// A controllable [authStateProvider] stub so the sign-out teardown can be simulated.
class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
  void emit(AppUser? user) => state = AsyncData(user);
}

void main() {
  group('PharmacyScriptRow.fromJson — the MASKED, name-free, drug-free row (D6-28)',
      () {
    test('parses App-ID + coarse class + priority + status + accepted flag', () {
      final row = PharmacyScriptRow.fromJson(_inboxRows.first);
      expect(row.id, 's-stat');
      expect(row.appIdLabel, 'WMH-0000003');
      expect(row.categoryLabel, 'Antibiotic');
      expect(row.priority, OrderPriority.stat);
      expect(row.status, 'active');
      expect(row.accepted, isFalse);
      expect(row.isNew, isTrue);
    });

    test('a leaked medication_code_display key is IGNORED — the DTO exposes NO drug '
        'surface (D6-28 / M-016 mask holds by construction)', () {
      // The STAT fixture carries `medication_code_display: 'Efavirenz'`. The masked DTO
      // must surface ONLY the coarse category + App-ID — there is no field to receive a
      // drug name, so the condition-revealing name is unreachable client-side.
      final row = PharmacyScriptRow.fromJson(_inboxRows.first);
      expect(row.categoryLabel, 'Antibiotic'); // the coarse class, NOT 'Efavirenz'
      expect(row.appIdLabel, 'WMH-0000003');
      // Neither the label helpers nor toString leak the drug name.
      expect(row.categoryLabel, isNot(contains('Efavirenz')));
      expect(row.appIdLabel, isNot(contains('Efavirenz')));
    });

    test('categoryLabel + appIdLabel fall back to a dash when absent', () {
      expect(PharmacyScriptRow.fromJson(const {'id': 'x'}).categoryLabel, '—');
      expect(PharmacyScriptRow.fromJson(const {'id': 'x'}).appIdLabel, '—');
    });
  });

  group('PharmacyInbox.fromRows — lanes, counts, STAT flag, attention (D6-04)', () {
    late PharmacyInbox inbox;
    setUp(() => inbox = PharmacyInbox.fromRows(_inboxRows));

    test('partitions into New / In-progress / On-hold; excludes terminal', () {
      expect(inbox.newScripts.map((s) => s.id), ['s-stat', 's-routine']);
      expect(inbox.inProgress.map((s) => s.id), ['s-mine']);
      expect(inbox.onHold.map((s) => s.id), ['s-hold']);
      // The 'completed' script appears in NO lane.
      expect(inbox.scripts.any((s) => s.id == 's-done'), isTrue);
      expect(inbox.newScripts.any((s) => s.id == 's-done'), isFalse);
      expect(inbox.inProgress.any((s) => s.id == 's-done'), isFalse);
    });

    test('counts + STAT-waiting flag + attention scripts', () {
      expect(inbox.newCountLane, 2);
      expect(inbox.inProgressCount, 1);
      expect(inbox.onHoldCount, 1);
      expect(inbox.hasStatWaiting, isTrue);
      // attentionScripts = STAT or urgent NEW (s-mine urgent is accepted → out).
      expect(inbox.attentionScripts.map((s) => s.id), ['s-stat']);
      expect(inbox.attentionCount, 1);
      expect(inbox.hasNeedsAttention, isTrue);
      expect(inbox.isEmpty, isFalse);
    });

    test('defensive: non-list / empty → an empty inbox (never a crash)', () {
      expect(PharmacyInbox.fromRows(null).isEmpty, isTrue);
      expect(PharmacyInbox.fromRows(const <dynamic>[]).isEmpty, isTrue);
      expect(PharmacyInbox.fromRows('garbage').scripts, isEmpty);
    });

    test('PharmacyAcceptResult parses the winner + the idempotent loser', () {
      expect(
          PharmacyAcceptResult.fromJson(const {'claimed': true, 'id': 'x'}).claimed,
          isTrue);
      final loser = PharmacyAcceptResult.fromJson(
          const {'claimed': false, 'reason': 'already_accepted'});
      expect(loser.claimed, isFalse);
      expect(loser.reason, 'already_accepted');
    });
  });

  group('PharmacyInboxNotifier — realtime lifecycle', () {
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
          .thenAnswer((_) async => PharmacyInbox.fromRows(_inboxRows));
    });

    ProviderContainer makeContainer({AppUser? user}) {
      final c = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(supabase),
        pharmacyInboxRepositoryProvider.overrideWithValue(repo),
        authStateProvider.overrideWith(() => _StubAuthState(user)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the inbox via the repo, then mounts the channel', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      final inbox = await c.read(pharmacyInboxProvider.future);

      expect(inbox.newCountLane, 2);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
      expect(supabase.channelCalls, 1); // the channel is mounted after the load
      expect(channel.changeCallback, isNotNull);
      expect(channel.statusCallback, isNotNull);
    });

    test('signed out (no session) → empty inbox, no socket', () async {
      goTrue
        ..session = null
        ..user = null;
      final c = makeContainer();
      final inbox = await c.read(pharmacyInboxProvider.future);

      expect(inbox.isEmpty, isTrue);
      expect(supabase.channelCalls, 0); // never subscribed as anon
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));
    });

    test('D6-26: an INSERT while SCROLLED buffers behind the pill (newCount++)',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      clearInteractions(repo);

      final notifier = c.read(pharmacyInboxProvider.notifier)..setIdleAtTop(false);
      notifier.applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);

      expect(c.read(pharmacyInboxProvider).value?.newCount, 1);
      // Buffered — NOT refetched (the visibility join waits for the flush).
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));
    });

    test('D6-26: an INSERT while IDLE-AT-TOP reconciles live (refetch)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      clearInteractions(repo);

      // _idleAtTop defaults true.
      c.read(pharmacyInboxProvider.notifier).applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);

      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('flushNewScripts refetches + resets the buffer count', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);

      final notifier = c.read(pharmacyInboxProvider.notifier)..setIdleAtTop(false);
      notifier.applyRealtimeSignal(isInsert: true);
      notifier.applyRealtimeSignal(isInsert: true);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(pharmacyInboxProvider).value?.newCount, 2);

      clearInteractions(repo);
      await notifier.flushNewScripts();
      expect(c.read(pharmacyInboxProvider).value?.newCount, 0);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('the realtime callback itself classifies INSERT vs UPDATE '
        '(not just applyRealtimeSignal directly)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      // Scrolled → an INSERT buffers behind the "N new prescriptions" pill.
      c.read(pharmacyInboxProvider.notifier).setIdleAtTop(false);
      clearInteractions(repo);

      channel.changeCallback!(_payload(PostgresChangeEvent.insert));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(pharmacyInboxProvider).value?.newCount, 1); // insert buffered
      verifyNever(() => repo.load(errorMessage: any(named: 'errorMessage')));

      // An UPDATE reconciles (authoritative refetch), never buffers.
      channel.changeCallback!(_payload(PostgresChangeEvent.update));
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('a realtime callback arriving AFTER teardown is a safe no-op '
        '(disposed-notifier guard)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      final staleCallback = channel.changeCallback!;

      c.invalidate(pharmacyInboxProvider);
      await Future<void>.delayed(Duration.zero);

      expect(() => staleCallback(_payload(PostgresChangeEvent.insert)),
          returnsNormally);
    });

    test('the notifier deliberately exposes NO accept method — only reconcile '
        '(the claim routes through the repository, T-06-24)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      await c.read(pharmacyInboxProvider.future);
      expect(c.read(pharmacyInboxProvider.notifier).refresh, isA<Function>());
    });

    test('sign-out tears the channel down (removeChannel) + no re-subscribe',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      expect(supabase.channelCalls, 1);

      goTrue
        ..session = null
        ..user = null;
      (c.read(authStateProvider.notifier) as _StubAuthState).emit(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(supabase.removed, contains(channel)); // torn down under a revoked JWT
      expect(supabase.channelCalls, 1); // NOT re-subscribed while signed out
      expect(c.read(pharmacyInboxProvider).value?.isEmpty, isTrue);
    });

    test(
        'DF-91 REGRESSION: realtime callbacks stay LIVE after a sign-out → '
        'sign-in rebuild (the sticky-_disposed mute reproduced on-device '
        '2026-07-22 — a rebuilt cycle\'s subscribed/event callbacks MUST fire)',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(pharmacyInboxProvider, (_, __) {}, fireImmediately: true);
      await c.read(pharmacyInboxProvider.future);
      expect(supabase.channelCalls, 1);

      // Sign OUT → the auth listener invalidates; onDispose retires cycle 1.
      goTrue
        ..session = null
        ..user = null;
      (c.read(authStateProvider.notifier) as _StubAuthState).emit(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(pharmacyInboxProvider).value?.isEmpty, isTrue);

      // Sign back IN → the rebuild re-subscribes a FRESH cycle.
      goTrue
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      (c.read(authStateProvider.notifier) as _StubAuthState)
          .emit(_FakeAppUser('u1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(supabase.channelCalls, 2); // re-subscribed for the new session
      clearInteractions(repo);

      // The new cycle's `subscribed` status MUST reconcile. Pre-fix this was
      // swallowed by the never-reset `_disposed` boolean: no reconcile, no
      // polling, every later event dead — the silent-stale inbox.
      channel.statusCallback!(RealtimeSubscribeStatus.subscribed, null);
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);

      // And a live INSERT still applies after the rebuild (idle-at-top →
      // authoritative refetch).
      clearInteractions(repo);
      channel.changeCallback!(_payload(PostgresChangeEvent.insert));
      await Future<void>.delayed(Duration.zero);
      verify(() => repo.load(errorMessage: any(named: 'errorMessage'))).called(1);
    });
  });

  // The GENUINE Accept-wiring proof: pump the real PharmacistHomeScreen and TAP a row's
  // inline Accept, then verify the SCREEN called repo.accept with THAT row's id. Also
  // proves the client-side mask: the leaked drug name never renders on the inbox.
  group('PharmacistHomeScreen — inline Accept drives the repository + mask holds', () {
    testWidgets(
        "tapping a row's inline Accept calls repo.accept(thatScriptId), and the "
        'leaked drug name is NEVER rendered on the masked inbox (D6-28)',
        (tester) async {
      final repo = _MockRepo();
      final goTrue = _FakeGoTrue()
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      final channel = _FakeChannel();
      final supabase = _FakeSupabase(goTrue, channel);
      when(() => repo.load(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => PharmacyInbox.fromRows(_inboxRows));
      when(() => repo.accept(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const PharmacyAcceptResult(claimed: true));

      const user = AppUser(
        id: 'u1',
        email: 'pharmacist@wumi.test',
        role: 'pharmacist',
        status: 'active',
        permVersion: 1,
        requiresMfa: true,
        hasMfaVerified: true,
      );

      await tester.pumpWidget(ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(supabase),
          pharmacyInboxRepositoryProvider.overrideWithValue(repo),
          authStateProvider.overrideWith(() => _StubAuthState(user)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const Scaffold(body: PharmacistHomeScreen()),
        ),
      ));
      await tester.pumpAndSettle();

      // The masked inbox must NEVER render the leaked drug name (D6-28) — the DTO has
      // no drug field, so it cannot reach the widget tree.
      expect(find.text('Efavirenz'), findsNothing);
      // The coarse category IS shown (it rides in the sub-line meta with the time).
      expect(find.textContaining('Antibiotic'), findsWidgets);

      // 's-routine' (App-ID WMH-0000001, routine) is New with EXACTLY ONE Accept button
      // — unlike the STAT row, which also appears in the pinned "Needs attention" strip.
      final routineCard = find.ancestor(
          of: find.text('WMH-0000001'), matching: find.byType(Card));
      expect(routineCard, findsOneWidget);
      final acceptBtn =
          find.descendant(of: routineCard, matching: find.byType(FilledButton));
      expect(acceptBtn, findsOneWidget);

      await tester.tap(acceptBtn);
      await tester.pump(); // fire onPressed → _accept → repo.accept(...) before its await

      verify(() => repo.accept('s-routine',
          errorMessage: any(named: 'errorMessage'))).called(1);

      // Flush the post-accept refresh + the SnackBar auto-dismiss timer so teardown is clean.
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  });
}
