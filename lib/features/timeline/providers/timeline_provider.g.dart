// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timeline_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [TimelineRepository] (PAT-01). keepAlive — mirrors
/// [consentRepositoryProvider]'s convention.

@ProviderFor(timelineRepository)
final timelineRepositoryProvider = TimelineRepositoryProvider._();

/// The injectable [TimelineRepository] (PAT-01). keepAlive — mirrors
/// [consentRepositoryProvider]'s convention.

final class TimelineRepositoryProvider
    extends
        $FunctionalProvider<
          TimelineRepository,
          TimelineRepository,
          TimelineRepository
        >
    with $Provider<TimelineRepository> {
  /// The injectable [TimelineRepository] (PAT-01). keepAlive — mirrors
  /// [consentRepositoryProvider]'s convention.
  TimelineRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'timelineRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$timelineRepositoryHash();

  @$internal
  @override
  $ProviderElement<TimelineRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  TimelineRepository create(Ref ref) {
    return timelineRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TimelineRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TimelineRepository>(value),
    );
  }
}

String _$timelineRepositoryHash() =>
    r'45106bb2f393ce10191e8d76c865c4114df61fbc';

/// Drives the medical-timeline surface (UI-SPEC §2, PAT-01): loads the caller's
/// consent-scoped timeline via [TimelineRepository], exposes the persisted
/// [setLayout] and the filter operations ([toggleTypeFilter]/[setDateRange]/
/// [setFacilityFilter]/[clearFilters], each of which re-queries the RPC). The
/// timeline is a READ-ONLY projection — there is no write path here (patient
/// self-report authoring on the four clinician-authored source tables is the
/// Phase-4 seam; the add-record sheet surfaces that honestly).

@ProviderFor(TimelineNotifier)
final timelineProvider = TimelineNotifierProvider._();

/// Drives the medical-timeline surface (UI-SPEC §2, PAT-01): loads the caller's
/// consent-scoped timeline via [TimelineRepository], exposes the persisted
/// [setLayout] and the filter operations ([toggleTypeFilter]/[setDateRange]/
/// [setFacilityFilter]/[clearFilters], each of which re-queries the RPC). The
/// timeline is a READ-ONLY projection — there is no write path here (patient
/// self-report authoring on the four clinician-authored source tables is the
/// Phase-4 seam; the add-record sheet surfaces that honestly).
final class TimelineNotifierProvider
    extends $AsyncNotifierProvider<TimelineNotifier, TimelineState> {
  /// Drives the medical-timeline surface (UI-SPEC §2, PAT-01): loads the caller's
  /// consent-scoped timeline via [TimelineRepository], exposes the persisted
  /// [setLayout] and the filter operations ([toggleTypeFilter]/[setDateRange]/
  /// [setFacilityFilter]/[clearFilters], each of which re-queries the RPC). The
  /// timeline is a READ-ONLY projection — there is no write path here (patient
  /// self-report authoring on the four clinician-authored source tables is the
  /// Phase-4 seam; the add-record sheet surfaces that honestly).
  TimelineNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'timelineProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$timelineNotifierHash();

  @$internal
  @override
  TimelineNotifier create() => TimelineNotifier();
}

String _$timelineNotifierHash() => r'11a9ed8634666641615fe13a72077f5d1c09cb97';

/// Drives the medical-timeline surface (UI-SPEC §2, PAT-01): loads the caller's
/// consent-scoped timeline via [TimelineRepository], exposes the persisted
/// [setLayout] and the filter operations ([toggleTypeFilter]/[setDateRange]/
/// [setFacilityFilter]/[clearFilters], each of which re-queries the RPC). The
/// timeline is a READ-ONLY projection — there is no write path here (patient
/// self-report authoring on the four clinician-authored source tables is the
/// Phase-4 seam; the add-record sheet surfaces that honestly).

abstract class _$TimelineNotifier extends $AsyncNotifier<TimelineState> {
  FutureOr<TimelineState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<TimelineState>, TimelineState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<TimelineState>, TimelineState>,
              AsyncValue<TimelineState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
