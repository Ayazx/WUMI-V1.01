// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pharmacy_inbox_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PharmacyInboxRepository]. keepAlive — the shared convention; also
/// the **keepAlive surface the inline Accept claim routes through** (never an
/// autoDispose notifier method invoked from a transient row/sheet — the DF-56/DF-63
/// disposed-`Ref` foot-gun, T-06-24).

@ProviderFor(pharmacyInboxRepository)
final pharmacyInboxRepositoryProvider = PharmacyInboxRepositoryProvider._();

/// The injectable [PharmacyInboxRepository]. keepAlive — the shared convention; also
/// the **keepAlive surface the inline Accept claim routes through** (never an
/// autoDispose notifier method invoked from a transient row/sheet — the DF-56/DF-63
/// disposed-`Ref` foot-gun, T-06-24).

final class PharmacyInboxRepositoryProvider
    extends
        $FunctionalProvider<
          PharmacyInboxRepository,
          PharmacyInboxRepository,
          PharmacyInboxRepository
        >
    with $Provider<PharmacyInboxRepository> {
  /// The injectable [PharmacyInboxRepository]. keepAlive — the shared convention; also
  /// the **keepAlive surface the inline Accept claim routes through** (never an
  /// autoDispose notifier method invoked from a transient row/sheet — the DF-56/DF-63
  /// disposed-`Ref` foot-gun, T-06-24).
  PharmacyInboxRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pharmacyInboxRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pharmacyInboxRepositoryHash();

  @$internal
  @override
  $ProviderElement<PharmacyInboxRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PharmacyInboxRepository create(Ref ref) {
    return pharmacyInboxRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PharmacyInboxRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PharmacyInboxRepository>(value),
    );
  }
}

String _$pharmacyInboxRepositoryHash() =>
    r'eb30415608fb78676a6df88ce2df6f107b27a513';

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

@ProviderFor(PharmacyInboxNotifier)
final pharmacyInboxProvider = PharmacyInboxNotifierProvider._();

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
final class PharmacyInboxNotifierProvider
    extends $AsyncNotifierProvider<PharmacyInboxNotifier, PharmacyInbox> {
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
  PharmacyInboxNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pharmacyInboxProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pharmacyInboxNotifierHash();

  @$internal
  @override
  PharmacyInboxNotifier create() => PharmacyInboxNotifier();
}

String _$pharmacyInboxNotifierHash() =>
    r'3c57d197eef5375483d711ab4c6a34803f1c8f39';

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

abstract class _$PharmacyInboxNotifier extends $AsyncNotifier<PharmacyInbox> {
  FutureOr<PharmacyInbox> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<PharmacyInbox>, PharmacyInbox>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<PharmacyInbox>, PharmacyInbox>,
              AsyncValue<PharmacyInbox>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
