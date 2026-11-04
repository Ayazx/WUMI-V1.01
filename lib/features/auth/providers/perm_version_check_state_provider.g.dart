// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'perm_version_check_state_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Circuit-breaker state for the `perm_version` staleness check (AUTHZ-07,
/// D-37/D-38, M-5 fix).
///
/// Holds a single boolean: `true` while a `refreshSession()` triggered by a
/// stale `perm_version` is IN FLIGHT, `false` otherwise. `checkAndRefreshPermVersion`
/// reads this before acting — if a refresh is already running it returns
/// immediately, so concurrent callers (the GoRouter redirect + a protected
/// mutation firing at the same time) can never stack multiple refresh calls.
///
/// WHY A RIVERPOD PROVIDER, NOT A MODULE-LEVEL `bool` (M-5): a module-level
/// mutable survives Provider/ProviderScope disposal, so a stuck `true` would
/// permanently wedge the checker (e.g. across a hot-restart or a test that
/// disposes the container). Storing it in a Notifier ties the flag's lifetime
/// to the scope — a fresh scope starts cleanly at `false`.
///
/// Generated provider name: `permVersionCheckStateProvider` (Riverpod v3 codegen
/// strips the `...State`/Notifier suffix conventions; verified name below).

@ProviderFor(PermVersionCheckState)
final permVersionCheckStateProvider = PermVersionCheckStateProvider._();

/// Circuit-breaker state for the `perm_version` staleness check (AUTHZ-07,
/// D-37/D-38, M-5 fix).
///
/// Holds a single boolean: `true` while a `refreshSession()` triggered by a
/// stale `perm_version` is IN FLIGHT, `false` otherwise. `checkAndRefreshPermVersion`
/// reads this before acting — if a refresh is already running it returns
/// immediately, so concurrent callers (the GoRouter redirect + a protected
/// mutation firing at the same time) can never stack multiple refresh calls.
///
/// WHY A RIVERPOD PROVIDER, NOT A MODULE-LEVEL `bool` (M-5): a module-level
/// mutable survives Provider/ProviderScope disposal, so a stuck `true` would
/// permanently wedge the checker (e.g. across a hot-restart or a test that
/// disposes the container). Storing it in a Notifier ties the flag's lifetime
/// to the scope — a fresh scope starts cleanly at `false`.
///
/// Generated provider name: `permVersionCheckStateProvider` (Riverpod v3 codegen
/// strips the `...State`/Notifier suffix conventions; verified name below).
final class PermVersionCheckStateProvider
    extends $NotifierProvider<PermVersionCheckState, bool> {
  /// Circuit-breaker state for the `perm_version` staleness check (AUTHZ-07,
  /// D-37/D-38, M-5 fix).
  ///
  /// Holds a single boolean: `true` while a `refreshSession()` triggered by a
  /// stale `perm_version` is IN FLIGHT, `false` otherwise. `checkAndRefreshPermVersion`
  /// reads this before acting — if a refresh is already running it returns
  /// immediately, so concurrent callers (the GoRouter redirect + a protected
  /// mutation firing at the same time) can never stack multiple refresh calls.
  ///
  /// WHY A RIVERPOD PROVIDER, NOT A MODULE-LEVEL `bool` (M-5): a module-level
  /// mutable survives Provider/ProviderScope disposal, so a stuck `true` would
  /// permanently wedge the checker (e.g. across a hot-restart or a test that
  /// disposes the container). Storing it in a Notifier ties the flag's lifetime
  /// to the scope — a fresh scope starts cleanly at `false`.
  ///
  /// Generated provider name: `permVersionCheckStateProvider` (Riverpod v3 codegen
  /// strips the `...State`/Notifier suffix conventions; verified name below).
  PermVersionCheckStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'permVersionCheckStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$permVersionCheckStateHash();

  @$internal
  @override
  PermVersionCheckState create() => PermVersionCheckState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$permVersionCheckStateHash() =>
    r'56d254f12924cb8b57e23a0e205f849a910a2223';

/// Circuit-breaker state for the `perm_version` staleness check (AUTHZ-07,
/// D-37/D-38, M-5 fix).
///
/// Holds a single boolean: `true` while a `refreshSession()` triggered by a
/// stale `perm_version` is IN FLIGHT, `false` otherwise. `checkAndRefreshPermVersion`
/// reads this before acting — if a refresh is already running it returns
/// immediately, so concurrent callers (the GoRouter redirect + a protected
/// mutation firing at the same time) can never stack multiple refresh calls.
///
/// WHY A RIVERPOD PROVIDER, NOT A MODULE-LEVEL `bool` (M-5): a module-level
/// mutable survives Provider/ProviderScope disposal, so a stuck `true` would
/// permanently wedge the checker (e.g. across a hot-restart or a test that
/// disposes the container). Storing it in a Notifier ties the flag's lifetime
/// to the scope — a fresh scope starts cleanly at `false`.
///
/// Generated provider name: `permVersionCheckStateProvider` (Riverpod v3 codegen
/// strips the `...State`/Notifier suffix conventions; verified name below).

abstract class _$PermVersionCheckState extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
