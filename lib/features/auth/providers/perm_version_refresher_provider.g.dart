// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'perm_version_refresher_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// DC-2 (2026-06-25): wiring for the AUTHZ-07 checker (it had no prod call site).
///
/// A `keepAlive` Notifier whose only job is to expose [run] so that
/// `WidgetRef`-only surfaces (the awaiting-approval screen) and the app
/// lifecycle hook (app.dart's `resumed` case) can fire
/// [checkAndRefreshPermVersion]. The checker takes a [Ref] (NOT a `WidgetRef`),
/// so the Notifier's OWN `ref` is the seam that lets a screen trigger it.
///
/// `keepAlive: true` — the refresher is stateless and may be fired repeatedly
/// (every foreground + a 15 s poll while awaiting approval), so it must not be
/// disposed/recreated between calls. The checker's circuit-breaker
/// (`permVersionCheckStateProvider`) already coalesces concurrent fires.
///
/// Generated provider name: `permVersionRefresherProvider` (Riverpod v3 codegen
/// strips the Notifier suffix — same convention as `permVersionCheckStateProvider`).

@ProviderFor(PermVersionRefresher)
final permVersionRefresherProvider = PermVersionRefresherProvider._();

/// DC-2 (2026-06-25): wiring for the AUTHZ-07 checker (it had no prod call site).
///
/// A `keepAlive` Notifier whose only job is to expose [run] so that
/// `WidgetRef`-only surfaces (the awaiting-approval screen) and the app
/// lifecycle hook (app.dart's `resumed` case) can fire
/// [checkAndRefreshPermVersion]. The checker takes a [Ref] (NOT a `WidgetRef`),
/// so the Notifier's OWN `ref` is the seam that lets a screen trigger it.
///
/// `keepAlive: true` — the refresher is stateless and may be fired repeatedly
/// (every foreground + a 15 s poll while awaiting approval), so it must not be
/// disposed/recreated between calls. The checker's circuit-breaker
/// (`permVersionCheckStateProvider`) already coalesces concurrent fires.
///
/// Generated provider name: `permVersionRefresherProvider` (Riverpod v3 codegen
/// strips the Notifier suffix — same convention as `permVersionCheckStateProvider`).
final class PermVersionRefresherProvider
    extends $NotifierProvider<PermVersionRefresher, void> {
  /// DC-2 (2026-06-25): wiring for the AUTHZ-07 checker (it had no prod call site).
  ///
  /// A `keepAlive` Notifier whose only job is to expose [run] so that
  /// `WidgetRef`-only surfaces (the awaiting-approval screen) and the app
  /// lifecycle hook (app.dart's `resumed` case) can fire
  /// [checkAndRefreshPermVersion]. The checker takes a [Ref] (NOT a `WidgetRef`),
  /// so the Notifier's OWN `ref` is the seam that lets a screen trigger it.
  ///
  /// `keepAlive: true` — the refresher is stateless and may be fired repeatedly
  /// (every foreground + a 15 s poll while awaiting approval), so it must not be
  /// disposed/recreated between calls. The checker's circuit-breaker
  /// (`permVersionCheckStateProvider`) already coalesces concurrent fires.
  ///
  /// Generated provider name: `permVersionRefresherProvider` (Riverpod v3 codegen
  /// strips the Notifier suffix — same convention as `permVersionCheckStateProvider`).
  PermVersionRefresherProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'permVersionRefresherProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$permVersionRefresherHash();

  @$internal
  @override
  PermVersionRefresher create() => PermVersionRefresher();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$permVersionRefresherHash() =>
    r'16fd63a34f326f76e9ad4a6d9a5b1e4675de3b9b';

/// DC-2 (2026-06-25): wiring for the AUTHZ-07 checker (it had no prod call site).
///
/// A `keepAlive` Notifier whose only job is to expose [run] so that
/// `WidgetRef`-only surfaces (the awaiting-approval screen) and the app
/// lifecycle hook (app.dart's `resumed` case) can fire
/// [checkAndRefreshPermVersion]. The checker takes a [Ref] (NOT a `WidgetRef`),
/// so the Notifier's OWN `ref` is the seam that lets a screen trigger it.
///
/// `keepAlive: true` — the refresher is stateless and may be fired repeatedly
/// (every foreground + a 15 s poll while awaiting approval), so it must not be
/// disposed/recreated between calls. The checker's circuit-breaker
/// (`permVersionCheckStateProvider`) already coalesces concurrent fires.
///
/// Generated provider name: `permVersionRefresherProvider` (Riverpod v3 codegen
/// strips the Notifier suffix — same convention as `permVersionCheckStateProvider`).

abstract class _$PermVersionRefresher extends $Notifier<void> {
  void build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<void, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<void, void>,
              void,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
