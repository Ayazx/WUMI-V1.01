// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lab_inbox_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [LabInboxRepository]. keepAlive — the shared convention; also
/// the **keepAlive surface the inline Accept claim routes through** (never an
/// autoDispose notifier method invoked from a transient row/sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-13).

@ProviderFor(labInboxRepository)
final labInboxRepositoryProvider = LabInboxRepositoryProvider._();

/// The injectable [LabInboxRepository]. keepAlive — the shared convention; also
/// the **keepAlive surface the inline Accept claim routes through** (never an
/// autoDispose notifier method invoked from a transient row/sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-13).

final class LabInboxRepositoryProvider
    extends
        $FunctionalProvider<
          LabInboxRepository,
          LabInboxRepository,
          LabInboxRepository
        >
    with $Provider<LabInboxRepository> {
  /// The injectable [LabInboxRepository]. keepAlive — the shared convention; also
  /// the **keepAlive surface the inline Accept claim routes through** (never an
  /// autoDispose notifier method invoked from a transient row/sheet — the
  /// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-13).
  LabInboxRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labInboxRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labInboxRepositoryHash();

  @$internal
  @override
  $ProviderElement<LabInboxRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LabInboxRepository create(Ref ref) {
    return labInboxRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LabInboxRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LabInboxRepository>(value),
    );
  }
}

String _$labInboxRepositoryHash() =>
    r'1e55f421a9385eb6c9cf4ddabd68ee37d1b20245';

/// The realtime lab-order inbox — the project's FIRST Supabase `postgres_changes`
/// surface (LAB-02, D5-02/D5-30). Built VERBATIM to the RESEARCH §1e keepAlive
/// channel-owning shape so the long-lived socket is never owned by an autoDispose
/// provider that can be torn down mid-stream (DF-56/DF-63).
///
/// Lifecycle (RESEARCH §1c/§1d/§1e/§1f):
///   * **keepAlive** — owns the [RealtimeChannel] for the inbox's lifetime; torn
///     down deterministically in [Ref.onDispose] with `removeChannel` (also fires
///     on every `invalidateSelf` rebuild).
///   * **Auth-gated subscribe (§1d)** — mounts the channel only AFTER an
///     authenticated session exists; a channel that joins as `anon` silently
///     delivers 0 rows. Signed out → an empty inbox, no socket.
///   * **C14 auth-state teardown/re-mount** — `ref.listen`s [authStateProvider]
///     and `invalidateSelf`s on SIGN-OUT (uid→null) or a LAB/USER swap (uid→uid'),
///     so the socket never lingers under a revoked/rotated JWT. A token refresh
///     keeps the SAME uid → NOT re-subscribed (the SDK re-attaches the token to
///     the socket automatically; §1d).
///   * **Reconcile, don't trust removal (§1b)** — a row claimed by ANOTHER lab
///     leaves that lab's RLS view with NO event, so cross-lab removal is
///     reconciled by refetch-on-(re)subscribe + the idempotent losing claim, NOT
///     by realtime.
///   * **D5-30 hybrid arrival** — idle-at-top inserts reconcile live; while
///     scrolled they buffer behind the "N new orders" pill (never jump the list).
///   * **Socket-drop fallback (D5-02)** — a `channelError`/`timedOut` shows the
///     quiet "Reconnecting…" affordance + starts short-interval polling.
///
/// **Accept is NOT a method here** — the inline claim routes through
/// [labInboxRepositoryProvider] directly (T-05-13); this notifier only reconciles.

@ProviderFor(LabInboxNotifier)
final labInboxProvider = LabInboxNotifierProvider._();

/// The realtime lab-order inbox — the project's FIRST Supabase `postgres_changes`
/// surface (LAB-02, D5-02/D5-30). Built VERBATIM to the RESEARCH §1e keepAlive
/// channel-owning shape so the long-lived socket is never owned by an autoDispose
/// provider that can be torn down mid-stream (DF-56/DF-63).
///
/// Lifecycle (RESEARCH §1c/§1d/§1e/§1f):
///   * **keepAlive** — owns the [RealtimeChannel] for the inbox's lifetime; torn
///     down deterministically in [Ref.onDispose] with `removeChannel` (also fires
///     on every `invalidateSelf` rebuild).
///   * **Auth-gated subscribe (§1d)** — mounts the channel only AFTER an
///     authenticated session exists; a channel that joins as `anon` silently
///     delivers 0 rows. Signed out → an empty inbox, no socket.
///   * **C14 auth-state teardown/re-mount** — `ref.listen`s [authStateProvider]
///     and `invalidateSelf`s on SIGN-OUT (uid→null) or a LAB/USER swap (uid→uid'),
///     so the socket never lingers under a revoked/rotated JWT. A token refresh
///     keeps the SAME uid → NOT re-subscribed (the SDK re-attaches the token to
///     the socket automatically; §1d).
///   * **Reconcile, don't trust removal (§1b)** — a row claimed by ANOTHER lab
///     leaves that lab's RLS view with NO event, so cross-lab removal is
///     reconciled by refetch-on-(re)subscribe + the idempotent losing claim, NOT
///     by realtime.
///   * **D5-30 hybrid arrival** — idle-at-top inserts reconcile live; while
///     scrolled they buffer behind the "N new orders" pill (never jump the list).
///   * **Socket-drop fallback (D5-02)** — a `channelError`/`timedOut` shows the
///     quiet "Reconnecting…" affordance + starts short-interval polling.
///
/// **Accept is NOT a method here** — the inline claim routes through
/// [labInboxRepositoryProvider] directly (T-05-13); this notifier only reconciles.
final class LabInboxNotifierProvider
    extends $AsyncNotifierProvider<LabInboxNotifier, LabInbox> {
  /// The realtime lab-order inbox — the project's FIRST Supabase `postgres_changes`
  /// surface (LAB-02, D5-02/D5-30). Built VERBATIM to the RESEARCH §1e keepAlive
  /// channel-owning shape so the long-lived socket is never owned by an autoDispose
  /// provider that can be torn down mid-stream (DF-56/DF-63).
  ///
  /// Lifecycle (RESEARCH §1c/§1d/§1e/§1f):
  ///   * **keepAlive** — owns the [RealtimeChannel] for the inbox's lifetime; torn
  ///     down deterministically in [Ref.onDispose] with `removeChannel` (also fires
  ///     on every `invalidateSelf` rebuild).
  ///   * **Auth-gated subscribe (§1d)** — mounts the channel only AFTER an
  ///     authenticated session exists; a channel that joins as `anon` silently
  ///     delivers 0 rows. Signed out → an empty inbox, no socket.
  ///   * **C14 auth-state teardown/re-mount** — `ref.listen`s [authStateProvider]
  ///     and `invalidateSelf`s on SIGN-OUT (uid→null) or a LAB/USER swap (uid→uid'),
  ///     so the socket never lingers under a revoked/rotated JWT. A token refresh
  ///     keeps the SAME uid → NOT re-subscribed (the SDK re-attaches the token to
  ///     the socket automatically; §1d).
  ///   * **Reconcile, don't trust removal (§1b)** — a row claimed by ANOTHER lab
  ///     leaves that lab's RLS view with NO event, so cross-lab removal is
  ///     reconciled by refetch-on-(re)subscribe + the idempotent losing claim, NOT
  ///     by realtime.
  ///   * **D5-30 hybrid arrival** — idle-at-top inserts reconcile live; while
  ///     scrolled they buffer behind the "N new orders" pill (never jump the list).
  ///   * **Socket-drop fallback (D5-02)** — a `channelError`/`timedOut` shows the
  ///     quiet "Reconnecting…" affordance + starts short-interval polling.
  ///
  /// **Accept is NOT a method here** — the inline claim routes through
  /// [labInboxRepositoryProvider] directly (T-05-13); this notifier only reconciles.
  LabInboxNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labInboxProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labInboxNotifierHash();

  @$internal
  @override
  LabInboxNotifier create() => LabInboxNotifier();
}

String _$labInboxNotifierHash() => r'2a5b24bc31503b77b2f3031385188d9920dc8c65';

/// The realtime lab-order inbox — the project's FIRST Supabase `postgres_changes`
/// surface (LAB-02, D5-02/D5-30). Built VERBATIM to the RESEARCH §1e keepAlive
/// channel-owning shape so the long-lived socket is never owned by an autoDispose
/// provider that can be torn down mid-stream (DF-56/DF-63).
///
/// Lifecycle (RESEARCH §1c/§1d/§1e/§1f):
///   * **keepAlive** — owns the [RealtimeChannel] for the inbox's lifetime; torn
///     down deterministically in [Ref.onDispose] with `removeChannel` (also fires
///     on every `invalidateSelf` rebuild).
///   * **Auth-gated subscribe (§1d)** — mounts the channel only AFTER an
///     authenticated session exists; a channel that joins as `anon` silently
///     delivers 0 rows. Signed out → an empty inbox, no socket.
///   * **C14 auth-state teardown/re-mount** — `ref.listen`s [authStateProvider]
///     and `invalidateSelf`s on SIGN-OUT (uid→null) or a LAB/USER swap (uid→uid'),
///     so the socket never lingers under a revoked/rotated JWT. A token refresh
///     keeps the SAME uid → NOT re-subscribed (the SDK re-attaches the token to
///     the socket automatically; §1d).
///   * **Reconcile, don't trust removal (§1b)** — a row claimed by ANOTHER lab
///     leaves that lab's RLS view with NO event, so cross-lab removal is
///     reconciled by refetch-on-(re)subscribe + the idempotent losing claim, NOT
///     by realtime.
///   * **D5-30 hybrid arrival** — idle-at-top inserts reconcile live; while
///     scrolled they buffer behind the "N new orders" pill (never jump the list).
///   * **Socket-drop fallback (D5-02)** — a `channelError`/`timedOut` shows the
///     quiet "Reconnecting…" affordance + starts short-interval polling.
///
/// **Accept is NOT a method here** — the inline claim routes through
/// [labInboxRepositoryProvider] directly (T-05-13); this notifier only reconciles.

abstract class _$LabInboxNotifier extends $AsyncNotifier<LabInbox> {
  FutureOr<LabInbox> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<LabInbox>, LabInbox>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<LabInbox>, LabInbox>,
              AsyncValue<LabInbox>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
