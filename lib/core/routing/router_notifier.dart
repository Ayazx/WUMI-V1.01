import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'router_notifier.g.dart';

/// Plan-05 GoRouter build seam, kept as a keepAlive Riverpod Notifier.
///
/// HISTORY: Plan 05 introduced `RouterNotifier` intending it to expose the
/// GoRouter `redirect` and act as `refreshListenable`. Two later corrections
/// landed:
///   * The auth→router REFRESH is driven by a `ValueNotifier` in the `appRouter`
///     provider body that listens to `authStateProvider` (the 01-06 fix — a
///     Notifier's `build()` never runs when only its `.notifier` is watched, so a
///     listener placed there would never fire and the post-sign-in redirect would
///     never re-evaluate).
///   * The authoritative `redirect` (auth → pending → MFA → role shell, plus
///     cross-role blocking) now lives as a top-level function in `app_router.dart`
///     (Plan 01-07), where it can express the full 6-case logic against the live
///     `authStateProvider`.
///
/// This Notifier therefore holds no logic today; `appRouter` keeps it alive
/// (`ref.watch(routerProvider.notifier)`) so the Plan-05 seam and its generated
/// provider remain available for any future router-scoped state without churning
/// the public surface. It is intentionally NOT a [Listenable].
@Riverpod(keepAlive: true)
class RouterNotifier extends _$RouterNotifier {
  @override
  void build() {
    // No state to initialize. The auth→router refresh is driven by the
    // appRouter provider's ValueNotifier (app_router.dart); the redirect logic
    // lives in app_router.dart's `_redirect`.
  }
}
