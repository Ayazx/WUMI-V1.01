import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../data/pharmacy_inbox_repository.dart';
import '../domain/pharmacy_inbox.dart';

part 'pharmacy_inbox_provider.g.dart';

/// The injectable [PharmacyInboxRepository]. keepAlive — the shared convention; also
/// the **keepAlive surface the inline Accept claim routes through** (never an
/// autoDispose notifier method invoked from a transient row/sheet — the DF-56/DF-63
/// disposed-`Ref` foot-gun, T-06-24).
@Riverpod(keepAlive: true)
PharmacyInboxRepository pharmacyInboxRepository(Ref ref) =>
    PharmacyInboxRepository(ref.watch(supabaseClientProvider));

/// The realtime pharmacy-prescription inbox (RX-03, D6-02/D6-26) — a wholesale clone
/// of the shipped Phase-5 lab-inbox keepAlive channel notifier, subscribed to the
/// **masked `public.pharmacy_inbox_feed` projection** (D6-39), NEVER
/// `medication_requests`. Built to the same keepAlive channel-owning shape so the
/// long-lived socket is never owned by an autoDispose provider that can be torn down
/// mid-stream (DF-56/DF-63).
///
/// The masking is guaranteed by the projection: the feed has no drug/dosage/cipher
/// column, so `postgres_changes` on it — evaluating the feed's SELECT policy PER
/// SUBSCRIBER — cannot deliver a drug name even in principle (the boundary is the
/// FEED's RLS policy, not a client filter).
///
/// Lifecycle (mirrors lab_inbox_provider):
///   * **keepAlive** — owns the [RealtimeChannel] for the inbox's lifetime; torn down
///     deterministically in [Ref.onDispose] with `removeChannel` (also fires on every
///     `invalidateSelf` rebuild).
///   * **Auth-gated subscribe** — mounts the channel only AFTER an authenticated
///     session exists; a channel that joins as `anon` silently delivers 0 rows.
///     Signed out → an empty inbox, no socket.
///   * **Auth-state teardown/re-mount** — `ref.listen`s [authStateProvider] and
///     `invalidateSelf`s on SIGN-OUT (uid→null) or a PHARMACY/USER swap (uid→uid'), so
///     the socket never lingers under a revoked/rotated JWT. A token refresh keeps the
///     SAME uid → NOT re-subscribed (the SDK re-attaches the token automatically).
///   * **Reconcile, don't trust removal** — a row claimed by ANOTHER pharmacy leaves
///     that pharmacy's RLS view with NO event, so cross-pharmacy removal is reconciled
///     by refetch-on-(re)subscribe + the idempotent losing claim, NOT by realtime.
///   * **D6-26 hybrid arrival** — idle-at-top inserts reconcile live; while scrolled
///     they buffer behind the "N new prescriptions" pill (never jump the list).
///   * **Socket-drop fallback (D6-02)** — a `channelError`/`timedOut` shows the quiet
///     "Reconnecting…" affordance + starts short-interval polling.
///
/// **Accept is NOT a method here** — the inline claim routes through
/// [pharmacyInboxRepositoryProvider] directly (T-06-24); this notifier only reconciles.
@Riverpod(keepAlive: true)
class PharmacyInboxNotifier extends _$PharmacyInboxNotifier {
  RealtimeChannel? _channel;
  Timer? _pollTimer;
  Timer? _heartbeatTimer;

  /// Whether the list is idle at the top (drives D6-26: live-insert vs buffer).
  bool _idleAtTop = true;

  /// The uid the current channel is bound to — the teardown/re-mount diff key.
  String? _boundUid;

  /// The build-cycle token. Every [Ref.onDispose] (an `invalidateSelf` rebuild AND
  /// the final container dispose) bumps it, so callbacks captured by an EARLIER
  /// cycle — the old channel's late socket events, a stale poll tick, a
  /// `_reconcile` resolving after teardown — compare their captured value and
  /// early-return instead of touching `state` (which throws post-dispose).
  ///
  /// ⚠ DF-91: this MUST be a per-cycle token, never a one-way boolean. Riverpod
  /// REUSES the notifier instance across rebuilds, so a `bool _disposed` set in
  /// onDispose and never reset muted every callback of every LATER cycle too —
  /// one sign-out/sign-in (or any auth-listener invalidate) and the fresh
  /// channel's `subscribed`/event callbacks were silently swallowed forever:
  /// no live-push, no channelError polling, an inbox that stales without any
  /// visible failure. Reproduced on-device at the 06-13 close (2026-07-22).
  int _generation = 0;

  @override
  Future<PharmacyInbox> build() async {
    final supabase = ref.watch(supabaseClientProvider);
    // Bind to the session identity synchronously (same source as the auth gate), so a
    // token refresh (which re-emits the SAME uid) does not needlessly re-subscribe.
    _boundUid = supabase.auth.currentUser?.id;

    // Tear down + re-mount on SIGN-OUT / PHARMACY-USER swap. Compare the
    // authStateProvider uid to the uid this channel is bound to: null→uid (sign in),
    // uid→null (sign out), uid→uid' (swap) all re-mount; uid→uid (token refresh) is a
    // no-op.
    ref.listen(authStateProvider, (previous, next) {
      final nextUid = next.value?.id;
      if (nextUid != _boundUid) {
        ref.invalidateSelf();
      }
    });

    // Deterministic teardown — never leak the socket. Fires on `invalidateSelf`'s
    // rebuild AND on container dispose. Bumping [_generation] is what retires this
    // cycle's callbacks (see the field doc — never a sticky boolean).
    ref.onDispose(() {
      _generation++;
      _stopPolling();
      _stopHeartbeat();
      final channel = _channel;
      _channel = null;
      if (channel != null) supabase.removeChannel(channel);
    });

    // This build cycle's token — captured AFTER the onDispose registration so any
    // later dispose bump makes it stale.
    final gen = _generation;

    // Subscribe only after an authenticated session exists.
    final session = supabase.auth.currentSession;
    if (session == null) {
      return const PharmacyInbox.empty();
    }

    // Mount the realtime channel independently of the initial list read: a transient
    // initial-load failure must NOT leave the inbox permanently socket-less.
    // Retry/pull-to-refresh only call _reconcile (never re-subscribe), so without a
    // channel here the inbox would silently receive no live inserts and no polling
    // until an auth-uid change or app restart. On failure we STILL subscribe (the
    // on-join _reconcile + the channelError polling fallback then recover the list once
    // connectivity returns), then rethrow so the UI shows the initial error state.
    //
    // The heartbeat (DF-91 belt-and-braces) starts either way: even if some future
    // failure mode kills the channel WITHOUT surfacing a status callback, the inbox
    // reconciles from the authoritative RPC at most [_heartbeatInterval] later —
    // a silent realtime outage can never stale the inbox indefinitely.
    try {
      final inbox = await ref.read(pharmacyInboxRepositoryProvider).load();
      _subscribe(supabase, gen);
      _startHeartbeat();
      return inbox;
    } catch (_) {
      _subscribe(supabase, gen);
      _startHeartbeat();
      rethrow;
    }
  }

  void _subscribe(SupabaseClient supabase, int gen) {
    _channel = supabase
        .channel('pharmacy-inbox')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pharmacy_inbox_feed',
          // NO client filter — the feed's pharmacy-scoped RLS SELECT policy IS the
          // whole boundary (D6-39); the client never widens visibility, and the feed
          // has no drug column to leak.
          callback: (payload) => _onChange(payload, gen),
        )
        .subscribe((status, error) {
          if (gen != _generation) return; // a retired cycle's socket status
          if (status == RealtimeSubscribeStatus.subscribed) {
            _stopPolling();
            // Refetch on (re)join — clears rows claimed by OTHER pharmacies (which emit
            // no removal event) + catches anything missed while disconnected. Fires on
            // first join AND on each rejoin.
            _reconcile();
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            _setConnection(PharmacyInboxConnection.reconnecting);
            _startPolling(); // short-interval polling fallback (D6-02)
          }
        });
  }

  void _onChange(PostgresChangePayload payload, int gen) {
    if (gen != _generation) return; // a retired cycle's late realtime event
    applyRealtimeSignal(
      isInsert: payload.eventType == PostgresChangeEvent.insert,
    );
  }

  /// The D6-26 buffer-vs-live-insert decision, split out so it is unit-testable
  /// without constructing a realtime payload. An INSERT while the list is SCROLLED
  /// buffers behind the "N new prescriptions" pill (never jumps the list); an INSERT
  /// while IDLE-AT-TOP, or any UPDATE the pharmacy can still see, reconciles from the
  /// authoritative list read — the visibility join lives server-side, and realtime is
  /// add/own-transition only, so refetch is the source of truth.
  @visibleForTesting
  void applyRealtimeSignal({required bool isInsert}) {
    final current = state.value;
    if (isInsert && !_idleAtTop) {
      if (current != null) {
        state = AsyncData(current.copyWith(newCount: current.newCount + 1));
      }
    } else {
      _reconcile();
    }
  }

  /// The screen reports its scroll position; drives whether the next arrival inserts
  /// live or buffers behind the pill (D6-26).
  void setIdleAtTop(bool atTop) => _idleAtTop = atTop;

  /// "N new prescriptions" pill tap — flush the buffer by refetching the authoritative
  /// list and clearing the count. The screen scrolls to top after this resolves.
  Future<void> flushNewScripts() => _reconcile();

  /// Pull-to-refresh / Retry.
  Future<void> refresh() => _reconcile();

  Future<void> _reconcile() async {
    final gen = _generation; // stale if a dispose/rebuild lands during the await
    try {
      final inbox = await ref.read(pharmacyInboxRepositoryProvider).load();
      if (gen != _generation) return; // retired during the await → never touch state
      state = AsyncData(inbox);
    } catch (error, stack) {
      if (gen != _generation) return;
      final current = state.value;
      if (current != null) {
        // Keep the last-good queue on a transient refetch failure (UI-SPEC P2 —
        // "Showing the last-loaded prescriptions"), flagged reconnecting.
        state = AsyncData(
          current.copyWith(connection: PharmacyInboxConnection.reconnecting),
        );
      } else {
        state = AsyncError(error, stack);
      }
    }
  }

  void _setConnection(PharmacyInboxConnection connection) {
    // Reached only from gen-gated callbacks (see _subscribe), so the cycle is live.
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(connection: connection));
    }
  }

  void _startPolling() {
    _pollTimer ??=
        Timer.periodic(const Duration(seconds: 12), (_) => _reconcile());
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// DF-91 belt-and-braces: a LOW-frequency reconcile that runs for the whole life
  /// of a build cycle, independent of channel status. The 12s [_startPolling] loop
  /// only engages when the SDK REPORTS a channelError/timeout — the DF-91 incident
  /// showed a channel can die (or be muted) without any status callback ever
  /// surfacing, leaving the inbox silently stale. This timer bounds that failure
  /// mode: whatever happens to the socket, the queue re-syncs from the
  /// authoritative RPC at most one interval later. Cancelled in onDispose.
  static const Duration _heartbeatInterval = Duration(seconds: 60);

  void _startHeartbeat() {
    _heartbeatTimer ??=
        Timer.periodic(_heartbeatInterval, (_) => _reconcile());
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }
}
