import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/core/outbox/outbox_replay_service.dart';

// SCOPE: one in-memory Drift DB, no Supabase, no RPC, no second device, no handset.
// The version comparison and conflict verdict live in the test-local replay callback.
// Production OutboxReplayService._drain() delegates the verdict to its caller and only
// calls markDone/markFailed (outbox_replay_service.dart:198-221). These tests prove
// outbox status primitives only — they are NOT G-27 two-device/Supabase E2E evidence.
final SecretKey _testCipherKey = SecretKey(
  List<int>.generate(32, (i) => (i * 13 + 7) & 0xff),
);

const _connectivityChannel = MethodChannel(
  'dev.fluttercommunity.plus/connectivity',
);
const _connectivityEventChannel = EventChannel(
  'dev.fluttercommunity.plus/connectivity_status',
);

void _mockConnectivity(TestWidgetsFlutterBinding binding) {
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _connectivityChannel,
    (call) async {
      if (call.method == 'check') return ['wifi'];
      return null;
    },
  );
  binding.defaultBinaryMessenger.setMockStreamHandler(
    _connectivityEventChannel,
    MockStreamHandler.inline(
      onListen: (arguments, events) {},
      onCancel: (arguments) {},
    ),
  );
}

OutboxDatabase _makeDb() => OutboxDatabase.forTesting(
      NativeDatabase.memory(logStatements: false),
      cipherKey: _testCipherKey,
    );

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _mockConnectivity(binding);
  });

  tearDown(() {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_connectivityChannel, null);
    binding.defaultBinaryMessenger
        .setMockStreamHandler(_connectivityEventChannel, null);
  });

  test('outbox status primitives: refused write preserved as conflict', () async {
    final db = _makeDb();
    var token = 100;

    Future<bool> replay(OutboxEntry entry) async {
      final plain = await db.readPayload(entry);
      final decoded = jsonDecode(plain) as Map<String, dynamic>;
      final base = decoded['_base_version'] as int;
      if (base != token) {
        await db.markConflict(entry.id);
        return false;
      }
      token += 1;
      await db.markDone(entry.id);
      return true;
    }

    await db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: 'key-a',
      operation: 'api_save_patient_identity',
      payload: '{"p_given_name":"A"}',
      baseVersion: 100,
      patientId: 'p1',
    );
    await db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: 'key-b',
      operation: 'api_save_patient_identity',
      payload: '{"p_given_name":"B"}',
      baseVersion: 100,
      patientId: 'p1',
    );

    final service = OutboxReplayService(
      outboxDb: db,
      connectivity: Connectivity(),
      replayCallback: replay,
    );
    service.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await pumpEventQueue(times: 20);

    final rows = await db.select(db.outboxEntries).get();
    final statuses = {for (final r in rows) r.idempotencyKey: r.status};
    expect(statuses['key-a'], 'done');
    expect(statuses['key-b'], 'conflict');

    await db.close();
  });

  test('outbox rebase primitive: later queued write carries new token', () async {
    final db = _makeDb();
    var token = 100;

    Future<bool> replay(OutboxEntry entry) async {
      final plain = await db.readPayload(entry);
      final decoded = jsonDecode(plain) as Map<String, dynamic>;
      final base = decoded['_base_version'] as int;
      if (base != token) {
        await db.markConflict(entry.id);
        return false;
      }
      final appliedId = entry.id;
      token += 1;
      await db.rebasePendingAfter(appliedId, token);
      await db.markDone(entry.id);
      return true;
    }

    await db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: 'key-x',
      operation: 'api_save_patient_identity',
      payload: '{"p_given_name":"X"}',
      baseVersion: 100,
      patientId: 'p1',
    );
    await db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: 'key-y',
      operation: 'api_save_patient_identity',
      payload: '{"p_given_name":"Y"}',
      baseVersion: 100,
      patientId: 'p1',
    );

    final service = OutboxReplayService(
      outboxDb: db,
      connectivity: Connectivity(),
      replayCallback: replay,
    );
    service.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await pumpEventQueue(times: 20);

    final rows = await db.select(db.outboxEntries).get();
    final statuses = {for (final r in rows) r.idempotencyKey: r.status};
    expect(statuses['key-x'], 'done');
    expect(statuses['key-y'], 'done');

    await db.close();
  });

  test('restart preserves pending entries', () async {
    final db = _makeDb();
    await db.enqueue(
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: 'key-restart',
      operation: 'api_save_patient_identity',
      payload: '{"p_given_name":"R"}',
      baseVersion: 100,
      patientId: 'p1',
    );
    // Simulate stranded replaying row from a killed process.
    final row = await (db.select(db.outboxEntries)
          ..where((e) => e.idempotencyKey.equals('key-restart')))
        .getSingle();
    await (db.update(db.outboxEntries)..where((e) => e.id.equals(row.id)))
        .write(const OutboxEntriesCompanion(status: Value('replaying')));

    final recovered = await db.recoverStrandedReplaying();
    expect(recovered, 1);

    final after = await (db.select(db.outboxEntries)
          ..where((e) => e.idempotencyKey.equals('key-restart')))
        .getSingle();
    expect(after.status, 'pending');

    await db.close();
  });
}