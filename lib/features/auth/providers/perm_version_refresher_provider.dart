import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/perm_version_checker.dart';

part 'perm_version_refresher_provider.g.dart';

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
@Riverpod(keepAlive: true)
class PermVersionRefresher extends _$PermVersionRefresher {
  @override
  void build() {}

  /// Reconcile a stale `perm_version` JWT claim against the server (AUTHZ-07).
  /// Delegates to the never-throwing, circuit-breaker-guarded checker using this
  /// Notifier's [ref] (a [Ref], which the checker requires).
  Future<void> run() => checkAndRefreshPermVersion(ref);
}
