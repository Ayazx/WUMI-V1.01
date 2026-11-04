// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'router_notifier.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(RouterNotifier)
final routerProvider = RouterNotifierProvider._();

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
final class RouterNotifierProvider
    extends $NotifierProvider<RouterNotifier, void> {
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
  RouterNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'routerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$routerNotifierHash();

  @$internal
  @override
  RouterNotifier create() => RouterNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$routerNotifierHash() => r'58ca4f1dfd0776ab74f4d6fa7d7a2888bc01b318';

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

abstract class _$RouterNotifier extends $Notifier<void> {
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
