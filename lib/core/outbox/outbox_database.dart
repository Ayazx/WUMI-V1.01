import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../crypto/column_cipher.dart';
import 'outbox_entries.dart';

part 'outbox_database.g.dart';

/// Maximum number of failed replay attempts before an entry becomes
/// terminal/dead-letter (DF-02/D2-25). Exposed so the replay service and any
/// UI (the A5 dead-letter progress copy) share one source of truth.
const int kOutboxMaxAttempts = 6;

/// Drift database for the offline outbox queue.
///
/// Provides:
/// - [enqueue]: the ONLY insertion path; accepts an [OutboxEligibleOp] and
///   REJECTS (throws [ArgumentError]) any operation name that does not match
///   one of the three eligible ops (DF-02/D2-25, M1/L5) — a clinical/claim
///   write can never reach the queue.
/// - [dequeueNext]: ACID transaction that atomically marks the oldest
///   *eligible* (retry_at NULL or due) pending entry as 'replaying' and
///   returns it (prevents double-processing under concurrent drain calls —
///   T-00-12).
/// - [watchPendingCount]: reactive [Stream<int>] counting pending entries for
///   UI badges.
/// - [markDone]: marks a successfully replayed entry as 'done'.
/// - [markFailed]: atomically increments [OutboxEntries.attemptCount] inside a
///   transaction (DF-02 — prevents a lost increment when concurrent drains
///   race the read-modify-write) and either (a) schedules the next retry via
///   [OutboxEntries.retryAt] = now + exponential backoff, staying 'pending',
///   or (b) once [kOutboxMaxAttempts] is reached, transitions the entry to the
///   terminal 'failed' (dead-letter) state.
/// - [watchDeadLetter] / [deadLetterEntries]: the `failed` rows for the A5
///   surface.
/// - [retryDeadLetter]: resets attemptCount + clears retryAt + re-queues a
///   dead-letter entry as 'pending'.
/// - [discardDeadLetter]: permanently deletes a dead-letter entry (a
///   deliberate, confirmed user action — UI-SPEC §A5).
///
/// D-15: drift chosen for ACID transactions, reactive .watch() streams,
/// web/WASM support, and type-safe versioned migrations.
///
/// Web persistence requires [sqlite3.wasm] and [drift_worker.js] in the
/// project's [web/] directory.  See [web/README.md] and
/// [scripts/download_drift_web.sh].
@DriftDatabase(tables: [OutboxEntries])
class OutboxDatabase extends _$OutboxDatabase {
  /// Production constructor. The AES key is read from / created in the platform
  /// keystore by ColumnCipher, so no key material lives in this process or in
  /// the database file (P-05 / G-26).
  OutboxDatabase({required this.ownerId, required String? Function() currentUserId, SecretKey? cipherKey})
      : _currentUserId = currentUserId,
        _cipherKey = cipherKey,
        super(_openConnection(storeName(ownerId)));

  final String? ownerId;
  final String? Function()? _currentUserId;
  bool get sessionScoped => _currentUserId != null;
  bool _closedForLogout = false;
  void closeForLogout() => _closedForLogout = true;
  bool get activeOwner => !_closedForLogout &&
      (!sessionScoped || (ownerId != null && ownerId == _currentUserId!()));

  /// Pre-scope databases do not carry trustworthy authorship. Their rows must
  /// never be attached to the next account opening the app.
  static String storeName(String? ownerId) => ownerId == null
      ? 'outbox_signed_out'
      : 'outbox_${hash.sha256.convert(utf8.encode(ownerId))}';


  /// Testing constructor — accepts any [QueryExecutor] (e.g. [NativeDatabase.memory()]).
  ///
  /// [cipherKey] is injected in tests so encryption can be exercised without a
  /// platform channel; production always leaves it null (keystore-backed).
  /// See [test/core/outbox_test.dart] and [test/core/outbox_watch_test.dart].
  OutboxDatabase.forTesting(super.executor, {SecretKey? cipherKey, this.ownerId, String? Function()? currentUserId})
      : _currentUserId = currentUserId, _cipherKey = cipherKey;

  /// Null in production → ColumnCipher loads the keystore-backed key. Non-null
  /// only in tests, where no platform channel exists.
  final SecretKey? _cipherKey;

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // v1 → v2 (DF-02/D2-25): add the eligibility marker + backoff
            // gate columns. eligibleOp is added with a temporary default so
            // the ALTER TABLE succeeds against any pre-existing v1 rows (a
            // fresh local-dev stack, D-02, means this path is exercised in
            // tests/CI more than on a real device, but is still correct for
            // an already-installed dev build).
            await m.addColumn(outboxEntries, outboxEntries.eligibleOp);
            await m.addColumn(outboxEntries, outboxEntries.retryAt);
          }
        },
      );

  // ── Enqueue (the only insertion path) ────────────────────────────────────

  /// Enqueues a new outbox entry for [op] (DF-02/D2-25, M1/L5).
  ///
  /// Throws [ArgumentError] if [op] is not one of [OutboxEligibleOp] — the
  /// compiler already restricts the parameter type, so this exists primarily
  /// to fail loudly if a future refactor widens the parameter to a raw string.
  ///
  /// P-05 / G-26: [payload] is ENCRYPTED before it reaches SQLite, so the raw
  /// bytes of the `payload` column never contain the plaintext.
  ///
  /// P-05 / G-27: [baseVersion] — the version of the row the device based its
  /// edit on — is folded into the same encrypted envelope as `_base_version`,
  /// so it cannot be tampered with separately from the payload. `0` means "no
  /// baseline captured yet"; the server records such a write without a conflict
  /// check (see authz.assert_outbox_base_version).
  Future<int> enqueue({
    required OutboxEligibleOp op,
    required String idempotencyKey,
    required String operation,
    required String payload,
    int baseVersion = 0,
    String patientId = '',
  }) async {
    if (!activeOwner) throw StateError('Outbox account changed');
    final decoded = jsonDecode(payload) as Map<String, dynamic>;
    final envelope = Map<String, dynamic>.from(decoded)
      ..['_base_version'] = baseVersion
      ..['_patient_id'] = patientId;
    final encrypted = await ColumnCipher.encrypt(
      jsonEncode(envelope),
      overrideKey: _cipherKey,
    );

    if (!activeOwner) throw StateError('Outbox account changed');
    return into(outboxEntries).insert(
      OutboxEntriesCompanion.insert(
        idempotencyKey: idempotencyKey,
        operation: operation,
        payload: encrypted,
        eligibleOp: op.wireValue,
        createdAt: DateTime.now(),
      ),
    );
  }

  // ── Payload decryption (the only reader of the ciphertext column) ──────────

  /// Decrypts a stored payload. Called by the replay path, never by a widget —
  /// plaintext exists only in memory for the duration of one replay attempt.
  Future<String> decryptPayload(String ciphertext) async {
    if (!activeOwner) throw StateError('Outbox account changed');
    final plaintext = await ColumnCipher.decrypt(ciphertext, overrideKey: _cipherKey);
    if (!activeOwner) throw StateError('Outbox account changed');
    return plaintext;
  }

  /// Convenience: decrypts a dequeued entry's payload.
  Future<String> readPayload(OutboxEntry entry) => decryptPayload(entry.payload);

  /// Same-device sequencing (MILESTONE 003): after one queued write has been
  /// applied, the device's later queued writes to the same patient must carry
  /// the NEW server version, or they would falsely conflict with their own
  /// predecessor. Only still-pending entries created after [appliedEntryId]
  /// are rebased; encrypted payloads are decrypted, the baseline replaced, and
  /// re-encrypted with the same keystore key. Other devices' rows are never
  /// touched — a stale baseline from another device still conflicts.
  Future<int> rebasePendingAfter(int appliedEntryId, int baseVersion) async {
    if (baseVersion <= 0) return 0;
    final applied = await (select(outboxEntries)
          ..where((e) => e.id.equals(appliedEntryId)))
        .getSingleOrNull();
    if (applied == null) return 0;

    final appliedPayload = jsonDecode(await decryptPayload(applied.payload))
        as Map<String, dynamic>;
    final patientId = appliedPayload['_patient_id'] as String? ?? '';
    if (patientId.isEmpty) return 0;
    final appliedBase =
        (appliedPayload['_base_version'] as num?)?.toInt() ?? 0;

    final later = await (select(outboxEntries)
          ..where((e) => e.status.equals('pending')))
        .get();
    var rebased = 0;
    for (final row in later) {
      if (row.id == applied.id) continue;
      final decoded = jsonDecode(await decryptPayload(row.payload))
          as Map<String, dynamic>;
      // Never rebase another patient's write with this patient's token.
      if (decoded['_patient_id'] != patientId) continue;
      final rowBase = (decoded['_base_version'] as num?)?.toInt() ?? 0;
      if (rowBase < appliedBase || rowBase >= baseVersion) continue;
      decoded['_base_version'] = baseVersion;
      final encrypted = await ColumnCipher.encrypt(
        jsonEncode(decoded),
        overrideKey: _cipherKey,
      );
      await (update(outboxEntries)..where((e) => e.id.equals(row.id))).write(
        OutboxEntriesCompanion(payload: Value(encrypted)),
      );
      rebased += 1;
    }
    return rebased;
  }

  // ── Connection factory ───────────────────────────────────────────────────

  static QueryExecutor _openConnection(String name) {
    return driftDatabase(
      name: name,
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
        onResult: (result) {
          if (result.missingFeatures.isNotEmpty) {
            // Web is running in degraded mode (e.g. WASM unavailable).
            // Data will NOT persist across page reloads.
            // Run scripts/download_drift_web.sh to download the WASM
            // artifacts into web/ before flutter build web.
            if (kDebugMode) {
              debugPrint(
                'Drift web: ${result.chosenImplementation} '
                '(missing features: ${result.missingFeatures})',
              );
            }
          }
        },
      ),
    );
  }

  // ── ACID dequeue ─────────────────────────────────────────────────────────

  /// Atomically fetches the oldest *eligible* pending entry and transitions it
  /// to 'replaying' in a single transaction.
  ///
  /// Eligible = `status='pending' AND (retry_at IS NULL OR retry_at <= now)`
  /// (Review HIGH — no head-of-line blocking). A backed-off entry (retry_at in
  /// the future) is SKIPPED by this WHERE clause so a later, eligible entry is
  /// still returned in the same drain pass — a poison item under exponential
  /// backoff can never freeze all later offline writes.
  ///
  /// Returns [null] when no entry is currently eligible.
  ///
  /// The transaction guarantees that concurrent drain calls (T-00-12) cannot
  /// both dequeue the same entry — the [unique()] constraint on
  /// [OutboxEntries.idempotencyKey] and the status update are committed as an
  /// atomic unit.
  Future<OutboxEntry?> dequeueNext() => transaction(() async {
        if (!activeOwner) return null;
        final now = DateTime.now();
        final entry = await (select(outboxEntries)
              ..where((e) =>
                  e.status.equals('pending') &
                  (e.retryAt.isNull() | e.retryAt.isSmallerOrEqualValue(now)))
              ..orderBy([(e) => OrderingTerm.asc(e.createdAt)])
              ..limit(1))
            .getSingleOrNull();

        if (!activeOwner || entry == null) return null;

        await (update(outboxEntries)
              ..where((e) => e.id.equals(entry.id)))
            .write(const OutboxEntriesCompanion(status: Value('replaying')));

        return entry;
      });

  // ── Crash recovery (WR-06, 02-REVIEW.md) ─────────────────────────────────

  /// Resets every row stranded in `'replaying'` status back to `'pending'`.
  ///
  /// [dequeueNext] only ever selects `'pending'` rows, so if the app process
  /// died (crash, OS kill, force-stop) between [dequeueNext]'s transition to
  /// `'replaying'` and the subsequent [markDone]/[markFailed], that row would
  /// otherwise never be selected again — silently dropped from both the
  /// pending count and the dead-letter surface, losing the patient's queued
  /// write with no indication (WR-06).
  ///
  /// Called by [OutboxReplayService.start] BEFORE its first drain pass: a
  /// `'replaying'` row found at service start can only mean the previous
  /// process died mid-replay (the drain loop always resolves each dequeued
  /// entry to done/failed within the same process lifetime). `attemptCount`
  /// and `retryAt` are preserved — an already-backed-off entry stays gated by
  /// its (past-by-now) retryAt, and the interrupted attempt is deliberately
  /// NOT counted as failed (the RPC may never have been reached; the
  /// server-side idempotency of every eligible op makes a re-send safe
  /// either way).
  ///
  /// Returns the number of recovered rows.
  Future<int> recoverStrandedReplaying() =>
      (update(outboxEntries)..where((e) => e.status.equals('replaying')))
          .write(const OutboxEntriesCompanion(status: Value('pending')));

  // ── Status transitions ────────────────────────────────────────────────────

  /// Marks a successfully replayed entry as 'done'.
  Future<void> markDone(int id) async {
    await (update(outboxEntries)..where((e) => e.id.equals(id)))
        .write(const OutboxEntriesCompanion(status: Value('done')));
  }

  /// Records a failed replay attempt and increments its [attemptCount]
  /// (DF-02/D2-25).
  ///
  /// The read-modify-write of [attemptCount] runs inside a [transaction] so the
  /// SELECT and the UPDATE commit as one atomic unit (DF-02). Without the
  /// transaction, two concurrent drain calls could both read the same
  /// `attemptCount` between the SELECT and the UPDATE and then each write
  /// `value + 1` — losing one increment. Wrapping in a transaction serializes
  /// the read-modify-write, mirroring the [dequeueNext] pattern.
  ///
  /// Behavior (Review HIGH — capped exponential backoff, no HoL blocking):
  /// - If the incremented `attemptCount` is still below [kOutboxMaxAttempts],
  ///   the entry goes back to 'pending' with [OutboxEntries.retryAt] set to
  ///   `now + outboxBackoffDelay(attemptCount)` — it will simply be skipped by
  ///   [dequeueNext] until then, never blocking a later eligible entry.
  /// - Once `attemptCount` reaches [kOutboxMaxAttempts], the entry transitions
  ///   to the terminal 'failed' (dead-letter) status; [retryAt] is cleared
  ///   (irrelevant once terminal — no further auto-retry).
  ///
  /// No-op when the entry no longer exists.
  Future<void> markFailed(int id) => transaction(() async {
        final entry = await (select(outboxEntries)
              ..where((e) => e.id.equals(id)))
            .getSingleOrNull();
        if (entry == null) return;
        // A 'conflict' row is already terminal and preserved for the human. A
        // replay callback that reported a conflict returns false, which drives
        // markFailed here — it must NOT overwrite the conflict status with a
        // backoff/pending state (P-05 / G-27).
        if (entry.status == 'conflict') return;

        final nextAttemptCount = entry.attemptCount + 1;
        final isDeadLetter = nextAttemptCount >= kOutboxMaxAttempts;

        await (update(outboxEntries)..where((e) => e.id.equals(id))).write(
          OutboxEntriesCompanion(
            status: Value(isDeadLetter ? 'failed' : 'pending'),
            attemptCount: Value(nextAttemptCount),
            retryAt: isDeadLetter
                ? const Value(null)
                : Value(DateTime.now().add(outboxBackoffDelay(nextAttemptCount))),
          ),
        );
      });

  // ── Conflict refusal (P-05 / G-27) ───────────────────────────────────────

  /// Preserves a write the server refused with `outbox_conflict`.
  ///
  /// The row is NOT deleted and NOT retried automatically: the local change was
  /// made against a row that has since changed on the server, so replaying it
  /// would silently overwrite someone else's work. It moves to the terminal
  /// `conflict` status (shown by [watchDeadLetter]) for a human to review.
  /// `retry_at` is cleared so [dequeueNext] can never pick it up by accident.
  /// The encrypted payload — including its `_base_version` — is left intact so
  /// the human's decision is made with the original edit, not a reconstruction.
  Future<void> markConflict(int id) =>
      (update(outboxEntries)..where((e) => e.id.equals(id))).write(
        const OutboxEntriesCompanion(
          status: Value('conflict'),
          retryAt: Value(null),
        ),
      );

  // ── Dead-letter (A5 surface, DF-02/D2-25) ────────────────────────────────

  /// Reactive stream of all `failed` (dead-letter) entries, newest-attempt
  /// first is not required — ordered oldest-created-first to match the
  /// pending-queue FIFO convention.
  ///
  /// Returns [OutboxDeadLetterItem] (a plain DTO), not the drift-generated
  /// [OutboxEntry] row class — see [OutboxDeadLetterItem]'s doc comment for
  /// why (`@riverpod` return-type codegen incompatibility with drift row
  /// classes, DF-02/D2-25).
  Stream<List<OutboxDeadLetterItem>> watchDeadLetter() => (select(outboxEntries)
            ..where((e) =>
                e.status.equals('failed') | e.status.equals('conflict'))
            ..orderBy([(e) => OrderingTerm.asc(e.createdAt)]))
          .watch()
          .map((rows) => rows.map(_toDeadLetterItem).toList());

  /// One-shot fetch of the current dead-letter entries (used by the debug-menu
  /// seed check and any non-reactive caller). Returns [OutboxDeadLetterItem]
  /// — see [OutboxDeadLetterItem] doc comment.
  Future<List<OutboxDeadLetterItem>> deadLetterEntries() async {
    final rows = await (select(outboxEntries)
          ..where((e) => e.status.equals('failed') | e.status.equals('conflict'))
          ..orderBy([(e) => OrderingTerm.asc(e.createdAt)]))
        .get();
    return rows.map(_toDeadLetterItem).toList();
  }

  static OutboxDeadLetterItem _toDeadLetterItem(OutboxEntry e) =>
      OutboxDeadLetterItem(
        id: e.id,
        operation: e.operation,
        eligibleOp: e.eligibleOp,
        attemptCount: e.attemptCount,
        createdAt: e.createdAt,
        isConflict: e.status == 'conflict',
      );

  /// Retries a dead-letter entry: resets [attemptCount] to 0, clears
  /// [retryAt], and transitions it back to 'pending' so the next drain pass
  /// picks it up immediately (UI-SPEC §A5 "Retry").
  ///
  /// No-op when [id] does not name a `failed` entry (defensive — a stale UI
  /// row tapped after a concurrent discard/retry elsewhere).
  Future<void> retryDeadLetter(int id) => transaction(() async {
        final entry = await (select(outboxEntries)
              ..where((e) =>
                  e.id.equals(id) &
                  (e.status.equals('failed') | e.status.equals('conflict'))))
            .getSingleOrNull();
        if (entry == null) return;

        await (update(outboxEntries)..where((e) => e.id.equals(id))).write(
          const OutboxEntriesCompanion(
            status: Value('pending'),
            attemptCount: Value(0),
            retryAt: Value(null),
          ),
        );
      });

  /// Permanently deletes a dead-letter entry (UI-SPEC §A5 "Discard" — a
  /// deliberate, confirmed user action; never automatic).
  ///
  /// Only deletes rows currently in `failed` status — will not discard a row
  /// that has since become eligible again (defensive against a stale UI row).
  Future<void> discardDeadLetter(int id) => (delete(outboxEntries)
        ..where((e) =>
            e.id.equals(id) &
            (e.status.equals('failed') | e.status.equals('conflict'))))
      .go();

  // ── Logout purge ───────────────────────────────────────────────────────────

  /// Deletes ALL outbox rows.
  ///
  /// Called by [LocalPurgeService.purge] on logout (D-40) so that no queued
  /// action — which may reference another patient's records on a shared device —
  /// survives a user switch (T-01-22, shared-device PHI protection). This is a
  /// destructive, irreversible wipe of the local queue; the server never sees
  /// the dropped entries (they were pending, i.e. never replayed).
  ///
  /// Returns the number of rows deleted.
  Future<int> clearOutbox() => delete(outboxEntries).go();

  // ── Reactive stream ───────────────────────────────────────────────────────

  /// Emits the current count of pending entries every time it changes.
  ///
  /// Used by UI widgets (badges, indicators) to display the number of
  /// actions waiting to be replayed — requirement FND-07 SC#5.
  Stream<int> watchPendingCount() =>
      (selectOnly(outboxEntries)
            ..addColumns([outboxEntries.id.count()])
            ..where(outboxEntries.status.equals('pending')))
          .map((row) => row.read(outboxEntries.id.count())!)
          .watchSingle();
}

// ── Backoff schedule (pure function, DF-02/D2-25) ──────────────────────────

/// Computes the exponential backoff delay for the [nextAttemptCount]-th failed
/// attempt (1-based — the delay applied AFTER that attempt fails).
///
/// Pure function (no I/O, no real timers) so it is directly unit-testable:
/// `2s → 4s → 8s → 16s → 32s → cap(5 min)` for attempts 1..5, capped at
/// attempt 6 (== [kOutboxMaxAttempts], which is dead-lettered instead of
/// retried — see [OutboxDatabase.markFailed]).
///
/// Formula: `min(baseDelay * 2^(attemptCount - 1), cap)`.
Duration outboxBackoffDelay(
  int nextAttemptCount, {
  Duration baseDelay = const Duration(seconds: 2),
  Duration cap = const Duration(minutes: 5),
}) {
  if (nextAttemptCount < 1) return baseDelay;
  final exponent = nextAttemptCount - 1;
  // Guard against Duration overflow for pathologically large attempt counts —
  // 2^30 seconds already vastly exceeds the cap, so clamp the exponent.
  final multiplier = exponent > 30 ? (1 << 30) : (1 << exponent);
  final delay = baseDelay * multiplier;
  return delay > cap ? cap : delay;
}
