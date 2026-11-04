import 'package:async/async.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart' show OutboxEligibleOp;

// NOTE: These tests use StreamQueue from package:async to consume stream
// values deterministically. The `async` package is a transitive dependency
// (already in pubspec.lock via dart SDK / flutter_test).
// Each test gets its own in-memory OutboxDatabase to ensure full isolation.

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

  Future<void> insertPending(String idempotencyKey) {
    return db.into(db.outboxEntries).insert(
          OutboxEntriesCompanion.insert(
            idempotencyKey: idempotencyKey,
            operation: 'test_op',
            payload: '{}',
            eligibleOp: OutboxEligibleOp.identityEdit.wireValue,
            createdAt: DateTime.now(),
          ),
        );
  }

  // ── Tests ──────────────────────────────────────────────────────────────────

  group('OutboxDatabase — watchPendingCount() (FND-07 SC#5)', () {
    test('watchPendingCount() emits 0 initially (empty queue)', () async {
      final queue = StreamQueue<int>(db.watchPendingCount());
      expect(await queue.next, equals(0),
          reason: 'No pending entries → count must be 0');
      await queue.cancel();
    });

    test(
        'after inserting one pending entry, watchPendingCount() emits 1',
        () async {
      final queue = StreamQueue<int>(db.watchPendingCount());

      // Consume the initial emission (0).
      expect(await queue.next, equals(0));

      // Insert a pending entry.
      await insertPending('watch-key-01');

      // Next emission must be 1.
      expect(await queue.next, equals(1),
          reason: 'One pending entry inserted → count must be 1');

      await queue.cancel();
    });

    test(
        'after dequeueNext() (status → replaying), watchPendingCount() emits 0',
        () async {
      final queue = StreamQueue<int>(db.watchPendingCount());

      // Consume initial 0.
      expect(await queue.next, equals(0));

      // Insert a pending entry → count → 1.
      await insertPending('watch-key-02');
      expect(await queue.next, equals(1));

      // Dequeue (status → replaying) — 'replaying' is excluded from the
      // pending count, so the stream emits 0.
      final entry = await db.dequeueNext();
      expect(entry, isNotNull);
      expect(await queue.next, equals(0),
          reason:
              'After dequeueNext() status changes to replaying (excluded '
              'from watchPendingCount) → stream must emit 0');

      // Mark done → already at 0, no further observable change.
      await db.markDone(entry!.id);

      await queue.cancel();
    });
  });
}
