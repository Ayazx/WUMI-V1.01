import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart' show OutboxEligibleOp;

// NOTE: These tests use drift's NativeDatabase.memory() backed by SQLite.
// On Windows the sqlite3 package loads sqlite3.dll from the system PATH.
// On Linux/macOS (CI), the sqlite3 shared library is available by default.
//
// OutboxEntriesCompanion is generated from outbox_database.g.dart (part of
// outbox_database.dart) — importing outbox_database.dart is sufficient.

/// Creates an in-memory [OutboxDatabase] for testing.
OutboxDatabase _makeDb() => OutboxDatabase.forTesting(
      NativeDatabase.memory(logStatements: false),
    );

void main() {
  late OutboxDatabase db;

  setUp(() {
    db = _makeDb();
  });

  tearDown(() async {
    await db.close();
  });

  // ── Helper ─────────────────────────────────────────────────────────────────

  /// Inserts a pending entry and returns its generated auto-increment id.
  Future<int> insertPending({
    required String idempotencyKey,
    String operation = 'test_op',
    String payload = '{}',
    DateTime? createdAt,
  }) {
    return db.into(db.outboxEntries).insert(
          OutboxEntriesCompanion.insert(
            idempotencyKey: idempotencyKey,
            operation: operation,
            payload: payload,
            // eligibleOp is required (DF-02/D2-25); the DB-level tests here
            // exercise dequeue/markFailed/markDone mechanics directly (not
            // through the enqueue() gate), so any eligible marker is fine.
            eligibleOp: OutboxEligibleOp.identityEdit.wireValue,
            createdAt: createdAt ?? DateTime.now(),
          ),
        );
  }

  // ── Tests ──────────────────────────────────────────────────────────────────

  group('OutboxDatabase — dequeueNext() (FND-07)', () {
    test('dequeueNext() on an empty queue returns null', () async {
      expect(await db.dequeueNext(), isNull);
    });

    test(
        'inserting a pending entry then dequeueNext() returns it and sets '
        'status to replaying', () async {
      await insertPending(idempotencyKey: 'key-01');

      final entry = await db.dequeueNext();
      expect(entry, isNotNull);
      expect(entry!.idempotencyKey, equals('key-01'));

      // After dequeue the entry must be in 'replaying' status.
      // Read back from DB to confirm the status was written.
      final updated = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(entry.id)))
          .getSingleOrNull();
      expect(updated?.status, equals('replaying'));
    });

    test(
        'after dequeueNext() returns an entry, a second call returns null '
        '(no more pending)', () async {
      await insertPending(idempotencyKey: 'key-02');

      await db.dequeueNext(); // consumes the one entry
      final second = await db.dequeueNext();
      expect(second, isNull);
    });

    test('dequeueNext() returns entries in FIFO order by createdAt', () async {
      final now = DateTime.now();
      await insertPending(
        idempotencyKey: 'key-earlier',
        createdAt: now.subtract(const Duration(seconds: 5)),
      );
      await insertPending(
        idempotencyKey: 'key-later',
        createdAt: now,
      );

      final first = await db.dequeueNext();
      expect(first?.idempotencyKey, equals('key-earlier'),
          reason: 'Oldest entry should be dequeued first (FIFO)');
    });
  });

  group('OutboxDatabase — idempotency key uniqueness (FND-07)', () {
    test(
        'inserting two entries with the same idempotencyKey throws '
        '(unique constraint violation)', () async {
      await insertPending(idempotencyKey: 'dup-key');

      expect(
        () => insertPending(idempotencyKey: 'dup-key'),
        throwsA(anything),
        reason:
            'Duplicate idempotency_key must throw a SqliteException '
            '(unique constraint — T-00-11)',
      );
    });
  });

  group(
      'OutboxDatabase — markFailed() (DF-02 transaction fix + '
      'DF-02/D2-25 capped backoff)', () {
    test(
        'increments attemptCount atomically across sequential calls and '
        'stays pending (with retry_at set) below the max-attempts cap',
        () async {
      // insert() returns the generated auto-increment primary key.
      final id = await insertPending(idempotencyKey: 'key-fail-seq');

      await db.markFailed(id);
      final afterFirst = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      expect(afterFirst?.attemptCount, equals(1),
          reason: 'First markFailed() must increment attemptCount 0 → 1');
      expect(afterFirst?.status, equals('pending'),
          reason:
              'A single failed attempt (below kOutboxMaxAttempts) must stay '
              "'pending' with a backoff retry_at — NOT jump straight to "
              "'failed' (dead-letter is reserved for the max-attempts cap).");
      expect(afterFirst?.retryAt, isNotNull,
          reason: 'A backed-off pending entry must have retry_at set');

      await db.markFailed(id);
      final afterSecond = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      expect(afterSecond?.attemptCount, equals(2),
          reason: 'Second markFailed() must increment attemptCount 1 → 2');
      expect(afterSecond?.status, equals('pending'));
    });

    test('concurrent markFailed() calls do not lose increments (DF-02)',
        () async {
      final id = await insertPending(idempotencyKey: 'key-fail-race');

      // Fire two markFailed() futures concurrently. Before the transaction()
      // fix, both could read attemptCount == 0 between the SELECT and UPDATE
      // and each write 1, losing an increment (final count would be 1).
      // With the read-modify-write wrapped in a transaction, the two calls
      // serialize and the final count must be exactly 2.
      await Future.wait([db.markFailed(id), db.markFailed(id)]);

      final updated = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      expect(updated?.status, equals('pending'));
      expect(updated?.attemptCount, equals(2),
          reason:
              'Two concurrent markFailed() calls must produce attemptCount == 2 '
              '— a lost increment (== 1) means the read-modify-write race '
              '(DF-02) regressed.');
    });

    test('markFailed() on a non-existent id is a no-op', () async {
      // No row with id 9999 — must not throw, and must not create a row.
      await db.markFailed(9999);
      final missing = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(9999)))
          .getSingleOrNull();
      expect(missing, isNull,
          reason: 'markFailed() on a missing entry must do nothing');
    });

    test(
        'reaching kOutboxMaxAttempts transitions the entry to failed '
        '(dead-letter) and clears retry_at', () async {
      final id = await insertPending(idempotencyKey: 'key-dead-letter');

      for (var i = 0; i < kOutboxMaxAttempts; i++) {
        await db.markFailed(id);
      }

      final updated = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      expect(updated?.attemptCount, equals(kOutboxMaxAttempts));
      expect(updated?.status, equals('failed'),
          reason:
              'attemptCount reaching kOutboxMaxAttempts must dead-letter the '
              'entry (terminal — no further auto-retry).');
      expect(updated?.retryAt, isNull,
          reason: 'retry_at is irrelevant once an entry is dead-lettered');
    });
  });

  group('OutboxDatabase — markDone() (FND-07)', () {
    test(
        'markDone(id) sets status to done and entry is no longer returned '
        'by dequeueNext()', () async {
      await insertPending(idempotencyKey: 'key-done');
      final entry = await db.dequeueNext(); // status → replaying
      expect(entry, isNotNull);

      await db.markDone(entry!.id);

      // Confirm status is 'done'
      final updated = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(entry.id)))
          .getSingleOrNull();
      expect(updated?.status, equals('done'));

      // dequeueNext() must return null — no pending entries remain
      expect(await db.dequeueNext(), isNull);
    });
  });

  group('OutboxDatabase — recoverStrandedReplaying() (WR-06, 02-REVIEW.md)',
      () {
    test(
        'an entry stranded in replaying (process died between dequeue and '
        'markDone/markFailed) is reset to pending and becomes dequeueable '
        'again', () async {
      await insertPending(idempotencyKey: 'key-stranded');
      final entry = await db.dequeueNext(); // status → 'replaying'
      expect(entry, isNotNull);

      // Simulate the process dying here: no markDone/markFailed ever runs.
      // Before the WR-06 fix this row was lost forever — dequeueNext() only
      // selects 'pending', and the dead-letter surface only shows 'failed'.
      expect(await db.dequeueNext(), isNull,
          reason: 'a replaying row must be invisible to dequeueNext()');

      final recovered = await db.recoverStrandedReplaying();
      expect(recovered, equals(1));

      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(entry!.id)))
          .getSingle();
      expect(row.status, equals('pending'));

      // And it is genuinely dequeueable again — the queued write survives
      // the crash instead of being silently dropped.
      final redequeued = await db.dequeueNext();
      expect(redequeued?.idempotencyKey, equals('key-stranded'));
    });

    test(
        'recovery preserves attemptCount and does not touch pending/done/'
        'failed rows', () async {
      // A stranded row that had already failed twice before the crash.
      final strandedId = await insertPending(idempotencyKey: 'key-attempts');
      await db.dequeueNext();
      await db.markFailed(strandedId); // attemptCount → 1, back to pending
      // Make it immediately eligible again despite the backoff gate, then
      // strand it mid-replay.
      await (db.update(db.outboxEntries)
            ..where((e) => e.id.equals(strandedId)))
          .write(OutboxEntriesCompanion(
        retryAt: Value(DateTime.now().subtract(const Duration(minutes: 1))),
      ));
      final entry = await db.dequeueNext();
      expect(entry?.id, equals(strandedId));

      // Unrelated rows in every OTHER status.
      final doneId = await insertPending(idempotencyKey: 'key-done-2');
      final doneEntry = await db.dequeueNext();
      await db.markDone(doneEntry!.id);
      final pendingId = await insertPending(idempotencyKey: 'key-pending-2');

      final recovered = await db.recoverStrandedReplaying();
      expect(recovered, equals(1), reason: 'only the replaying row recovers');

      final strandedRow = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(strandedId)))
          .getSingle();
      expect(strandedRow.status, equals('pending'));
      expect(strandedRow.attemptCount, equals(1),
          reason: 'the interrupted attempt is not counted as a failure, and '
              'prior failures are not erased');

      final doneRow = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(doneId)))
          .getSingle();
      expect(doneRow.status, equals('done'));

      final pendingRow = await (db.select(db.outboxEntries)
            ..where((e) => e.id.equals(pendingId)))
          .getSingle();
      expect(pendingRow.status, equals('pending'));
    });
  });
}
