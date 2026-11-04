import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';

// DF-02/D2-25 — proves:
//   1. outboxBackoffDelay() is a PURE function with the exact 2s→4s→…→cap
//      schedule (no real timers needed);
//   2. reaching kOutboxMaxAttempts dead-letters an entry ('failed', terminal);
//   3. OutboxEligibleOp gating at enqueue() — only identityEdit/consentGrant/
//      consentRevoke are accepted, a non-eligible (clinical/claim) op throws;
//   4. no head-of-line blocking (Review HIGH): a backed-off (retry_at in the
//      future) item is SKIPPED by the replay-selection query (dequeueNext())
//      while a later, eligible item is returned in the SAME pass.

OutboxDatabase _makeDb() => OutboxDatabase.forTesting(
      NativeDatabase.memory(logStatements: false),
    );

void main() {
  group('outboxBackoffDelay() — pure exponential backoff schedule', () {
    test('follows 2s → 4s → 8s → 16s → 32s for attempts 1..5', () {
      expect(outboxBackoffDelay(1), equals(const Duration(seconds: 2)));
      expect(outboxBackoffDelay(2), equals(const Duration(seconds: 4)));
      expect(outboxBackoffDelay(3), equals(const Duration(seconds: 8)));
      expect(outboxBackoffDelay(4), equals(const Duration(seconds: 16)));
      expect(outboxBackoffDelay(5), equals(const Duration(seconds: 32)));
    });

    test('caps at 5 minutes for large attempt counts', () {
      // 2s * 2^(20-1) is far beyond 5 minutes — must clamp to the cap.
      expect(outboxBackoffDelay(20), equals(const Duration(minutes: 5)));
      expect(outboxBackoffDelay(100), equals(const Duration(minutes: 5)));
    });

    test('is a pure function — repeated calls with the same input are equal '
        '(no real timers / no hidden state)', () {
      expect(outboxBackoffDelay(3), equals(outboxBackoffDelay(3)));
      expect(outboxBackoffDelay(3), equals(const Duration(seconds: 8)));
    });

    test('respects custom baseDelay/cap parameters', () {
      expect(
        outboxBackoffDelay(1, baseDelay: const Duration(seconds: 1)),
        equals(const Duration(seconds: 1)),
      );
      expect(
        outboxBackoffDelay(10, cap: const Duration(seconds: 30)),
        equals(const Duration(seconds: 30)),
      );
    });
  });

  group('OutboxDatabase — max-attempts → failed (dead-letter) transition '
      '(DF-02/D2-25)', () {
    late OutboxDatabase db;

    setUp(() => db = _makeDb());
    tearDown(() => db.close());

    test('an entry stays pending (backed off) below kOutboxMaxAttempts, '
        'then dead-letters exactly at the cap', () async {
      final id = await db.enqueue(
        op: OutboxEligibleOp.consentGrant,
        idempotencyKey: 'backoff-cap-key',
        operation: 'api_grant_consent',
        payload: '{}',
      );

      for (var attempt = 1; attempt < kOutboxMaxAttempts; attempt++) {
        await db.markFailed(id);
        final row = await (db.select(db.outboxEntries)
              ..where((e) => e.id.equals(id)))
            .getSingle();
        expect(row.status, equals('pending'),
            reason: 'attempt $attempt (< kOutboxMaxAttempts) must stay '
                'pending, not dead-letter');
        expect(row.attemptCount, equals(attempt));
        expect(row.retryAt, isNotNull);
      }

      // The final attempt reaches the cap.
      await db.markFailed(id);
      final finalRow = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingle();
      expect(finalRow.attemptCount, equals(kOutboxMaxAttempts));
      expect(finalRow.status, equals('failed'),
          reason: 'attemptCount == kOutboxMaxAttempts must dead-letter');
      expect(finalRow.retryAt, isNull);
    });
  });

  group('OutboxDatabase.enqueue() — OutboxEligibleOp gating (M1/L5)', () {
    late OutboxDatabase db;

    setUp(() => db = _makeDb());
    tearDown(() => db.close());

    test('OutboxEligibleOp.consentGrant is accepted at enqueue', () async {
      final id = await db.enqueue(
        op: OutboxEligibleOp.consentGrant,
        idempotencyKey: 'eligible-consent-grant',
        operation: 'api_grant_consent',
        payload: '{}',
      );
      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingle();
      expect(row.eligibleOp, equals(OutboxEligibleOp.consentGrant.wireValue));
      expect(row.status, equals('pending'));
    });

    test('OutboxEligibleOp.identityEdit and .consentRevoke are also accepted',
        () async {
      final idA = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'eligible-identity-edit',
        operation: 'api_save_patient_identity',
        payload: '{}',
      );
      final idB = await db.enqueue(
        op: OutboxEligibleOp.consentRevoke,
        idempotencyKey: 'eligible-consent-revoke',
        operation: 'api_revoke_consent',
        payload: '{}',
      );
      expect(idA, isNot(equals(idB)));
    });

    test(
        'a non-eligible (clinical/claim) op is REJECTED — the type system '
        'makes this a compile-time guarantee; wireValue round-trip proves '
        'ONLY the 3 eligible ops parse', () {
      // OutboxEligibleOp.fromWireValue is the defensive parse used when
      // reading a persisted row back; an arbitrary clinical/claim operation
      // name (e.g. 'create_encounter', 'submit_claim') must NOT resolve to
      // any enum value — proving the eligibility set is closed to exactly
      // the 3 safe ops (enqueue()'s `op` parameter is typed as
      // OutboxEligibleOp, so a raw clinical/claim string literally cannot be
      // passed to enqueue() without going through this same closed enum).
      expect(OutboxEligibleOp.fromWireValue('create_encounter'), isNull);
      expect(OutboxEligibleOp.fromWireValue('submit_claim'), isNull);
      expect(OutboxEligibleOp.fromWireValue('order_diagnostic_test'), isNull);

      // Round-trip: every real eligible op DOES parse back.
      for (final op in OutboxEligibleOp.values) {
        expect(OutboxEligibleOp.fromWireValue(op.wireValue), equals(op));
      }
    });
  });

  group('OutboxDatabase.dequeueNext() — no head-of-line blocking '
      '(Review HIGH, DF-02/D2-25)', () {
    late OutboxDatabase db;

    setUp(() => db = _makeDb());
    tearDown(() => db.close());

    test(
        'a backed-off (retry_at in the future) item is skipped while a '
        'later, eligible item is returned in the same drain pass', () async {
      final now = DateTime.now();

      // Entry A: enqueued first (so it would win FIFO), but already backed
      // off — retry_at 1 hour in the future (simulating a poison item that
      // just failed).
      final poisonId = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'poison-item',
        operation: 'api_save_patient_identity',
        payload: '{}',
      );
      // Manually push it into a backed-off state (as markFailed() would).
      await (db.update(db.outboxEntries)..where((e) => e.id.equals(poisonId)))
          .write(
        OutboxEntriesCompanion(
          attemptCount: const Value(1),
          retryAt: Value(now.add(const Duration(hours: 1))),
        ),
      );

      // Entry B: enqueued second (later createdAt) but immediately eligible
      // (retry_at is NULL).
      final healthyId = await db.enqueue(
        op: OutboxEligibleOp.consentGrant,
        idempotencyKey: 'healthy-item',
        operation: 'api_grant_consent',
        payload: '{}',
      );

      // dequeueNext() must SKIP the backed-off poison item and return the
      // later, healthy item instead — proving no head-of-line blocking.
      final dequeued = await db.dequeueNext();
      expect(dequeued, isNotNull);
      expect(dequeued!.id, equals(healthyId),
          reason:
              'The backed-off poison item (retry_at in the future) must be '
              'skipped; the later eligible item must drain in the same pass '
              '— a poison item under backoff must never freeze the queue.');

      // The poison item is still pending (untouched) — confirming it was
      // skipped, not silently dropped.
      final poisonRow = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(poisonId)))
          .getSingle();
      expect(poisonRow.status, equals('pending'));

      // A second dequeue call finds nothing else eligible (the poison item's
      // retry_at is still in the future).
      final second = await db.dequeueNext();
      expect(second, isNull);
    });

    test(
        'once a backed-off item is past its retry_at, it becomes eligible '
        'again', () async {
      final past = DateTime.now().subtract(const Duration(seconds: 1));

      final id = await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'now-eligible-item',
        operation: 'api_save_patient_identity',
        payload: '{}',
      );
      await (db.update(db.outboxEntries)..where((e) => e.id.equals(id)))
          .write(
        OutboxEntriesCompanion(
          attemptCount: const Value(1),
          retryAt: Value(past),
        ),
      );

      final dequeued = await db.dequeueNext();
      expect(dequeued, isNotNull);
      expect(dequeued!.id, equals(id));
    });
  });

  group('OutboxDatabase — dead-letter Retry/Discard (UI-SPEC §A5)', () {
    late OutboxDatabase db;

    setUp(() => db = _makeDb());
    tearDown(() => db.close());

    Future<int> makeDeadLetter(String key) async {
      final id = await db.enqueue(
        op: OutboxEligibleOp.consentRevoke,
        idempotencyKey: key,
        operation: 'api_revoke_consent',
        payload: '{}',
      );
      for (var i = 0; i < kOutboxMaxAttempts; i++) {
        await db.markFailed(id);
      }
      return id;
    }

    test('retryDeadLetter() resets attemptCount, clears retry_at, and '
        're-queues as pending', () async {
      final id = await makeDeadLetter('retry-key');
      final before = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingle();
      expect(before.status, equals('failed'));

      await db.retryDeadLetter(id);

      final after = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingle();
      expect(after.status, equals('pending'));
      expect(after.attemptCount, equals(0));
      expect(after.retryAt, isNull);

      // And it is now eligible for the next drain pass.
      final dequeued = await db.dequeueNext();
      expect(dequeued?.id, equals(id));
    });

    test('discardDeadLetter() permanently removes the entry', () async {
      final id = await makeDeadLetter('discard-key');

      await db.discardDeadLetter(id);

      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      expect(row, isNull);
    });

    test('watchDeadLetter() / deadLetterEntries() only surface failed rows',
        () async {
      final deadId = await makeDeadLetter('surface-dead-key');
      await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'surface-pending-key',
        operation: 'api_save_patient_identity',
        payload: '{}',
      );

      final entries = await db.deadLetterEntries();
      expect(entries, hasLength(1));
      expect(entries.single.id, equals(deadId));
    });
  });
}
