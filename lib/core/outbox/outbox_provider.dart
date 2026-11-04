import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/supabase_provider.dart';
import 'outbox_database.dart';
import 'outbox_entries.dart' show OutboxDeadLetterItem;
import 'outbox_replay_service.dart';

part 'outbox_provider.g.dart';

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
        try {
          final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
          await supabase.rpc(entry.operation, params: payload);
          return true;
        } on PostgrestException catch (e) {
          // A server-side rejection (validation failure, not_authorized,
          // etc.) is NOT retryable — but we still report failure so the
          // entry goes through the normal backoff/dead-letter path rather
          // than being silently dropped as "done". A future refinement
          // could classify PostgrestException.code to short-circuit
          // straight to dead-letter for permanent failures; for now every
          // failure (transient network OR permanent server rejection) is
          // treated uniformly by the existing exponential-backoff +
          // max-attempts machinery (outbox_database.dart).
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
