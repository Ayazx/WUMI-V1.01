import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/supabase_provider.dart';
import 'base_version.dart';
import 'outbox_database.dart';
import 'outbox_entries.dart' show OutboxDeadLetterItem;
import 'outbox_replay_service.dart';

part 'outbox_provider.g.dart';

/// After a write is applied, rebase this device's still-pending later writes to
/// the new server version so they cannot conflict with their own predecessor.
/// Another device's stale baseline is never rewritten — its conflict stands.
Future<void> _rebaseLaterWrites(Ref ref, OutboxEntry appliedEntry) async {
  final db = ref.read(outboxDatabaseProvider);
  final appliedPayload =
      jsonDecode(await db.decryptPayload(appliedEntry.payload))
          as Map<String, dynamic>;
  final patientId = appliedPayload['_patient_id'] as String? ?? '';
  if (patientId.isEmpty) return;
  final fresh = await capturePatientBaseVersion(
    ref,
    online: true,
    patientId: patientId,
  );
  if (fresh > 0) {
    await db.rebasePendingAfter(appliedEntry.id, fresh);
  }
}

// ── Provider 1: OutboxDatabase singleton ─────────────────────────────────────

/// Provides the [OutboxDatabase] drift singleton.
///
/// keepAlive: true — the database must live for the entire app lifecycle.
/// ref.onDispose closes the db connection on hot-restart or test teardown.
@Riverpod(keepAlive: true)
OutboxDatabase outboxDatabase(Ref ref) {
  final db = OutboxDatabase();
  ref.onDispose(db.close);
  return db;
}

// ── Provider 2: OutboxReplayServiceNotifier (class-based Notifier) ───────────

/// Manages the [OutboxReplayService] lifecycle as a class-based Riverpod
/// Notifier (D-16 / SC#5).
///
/// CRITICAL DESIGN NOTE:
/// This MUST be a class-based `Notifier`, NOT a void functional provider.
/// The void functional form has no `.notifier` accessor, so
/// `ref.read(outboxReplayServiceNotifierProvider.notifier).simulateOffline(val)`
/// in [HomeSkeletonScreen] would fail to compile.
///
/// The class-based form generates `outboxReplayServiceNotifierProvider` with
/// a `.notifier` accessor that returns the [OutboxReplayServiceNotifier]
/// instance, exposing [simulateOffline].
///
/// keepAlive: true — the service must live for the entire app lifecycle.
@Riverpod(keepAlive: true)
class OutboxReplayServiceNotifier extends _$OutboxReplayServiceNotifier {
  late OutboxReplayService _service;

  @override
  void build() {
    final supabase = ref.watch(supabaseClientProvider);
    _service = OutboxReplayService(
      outboxDb: ref.watch(outboxDatabaseProvider),
      connectivity: Connectivity(),
      // Phase 2 (CR-01/D2-25): replays a queued entry by calling the REAL
      // Supabase SECURITY DEFINER RPC named by entry.operation with the
      // entry's decoded payload as params. The three outbox-eligible ops
      // (identityEdit -> api_save_patient_identity, consentGrant ->
      // api_grant_consent, consentRevoke -> api_revoke_consent) are all
      // idempotent server-side (idempotencyKey / the consents upsert / the
      // immediate revoke UPDATE), so a retried replay cannot double-apply.
      replayCallback: (entry) async {
        final db = ref.read(outboxDatabaseProvider);
        try {
          // The payload is ciphertext at rest (P-05 / G-26). Plaintext exists
          // only here, in memory, for the duration of one replay attempt.
          final decoded = jsonDecode(await db.decryptPayload(entry.payload))
              as Map<String, dynamic>;

          // `_base_version` is the replay baseline, not an argument of the
          // target RPC. Pull it out of the encrypted envelope and hand it to
          // the database-owned conflict guard BEFORE applying anything.
          final baseVersion =
              (decoded.remove('_base_version') as num?)?.toInt() ?? 0;
          // `_patient_id` is queue metadata, never an RPC argument.
          decoded.remove('_patient_id');
          final params = Map<String, dynamic>.from(decoded);

          final verdict = await supabase.rpc('api_replay_outbox_write', params: {
            'p_idempotency_key': entry.idempotencyKey,
            'p_operation': entry.operation,
            'p_payload': params,
            'p_base_version': baseVersion,
          });
          if (verdict is Map && verdict['status'] == 'outbox_conflict') {
            // The target row changed while we were offline. The client does
            // NOT decide the rule — it only honours the database verdict and
            // keeps the write for the human (dead-letter view).
            await db.markConflict(entry.id);
            debugPrint(
              'OutboxReplayServiceNotifier: replay refused with outbox_conflict '
              'for ${entry.idempotencyKey}; preserved for review',
            );
            return false;
          }

          if (verdict is Map && verdict['status'] == 'already_recorded') {
            // The guard has PROOF of application (status='applied' since …0189). Skipping the target
            // on a mere pending row used to lose the write after a timeout — security H1.
            await _rebaseLaterWrites(ref, entry);
            return true;
          }

          // The target RPC compares this baseline against the row it is about to write (R1 CAS).
          // The guard's `pending` row alone is NOT proof of application.
          params['p_base_version'] = baseVersion;
          await supabase.rpc(entry.operation, params: params);
          // Only the target's success proves the mutation applied. The guard's pending row does not.
          await supabase.rpc('api_mark_outbox_applied', params: {
            'p_idempotency_key': entry.idempotencyKey,
          });
          // This device's own later queued writes must not conflict with the
          // version change this write just made (MILESTONE 003).
          await _rebaseLaterWrites(ref, entry);
          return true;
        } on PostgrestException catch (e) {
          if (e.message.contains('outbox_conflict')) {
            // The hard-stop guard raised; same preservation path.
            await db.markConflict(entry.id);
            return false;
          }
          // A server-side rejection (validation failure, not_authorized,
          // etc.) is NOT retryable — but we still report failure so the
          // entry goes through the normal backoff/dead-letter path rather
          // than being silently dropped as "done".
          debugPrint(
            'OutboxReplayServiceNotifier: replay failed for '
            '${entry.idempotencyKey} (${entry.operation}): ${e.message}',
          );
          return false;
        }
      },
    );
    _service.start();
    ref.onDispose(_service.dispose);
  }

  /// Toggles simulated-offline mode for the Phase 0 outbox demonstrator.
  ///
  /// When [offline] is [true], the drain loop is suppressed even when the
  /// device has real connectivity — allowing the UI switch in
  /// [HomeSkeletonScreen] to demonstrate queue-then-drain behaviour.
  /// When set back to [false], triggers an immediate drain if online (SC#5).
  void simulateOffline(bool offline) => _service.simulateOffline(offline);
}

// ── Provider 3: outboxPendingCount stream ────────────────────────────────────

/// Reactive [Stream<int>] counting pending outbox entries.
///
/// Used by [HomeSkeletonScreen] for the live pending-count badge (SC#5).
/// Re-emits every time an entry is enqueued, marked done, or marked failed.
@riverpod
Stream<int> outboxPendingCount(Ref ref) {
  return ref.watch(outboxDatabaseProvider).watchPendingCount();
}

// ── Provider 4: outboxDeadLetter stream (DF-02/D2-25, A5 surface) ───────────

/// Reactive list of `failed` (dead-letter) outbox entries.
///
/// Used by [OutboxDeadLetterScreen] (UI-SPEC §A5) to render the per-item
/// Retry/Discard list. Re-emits whenever an entry dead-letters (max-attempts
/// reached), is retried (leaves the failed set), or is discarded.
@riverpod
Stream<List<OutboxDeadLetterItem>> outboxDeadLetter(Ref ref) {
  return ref.watch(outboxDatabaseProvider).watchDeadLetter();
}
