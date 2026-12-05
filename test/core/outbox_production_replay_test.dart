import 'dart:async';
// MILESTONE 003 / QA — the PRODUCTION replay path, not a simulated guard.
//
// Drives the real outboxReplayServiceProvider notifier with a mocked Supabase client whose rpc()
// records every call. This is the callback in lib/core/outbox/outbox_provider.dart, so removing
// the real verdict branch, the mark-applied call, or the target RPC call makes this test fail.

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/core/outbox/outbox_provider.dart';

class _MockClient extends Mock implements SupabaseClient {
  final List<Invocation> calls = <Invocation>[];
}

class _MockAuth extends Mock implements GoTrueClient {}
class _MockSession extends Mock implements Session {}
class _MockUser extends Mock implements User {}

class _FakeBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeBuilder(this.future, {this.onHeader});
  final Future<dynamic> future;
  final void Function(String, String)? onHeader;

  @override
  PostgrestFilterBuilder<dynamic> setHeader(String name, String value) {
    onHeader?.call(name, value);
    return this;
  }

  @override
  Future<R> then<R>(FutureOr<R> Function(dynamic) onValue, {Function? onError}) =>
      future.then(onValue, onError: onError);
  @override
  Future<dynamic> catchError(Function onError, {bool Function(Object)? test}) =>
      future.catchError(onError, test: test);
  @override
  Stream<dynamic> asStream() => future.asStream();
  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      future.whenComplete(action);
  @override
  Future<dynamic> timeout(Duration timeLimit,
          {FutureOr<dynamic> Function()? onTimeout}) =>
      future.timeout(timeLimit, onTimeout: onTimeout);
}

const _channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
const _events = EventChannel('dev.fluttercommunity.plus/connectivity_status');
final SecretKey _key = SecretKey(List<int>.generate(32, (i) => (i * 7 + 3) & 0xff));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel, (call) async => call.method == 'check' ? ['wifi'] : null);
    binding.defaultBinaryMessenger.setMockStreamHandler(
      _events,
      MockStreamHandler.inline(onListen: (_, __) {}, onCancel: (_) {}),
    );
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    binding.defaultBinaryMessenger.setMockStreamHandler(_events, null);
  });

  Future<(ProviderContainer, OutboxDatabase, _MockClient)> setup(
      Map<String, dynamic> verdict) async {
    final db = OutboxDatabase.forTesting(NativeDatabase.memory(logStatements: false),
        cipherKey: _key);
    final client = _MockClient();
    when(() => client.rpc(any(), params: any(named: 'params')))
        .thenAnswer((i) {
      client.calls.add(i);
      final name = i.positionalArguments.first as String;
      if (name == 'api_replay_outbox_write') {
        return _FakeBuilder(Future.value(verdict));
      }
      return _FakeBuilder(Future.value({'status': 'applied', 'ok': true}));
    });
    final c = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(client),
      outboxDatabaseProvider.overrideWith((ref) {
        ref.onDispose(db.close);
        return db;
      }),
    ]);
    addTearDown(c.dispose);
    return (c, db, client);
  }

  Future<int> enqueue(OutboxDatabase db, String key, int baseline) => db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: key,
        operation: 'api_save_patient_identity',
        payload: jsonEncode({'p_patient_id': 'patient-a', '_patient_id': 'patient-a'}),
        baseVersion: baseline,
      );

  test('a session switch while the replay guard is pending cannot submit the previous payload', () async {
    String? actor = 'first';
    final db = OutboxDatabase.forTesting(NativeDatabase.memory(), cipherKey: _key,
        ownerId: actor, currentUserId: () => actor);
    final client = _MockClient();
    final auth = _MockAuth();
    final session = _MockSession();
    final user = _MockUser();
    when(() => client.auth).thenReturn(auth);
    when(() => auth.currentSession).thenReturn(session);
    when(() => session.user).thenReturn(user);
    when(() => session.accessToken).thenReturn('synthetic-first-session');
    when(() => user.id).thenAnswer((_) => actor!);
    final dispatched = Completer<void>();
    final guard = Completer<Map<String, dynamic>>();
    final operations = <String>[];
    final headers = <String, String>{};
    when(() => client.rpc(any(), params: any(named: 'params'))).thenAnswer((call) {
      operations.add(call.positionalArguments.first as String);
      dispatched.complete();
      return _FakeBuilder(guard.future, onHeader: (name, value) => headers[name] = value);
    });
    final c = ProviderContainer(overrides: [
      supabaseClientProvider.overrideWithValue(client),
      outboxDatabaseProvider.overrideWithValue(db),
    ]);
    addTearDown(() async { c.dispose(); await db.close(); });
    await enqueue(db, 'owner-bound', 7);
    c.read(outboxReplayServiceProvider);
    await dispatched.future.timeout(const Duration(seconds: 10));
    expect(headers['Authorization'], 'Bearer synthetic-first-session');
    actor = 'second';
    guard.complete({'status': 'accepted'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(operations, ['api_replay_outbox_write']);
    expect((await db.select(db.outboxEntries).get()).single.status, 'replaying');
  });

  test('production path: accepted verdict calls target then marks applied (H1)', () async {
    final (c, db, client) = await setup({'status': 'accepted', 'current_version': 42});
    await enqueue(db, 'prod-accepted', 1);
    c.read(outboxReplayServiceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final calls = client.calls.map((i) => i.positionalArguments.first.toString()).join('\n');
    expect(calls, contains('api_replay_outbox_write'));
    expect(calls, contains('api_save_patient_identity'));
    expect(calls, contains('api_mark_outbox_applied'));
    final target = client.calls.firstWhere(
        (i) => i.positionalArguments.first == 'api_save_patient_identity');
    expect((target.namedArguments[#params] as Map<String, dynamic>)['p_base_version'], 1,
        reason: 'R1: target must receive the baseline for compare-and-set');
    expect((await db.select(db.outboxEntries).get()).single.status, 'done');
  });

  test('production path: conflict verdict preserves the row and calls no target', () async {
    final (c, db, client) = await setup({'status': 'outbox_conflict'});
    await enqueue(db, 'prod-conflict', 1);
    c.read(outboxReplayServiceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final calls = client.calls.map((i) => i.positionalArguments.first.toString()).join('\n');
    expect(calls, contains('api_replay_outbox_write'));
    expect(calls, isNot(contains('api_save_patient_identity')));
    expect((await db.select(db.outboxEntries).get()).single.status, 'conflict');
  });

  test('production path: already_recorded skips target but still delegates rebasing', () async {
    final (c, db, client) = await setup({'status': 'already_recorded'});
    await enqueue(db, 'prod-recorded', 1);
    c.read(outboxReplayServiceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final calls = client.calls.map((i) => i.positionalArguments.first.toString()).join('\n');
    expect(calls, contains('api_replay_outbox_write'));
    expect(calls, isNot(contains('api_save_patient_identity')));
  });

  test('production path passes the encrypted baseline to the guard, not a fabricated 0',
      () async {
    final (c, db, client) = await setup({'status': 'accepted'});
    await enqueue(db, 'prod-baseline', 987654321);
    c.read(outboxReplayServiceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final guard = client.calls
        .map((i) => i.namedArguments[#params] as Map<String, dynamic>)
        .firstWhere((p) => p.containsKey('p_base_version'));
    expect(guard['p_base_version'], 987654321);
    expect(guard['p_idempotency_key'], 'prod-baseline');
  });
}
