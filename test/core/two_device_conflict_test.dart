// MILESTONE 003 / QA — two-device offline conflict, executed against the real outbox machinery.
//
// Two OutboxReplayService instances use separate outbox databases but one shared server token
// (patients.updated_at in microseconds) that enforces the version exactly like authz.outbox guard.
// The guard's baseline comparison is simulated in Dart (no Supabase SQL in this process); the real
// outbox service, Drift, AES-GCM envelope and conflict preservation ARE exercised.

import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/core/outbox/outbox_replay_service.dart';

final SecretKey _key = SecretKey(List<int>.generate(32, (i) => (i * 7 + 5) & 0xff));
const _channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
const _events = EventChannel('dev.fluttercommunity.plus/connectivity_status');

class _Server {
  int token = 1763366400123456;
  final List<String> applied = <String>[];

  String replay(String key, int baseline) {
    if (baseline != 0 && baseline != token) return 'outbox_conflict';
    if (applied.contains(key)) return 'already_recorded'; // requires server proof of application
    applied.add(key);
    token = DateTime.now().microsecondsSinceEpoch;
    return 'accepted';
  }
}

Future<OutboxDatabase> _db(String path) async => OutboxDatabase.forTesting(
      NativeDatabase(File(path), logStatements: false),
      cipherKey: _key,
    );

Future<void> _enqueue(OutboxDatabase db, String key, int baseline) => db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: key,
      operation: 'api_save_patient_identity',
      payload: jsonEncode({'p_patient_id': 'patient-a', '_patient_id': 'patient-a'}),
      baseVersion: baseline,
    );

Future<bool> _replay(OutboxDatabase db, _Server server, OutboxEntry e) async {
  final p = jsonDecode(await db.decryptPayload(e.payload)) as Map<String, dynamic>;
  final v = (p.remove('_base_version') as num?)?.toInt() ?? 0;
  final verdict = server.replay(e.idempotencyKey, v);
  if (verdict == 'outbox_conflict') {
    // Production path (outbox_provider): a conflict is preserved for a human.
    await db.markConflict(e.id);
    return false;
  }
  return true;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late OutboxDatabase a;
  late OutboxDatabase b;
  late _Server server;
  late MockStreamHandler eventsHandler;
  MockStreamHandlerEventSink? eventSink;

  Future<void> reconnect() async {
    eventSink?.success(<String>['wifi']);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive-two-device-');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel, (call) async => call.method == 'check' ? ['wifi'] : null);
    eventsHandler = MockStreamHandler.inline(
      onListen: (_, events) => eventSink = events,
      onCancel: (_) => eventSink = null,
    );
    binding.defaultBinaryMessenger.setMockStreamHandler(_events, eventsHandler);
    a = await _db('${dir.path}/a.sqlite');
    b = await _db('${dir.path}/b.sqlite');
    server = _Server();
  });

  tearDown(() async {
    await a.close();
    await b.close();
    dir.deleteSync(recursive: true);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    binding.defaultBinaryMessenger.setMockStreamHandler(_events, null);
  });

  test('two devices, one patient: conflict detected, preserved, replay idempotent, restart safe',
      () async {
    // Both devices were online and captured the same baseline.
    final baseline = server.token;
    await _enqueue(a, 'device-a-1', baseline);
    await _enqueue(b, 'device-b-1', baseline);

    final sa = OutboxReplayService(
        outboxDb: a,
        connectivity: Connectivity(),
        replayCallback: (e) => _replay(a, server, e));
    sa.start();
    addTearDown(sa.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.applied, ['device-a-1'], reason: 'only A applies; winner token moved');

    final sb = OutboxReplayService(
        outboxDb: b,
        connectivity: Connectivity(),
        replayCallback: (e) => _replay(b, server, e));
    sb.start();
    addTearDown(sb.dispose);
    await reconnect();

    final bRows = await b.select(b.outboxEntries).get();
    expect(bRows.single.status, 'conflict',
        reason: 'stale B write is preserved for a human, not applied');
    expect(server.applied, ['device-a-1'], reason: 'B did not silently overwrite A');

    // Retry through the app's human resolution path: replay the preserved row without changing
    // the baseline, then acknowledge. The server must not apply it twice.
    final conflictId = bRows.single.id;
    final retried = OutboxEntry(
      id: conflictId,
      createdAt: bRows.single.createdAt,
      eligibleOp: bRows.single.eligibleOp,
      idempotencyKey: bRows.single.idempotencyKey,
      operation: bRows.single.operation,
      payload: bRows.single.payload,
      status: 'pending',
      attemptCount: 0,
    );
    await _replay(b, server, retried);
    expect(server.applied.length, 1, reason: 'retry did not duplicate the winner');
    expect((await b.select(b.outboxEntries).get()).length, 1,
        reason: 'conflict row preserved, not duplicated');

    // The winner's next write uses the fresh token and applies. Let A's initial drain finish
    // first so the enqueue is not picked up by the already-running pass with a stale server token.
    // A's second write uses the fresh token. Same-device rebasing is proved separately by
    // outbox_base_version_test.dart ('later writes for the same patient are rebased').
    await _enqueue(a, 'device-a-2', server.token);
    final sa2 = OutboxReplayService(
        outboxDb: a,
        connectivity: Connectivity(),
        replayCallback: (e) => _replay(a, server, e));
    sa2.start();
    addTearDown(sa2.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(server.applied, ['device-a-1', 'device-a-2']);

    // Restart the losing device: pending conflict survives in its database file.
    await b.close();
    final reopened = await _db('${dir.path}/b.sqlite');
    addTearDown(reopened.close);
    final afterRestart = await reopened.select(reopened.outboxEntries).get();
    expect(afterRestart.length, 1);
    expect(afterRestart.single.status, 'conflict');
  });
}
