import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'perm_version_check_state_provider.g.dart';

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
@riverpod
class PermVersionCheckState extends _$PermVersionCheckState {
  @override
  bool build() => false; // false = no refresh in flight

  /// Sets whether a perm_version refresh is currently in flight.
  void setChecking(bool value) => state = value;
}
