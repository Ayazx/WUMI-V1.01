// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'access_history_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [AccessHistoryRepository] (CONSENT-04). keepAlive — mirrors
/// [reportsRepositoryProvider]'s convention.

@ProviderFor(accessHistoryRepository)
final accessHistoryRepositoryProvider = AccessHistoryRepositoryProvider._();

/// The injectable [AccessHistoryRepository] (CONSENT-04). keepAlive — mirrors
/// [reportsRepositoryProvider]'s convention.

final class AccessHistoryRepositoryProvider
    extends
        $FunctionalProvider<
          AccessHistoryRepository,
          AccessHistoryRepository,
          AccessHistoryRepository
        >
    with $Provider<AccessHistoryRepository> {
  /// The injectable [AccessHistoryRepository] (CONSENT-04). keepAlive — mirrors
  /// [reportsRepositoryProvider]'s convention.
  AccessHistoryRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'accessHistoryRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$accessHistoryRepositoryHash();

  @$internal
  @override
  $ProviderElement<AccessHistoryRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AccessHistoryRepository create(Ref ref) {
    return accessHistoryRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AccessHistoryRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AccessHistoryRepository>(value),
    );
  }
}

String _$accessHistoryRepositoryHash() =>
    r'c9e0adf79d597f791154f4b11abb217cc1b84174';

/// Drives the access-history surface (UI-SPEC §8, CONSENT-04): loads the first
/// page of the caller's receipts via [AccessHistoryRepository], and exposes
/// [setFilter] (re-query from offset 0 for the new category) and [loadMore]
/// (append the next page). A READ-ONLY projection — there is no write path here.

@ProviderFor(AccessHistoryNotifier)
final accessHistoryProvider = AccessHistoryNotifierProvider._();

/// Drives the access-history surface (UI-SPEC §8, CONSENT-04): loads the first
/// page of the caller's receipts via [AccessHistoryRepository], and exposes
/// [setFilter] (re-query from offset 0 for the new category) and [loadMore]
/// (append the next page). A READ-ONLY projection — there is no write path here.
final class AccessHistoryNotifierProvider
    extends $AsyncNotifierProvider<AccessHistoryNotifier, AccessHistoryState> {
  /// Drives the access-history surface (UI-SPEC §8, CONSENT-04): loads the first
  /// page of the caller's receipts via [AccessHistoryRepository], and exposes
  /// [setFilter] (re-query from offset 0 for the new category) and [loadMore]
  /// (append the next page). A READ-ONLY projection — there is no write path here.
  AccessHistoryNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'accessHistoryProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$accessHistoryNotifierHash();

  @$internal
  @override
  AccessHistoryNotifier create() => AccessHistoryNotifier();
}

String _$accessHistoryNotifierHash() =>
    r'8893df4766c0900140ed44c666d5c907ffb8064a';

/// Drives the access-history surface (UI-SPEC §8, CONSENT-04): loads the first
/// page of the caller's receipts via [AccessHistoryRepository], and exposes
/// [setFilter] (re-query from offset 0 for the new category) and [loadMore]
/// (append the next page). A READ-ONLY projection — there is no write path here.

abstract class _$AccessHistoryNotifier
    extends $AsyncNotifier<AccessHistoryState> {
  FutureOr<AccessHistoryState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<AccessHistoryState>, AccessHistoryState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<AccessHistoryState>, AccessHistoryState>,
              AsyncValue<AccessHistoryState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
