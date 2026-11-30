import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'outbox_database.dart';

/// Listens to network connectivity changes and drains the offline outbox when
/// the device comes back online (FND-07 / D-16).
///
/// Design:
/// - Accepts an [OutboxDatabase] and a [Connectivity] instance via
///   constructor so both are mockable/testable.
/// - Accepts a [replayCallback] — a caller-supplied function that performs
///   the actual server-side operation (Supabase RPC, HTTP call, etc.).
///   The outbox primitive is deliberately decoupled from auth/RPC details,
///   which arrive in Phase 1.
/// - Prevents concurrent drains via [_draining] flag (T-00-12); the ACID
///   transaction in [OutboxDatabase.dequeueNext] provides a second guard
///   at the DB level.
/// - Uses [idempotencyKey] from each entry; the server-side RPC (Phase 1)
///   must accept this key and treat a duplicate as a no-op (T-00-11).
///
/// Usage:
/// ```dart
/// final service = OutboxReplayService(
///   outboxDb: ref.read(outboxDatabaseProvider),
///   connectivity: Connectivity(),
///   replayCallback: (entry) async {
///     // Phase 1 will provide the real Supabase RPC call here
///     return true;
///   },
/// );
/// service.start();
/// // Later, on dispose:
/// service.dispose();
/// ```
class OutboxReplayService {
  OutboxReplayService({
    required OutboxDatabase outboxDb,
    required Connectivity connectivity,
    required Future<bool> Function(OutboxEntry entry) replayCallback,
  })  : _outboxDb = outboxDb,
        _connectivity = connectivity,
        _replayCallback = replayCallback;

  final OutboxDatabase _outboxDb;
  final Connectivity _connectivity;
  final Future<bool> Function(OutboxEntry entry) _replayCallback;

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _draining = false;

  /// When [true], the service acts as if the device is offline — drain calls
  /// are skipped even when connectivity_plus reports online (D-16 / SC#5
  /// outbox demonstrator switch).
  bool _simulatedOffline = false;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Starts listening to connectivity changes.
  ///
  /// Call once after construction (e.g. in a Riverpod provider or
  /// initState-equivalent).  Recovers any entry a previous process left
  /// stranded in `'replaying'` status (WR-06 — the app was killed between
  /// dequeue and markDone/markFailed; such a row would otherwise never be
  /// selected again), THEN performs an immediate drain check so any entries
  /// queued while the app was last offline are replayed on start.
  void start() {
    _subscription = _connectivity.onConnectivityChanged.listen(
      _onConnectivityChanged,
      onError: (Object err) {
        debugPrint('OutboxReplayService: connectivity stream error — $err');
      },
    );

    // Recovery MUST complete before the first drain pass so the recovered
    // rows are visible to it (dequeueNext only selects 'pending'), then
    // check current connectivity — device may already be online.
    _outboxDb.recoverStrandedReplaying().then((recovered) {
      if (recovered > 0) {
        debugPrint(
          'OutboxReplayService: recovered $recovered entr'
          '${recovered == 1 ? 'y' : 'ies'} stranded in replaying status by a '
          'previous process (WR-06)',
        );
      }
      return _connectivity.checkConnectivity();
    }).then((results) {
      if (_isOnline(results)) _drain();
    }).catchError((Object err) {
      // A failed startup recovery/connectivity check must never crash app
      // startup (this chain runs unawaited from start()). Recovery is
      // re-attempted on the next service start, and the connectivity-change
      // listener above still triggers drains regardless.
      debugPrint('OutboxReplayService: startup recovery/drain chain — $err');
    });
  }

  /// Cancels the connectivity subscription.  Call when the service is no
  /// longer needed (e.g. app shutdown or provider dispose).
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Simulates an offline or online state for the Phase 0 outbox demonstrator
  /// (D-16 / SC#5).
  ///
  /// When [offline] is [true] the drain loop is suppressed even if the device
  /// reports a real network connection — allowing the UI switch in
  /// [HomeSkeletonScreen] to demonstrate queue-then-drain behaviour without
  /// requiring a real Supabase backend.
  ///
  /// When set back to [false] while the device is actually online, triggers
  /// an immediate drain so queued entries are replayed right away.
  void simulateOffline(bool offline) {
    _simulatedOffline = offline;
    debugPrint(
      'OutboxReplayService: simulateOffline=$offline',
    );
    if (!offline) {
      // Re-check real connectivity; drain if online.
      _connectivity.checkConnectivity().then((results) {
        if (_isOnline(results)) _drain();
      }).catchError((Object e) {
        debugPrint(
          'OutboxReplayService: connectivity check failed (${e.runtimeType})',
        );
      });
    }
  }

  // ── Connectivity handler ──────────────────────────────────────────────────

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    if (_simulatedOffline) {
      debugPrint('OutboxReplayService: connectivity changed but simulated-offline is active — drain suppressed');
      return;
    }
    if (_isOnline(results)) {
      debugPrint('OutboxReplayService: online — starting drain');
      _drain();
    } else {
      debugPrint('OutboxReplayService: offline — drain paused');
    }
  }

  /// Returns [true] when at least one of the reported connectivity results
  /// indicates a usable network interface.
  ///
  /// connectivity_plus v7.x emits [List<ConnectivityResult>]; check for wifi
  /// or mobile (T-00-16 note: detection only — never used as a write gate).
  static bool _isOnline(List<ConnectivityResult> results) {
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.mobile) ||
        results.contains(ConnectivityResult.ethernet);
  }

  // ── Drain loop ────────────────────────────────────────────────────────────

  /// Drains all currently-eligible outbox entries sequentially.
  ///
  /// Protected by [_draining] flag so concurrent connectivity-change events
  /// (e.g. wifi → mobile in rapid succession) don't spawn parallel drains
  /// (T-00-12).  The underlying [OutboxDatabase.dequeueNext] ACID transaction
  /// provides a second concurrency guard at the DB level.
  ///
  /// No head-of-line blocking (Review HIGH, DF-02/D2-25): on a failed replay,
  /// [OutboxDatabase.markFailed] schedules the entry's next-eligible time via
  /// `retryAt` (capped exponential backoff) instead of leaving it 'pending'
  /// with no gate. The loop CONTINUES to the next iteration rather than
  /// breaking on failure — [OutboxDatabase.dequeueNext]'s
  /// `retry_at IS NULL OR retry_at <= now` filter means the just-backed-off
  /// entry is simply skipped, and a later, still-eligible entry is returned
  /// instead. A poison item under backoff therefore can never freeze the rest
  /// of the queue. The loop terminates when [OutboxDatabase.dequeueNext]
  /// returns null — either the queue is empty, or every remaining pending
  /// entry is currently backed off.
  Future<void> _drain() async {
    if (_simulatedOffline) {
      debugPrint('OutboxReplayService: drain suppressed — simulated-offline is active');
      return;
    }
    if (_draining) {
      debugPrint('OutboxReplayService: drain already in progress — skipping');
      return;
    }
    _draining = true;

    try {
      while (true) {
        final entry = await _outboxDb.dequeueNext();
        if (entry == null) break; // no eligible entry remains

        debugPrint(
          'OutboxReplayService: replaying entry '
          '${entry.id} (${entry.operation}) '
          'idempotencyKey=${entry.idempotencyKey}',
        );

        bool success;
        try {
          success = await _replayCallback(entry);
        } catch (e) {
          debugPrint('OutboxReplayService: callback threw — $e');
          success = false;
        }

        if (success) {
          await _outboxDb.markDone(entry.id);
          debugPrint('OutboxReplayService: entry ${entry.id} done');
        } else {
          await _outboxDb.markFailed(entry.id);
          debugPrint(
            'OutboxReplayService: entry ${entry.id} failed — attemptCount '
            'incremented; either backed off (retryAt set) or dead-lettered '
            '(kOutboxMaxAttempts reached). Continuing the drain so a later, '
            'still-eligible entry is not blocked (no head-of-line blocking).',
          );
          // Do NOT break: continue draining. dequeueNext()'s retry_at gate
          // ensures this same entry won't be picked up again until it's
          // eligible, so we can't spin forever on it — we simply move on to
          // whatever else is eligible right now.
        }
      }
    } finally {
      _draining = false;
    }
  }
}
