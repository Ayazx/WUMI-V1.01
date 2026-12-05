// MILESTONE 003 — device-side baseVersion capture and same-device sequencing.
//
// The version is patients.updated_at in microseconds (the same token the DB
// guard computes). These tests cover the device-side rules the pgTAP guard
// cannot: a real captured token for the right patient is used at enqueue, a
// device's own later queued writes are rebased after one is applied, and a
// different patient's or a stale device's row is never silently rewritten.

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/core/auth/account_scope.dart';
import 'package:wumi_health/core/outbox/base_version.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';

final SecretKey _testCipherKey = SecretKey(
  List<int>.generate(32, (i) => (i * 7 + 5) & 0xff),
);

/// Exposes the container's Ref so the free helpers can be exercised directly.
final Provider<Ref> testRefProvider = Provider<Ref>((ref) => ref);

class _FixtureAccount extends LocalAccountId {
  @override
  String? build() => 'offline-owner';
}

void main() {
  test('an unlinked patient profile needs no account store or network call', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(await capturePatientBaseVersion(c.read(testRefProvider), online: true,
      patientId: '', reader: (_, _) => throw StateError('unexpected read')), 0);
  });
  test('wire timestamp converts to the guard token', () {
    const wire = '2026-11-17T05:20:00.123456Z';
    expect(
      patientBaseVersionFromWire(wire),
      DateTime.parse(wire).toUtc().microsecondsSinceEpoch,
    );
  });

  group('capture and cache are patient-scoped', () {
    late ProviderContainer container;
    late Ref ref;

    setUp(() {
      container = ProviderContainer(overrides: [
        localAccountIdProvider.overrideWith(_FixtureAccount.new),
        supabaseClientProvider.overrideWithValue(
          SupabaseClient('http://127.0.0.1:54321', 'test-key'),
        ),
      ]);
      ref = container.read(testRefProvider);
      addTearDown(container.dispose);
    });

    test('a live read is cached per patient and reused while offline', () async {
      final captured = await capturePatientBaseVersion(
        ref,
        online: true,
        patientId: 'patient-a',
        reader: (client, id) async {
          expect(id, 'patient-a');
          return 1763366400123456;
        },
      );
      expect(captured, 1763366400123456);
      expect(
        ref.read(patientBaseVersionProvider.notifier).forPatient('patient-a'),
        1763366400123456,
      );
      expect(ref.read(patientBaseVersionProvider.notifier).forPatient('patient-b'), 0);

      final offline = await capturePatientBaseVersion(
        ref,
        online: false,
        patientId: 'patient-a',
        reader: (client, id) => throw StateError('must not call reader while offline'),
      );
      expect(offline, 1763366400123456);
    });

    test('a failed live read never throws and keeps the last known token', () async {
      final first = await capturePatientBaseVersion(
        ref,
        online: true,
        patientId: 'patient-a',
        reader: (client, id) async => 42,
      );
      expect(first, 42);

      final afterFailure = await capturePatientBaseVersion(
        ref,
        online: true,
        patientId: 'patient-a',
        reader: (client, id) => throw StateError('offline'),
      );
      expect(afterFailure, 42);

      final otherPatient = await capturePatientBaseVersion(
        ref,
        online: false,
        patientId: 'patient-b',
        reader: (client, id) => throw StateError('offline'),
      );
      expect(otherPatient, 0);
    });

    test('enqueue folds the captured token and patient id into the envelope', () async {
      final db = OutboxDatabase.forTesting(
        NativeDatabase.memory(),
        cipherKey: _testCipherKey,
      );
      addTearDown(db.close);

      await enqueuePatientWrite(
        ref,
        db: db,
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'capture-at-enqueue',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Ayesha"}',
        patientId: 'patient-a',
        online: true,
        reader: (client, id) async {
          expect(id, 'patient-a');
          return 555000;
        },
      );

      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.idempotencyKey.equals('capture-at-enqueue')))
          .getSingle();
      final plain = jsonDecode(await db.readPayload(row)) as Map<String, dynamic>;
      expect(plain['_base_version'], 555000);
      expect(plain['_patient_id'], 'patient-a');
      expect(plain['p_given_name'], 'Ayesha');
    });
  });

  group('same-device sequencing', () {
    late OutboxDatabase db;

    setUp(() {
      db = OutboxDatabase.forTesting(
        NativeDatabase.memory(),
        cipherKey: _testCipherKey,
      );
      addTearDown(db.close);
    });

    Future<Map<String, dynamic>> payloadOf(int id) async {
      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingle();
      return jsonDecode(await db.readPayload(row)) as Map<String, dynamic>;
    }

    test('later writes for the same patient are rebased; others are not', () async {
      final first = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'seq-1',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Ayesha"}',
        baseVersion: 10,
        patientId: 'patient-a',
      );
      final second = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'seq-2',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Ayesha"}',
        baseVersion: 10,
        patientId: 'patient-a',
      );
      final otherPatient = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'seq-other',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Someone else"}',
        baseVersion: 7,
        patientId: 'patient-b',
      );

      final rebased = await db.rebasePendingAfter(first, 99);
      expect(rebased, 1, reason: 'only the same patient may be rebased');

      expect((await payloadOf(first))['_base_version'], 10,
          reason: 'an applied entry is never rewritten');
      expect((await payloadOf(second))['_base_version'], 99);
      expect((await payloadOf(otherPatient))['_base_version'], 7);
      expect((await payloadOf(second))['p_given_name'], 'Ayesha',
          reason: 'the payload itself must survive re-encryption unchanged');
    });

    test('a stale earlier baseline is never silently rebased away', () async {
      final stale = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'stale-device-b',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Other device"}',
        baseVersion: 1,
        patientId: 'patient-a',
      );
      final applied = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'applied-device-a',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Ayesha"}',
        baseVersion: 50,
        patientId: 'patient-a',
      );

      await db.rebasePendingAfter(applied, 99);

      expect((await payloadOf(stale))['_base_version'], 1,
          reason:
              'another device\'s stale write must still be refused by the DB guard');
    });
  });
}
