// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'provider_badge_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ProviderBadgeRepository] (DF-45). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.

@ProviderFor(providerBadgeRepository)
final providerBadgeRepositoryProvider = ProviderBadgeRepositoryProvider._();

/// The injectable [ProviderBadgeRepository] (DF-45). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.

final class ProviderBadgeRepositoryProvider
    extends
        $FunctionalProvider<
          ProviderBadgeRepository,
          ProviderBadgeRepository,
          ProviderBadgeRepository
        >
    with $Provider<ProviderBadgeRepository> {
  /// The injectable [ProviderBadgeRepository] (DF-45). keepAlive — mirrors
  /// [clinicianLookupRepositoryProvider]'s convention.
  ProviderBadgeRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'providerBadgeRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$providerBadgeRepositoryHash();

  @$internal
  @override
  $ProviderElement<ProviderBadgeRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ProviderBadgeRepository create(Ref ref) {
    return providerBadgeRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProviderBadgeRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProviderBadgeRepository>(value),
    );
  }
}

String _$providerBadgeRepositoryHash() =>
    r'0704095e23760a2e5dcff29081f67a1c1223f675';

/// Drives the provider's own badge (UI-SPEC §4, DF-45): `build()` issues/loads
/// the badge via `api_get_my_provider_badge`; [regenerate] rotates the token via
/// `api_regenerate_provider_badge_token` (the OLD token stops resolving) and
/// swaps the new one in. A rate-limited rotation surfaces the distinct cooldown
/// message without touching the current token.

@ProviderFor(ProviderBadgeNotifier)
final providerBadgeProvider = ProviderBadgeNotifierProvider._();

/// Drives the provider's own badge (UI-SPEC §4, DF-45): `build()` issues/loads
/// the badge via `api_get_my_provider_badge`; [regenerate] rotates the token via
/// `api_regenerate_provider_badge_token` (the OLD token stops resolving) and
/// swaps the new one in. A rate-limited rotation surfaces the distinct cooldown
/// message without touching the current token.
final class ProviderBadgeNotifierProvider
    extends $AsyncNotifierProvider<ProviderBadgeNotifier, ProviderBadgeState> {
  /// Drives the provider's own badge (UI-SPEC §4, DF-45): `build()` issues/loads
  /// the badge via `api_get_my_provider_badge`; [regenerate] rotates the token via
  /// `api_regenerate_provider_badge_token` (the OLD token stops resolving) and
  /// swaps the new one in. A rate-limited rotation surfaces the distinct cooldown
  /// message without touching the current token.
  ProviderBadgeNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'providerBadgeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$providerBadgeNotifierHash();

  @$internal
  @override
  ProviderBadgeNotifier create() => ProviderBadgeNotifier();
}

String _$providerBadgeNotifierHash() =>
    r'afaf4fbc8cb649cc13dd1885fed661edcdbd3a49';

/// Drives the provider's own badge (UI-SPEC §4, DF-45): `build()` issues/loads
/// the badge via `api_get_my_provider_badge`; [regenerate] rotates the token via
/// `api_regenerate_provider_badge_token` (the OLD token stops resolving) and
/// swaps the new one in. A rate-limited rotation surfaces the distinct cooldown
/// message without touching the current token.

abstract class _$ProviderBadgeNotifier
    extends $AsyncNotifier<ProviderBadgeState> {
  FutureOr<ProviderBadgeState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<ProviderBadgeState>, ProviderBadgeState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ProviderBadgeState>, ProviderBadgeState>,
              AsyncValue<ProviderBadgeState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// Drives the patient-side scan-provider-badge surface (UI-SPEC §4, DF-45):
/// [resolve] resolves a scanned badge token via `api_resolve_provider_badge` and
/// routes found → `found` (holding the grantee the grant confirm consumes), a
/// miss → `notFound`, a failure → `error`. Online-only (the DB is the boundary).

@ProviderFor(ProviderBadgeScanNotifier)
final providerBadgeScanProvider = ProviderBadgeScanNotifierProvider._();

/// Drives the patient-side scan-provider-badge surface (UI-SPEC §4, DF-45):
/// [resolve] resolves a scanned badge token via `api_resolve_provider_badge` and
/// routes found → `found` (holding the grantee the grant confirm consumes), a
/// miss → `notFound`, a failure → `error`. Online-only (the DB is the boundary).
final class ProviderBadgeScanNotifierProvider
    extends $NotifierProvider<ProviderBadgeScanNotifier, ScanBadgeState> {
  /// Drives the patient-side scan-provider-badge surface (UI-SPEC §4, DF-45):
  /// [resolve] resolves a scanned badge token via `api_resolve_provider_badge` and
  /// routes found → `found` (holding the grantee the grant confirm consumes), a
  /// miss → `notFound`, a failure → `error`. Online-only (the DB is the boundary).
  ProviderBadgeScanNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'providerBadgeScanProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$providerBadgeScanNotifierHash();

  @$internal
  @override
  ProviderBadgeScanNotifier create() => ProviderBadgeScanNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ScanBadgeState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ScanBadgeState>(value),
    );
  }
}

String _$providerBadgeScanNotifierHash() =>
    r'494ccd006c8a418a4d8a7fef3c07307191b41f24';

/// Drives the patient-side scan-provider-badge surface (UI-SPEC §4, DF-45):
/// [resolve] resolves a scanned badge token via `api_resolve_provider_badge` and
/// routes found → `found` (holding the grantee the grant confirm consumes), a
/// miss → `notFound`, a failure → `error`. Online-only (the DB is the boundary).

abstract class _$ProviderBadgeScanNotifier extends $Notifier<ScanBadgeState> {
  ScanBadgeState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<ScanBadgeState, ScanBadgeState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ScanBadgeState, ScanBadgeState>,
              ScanBadgeState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
