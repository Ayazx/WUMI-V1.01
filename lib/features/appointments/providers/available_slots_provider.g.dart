// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'available_slots_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).

@ProviderFor(providerSearch)
final providerSearchProvider = ProviderSearchFamily._();

/// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).

final class ProviderSearchProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ProviderSearchResult>>,
          List<ProviderSearchResult>,
          FutureOr<List<ProviderSearchResult>>
        >
    with
        $FutureModifier<List<ProviderSearchResult>>,
        $FutureProvider<List<ProviderSearchResult>> {
  /// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).
  ProviderSearchProvider._({
    required ProviderSearchFamily super.from,
    required ProviderSearchQuery super.argument,
  }) : super(
         retry: null,
         name: r'providerSearchProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$providerSearchHash();

  @override
  String toString() {
    return r'providerSearchProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<ProviderSearchResult>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<ProviderSearchResult>> create(Ref ref) {
    final argument = this.argument as ProviderSearchQuery;
    return providerSearch(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ProviderSearchProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$providerSearchHash() => r'75b5fa2e2b22ede15da4d306f368242c9e2a3124';

/// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).

final class ProviderSearchFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<ProviderSearchResult>>,
          ProviderSearchQuery
        > {
  ProviderSearchFamily._()
    : super(
        retry: null,
        name: r'providerSearchProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).

  ProviderSearchProvider call(ProviderSearchQuery query) =>
      ProviderSearchProvider._(argument: query, from: this);

  @override
  String toString() => r'providerSearchProvider';
}

/// The whole 14-day free-times horizon for one provider at one facility.
///
/// ONE provider for the strip AND the day's list, deliberately: they are two
/// views of the same read, and splitting them would let the strip claim a day has
/// times while the list below it shows none.

@ProviderFor(slotHorizon)
final slotHorizonProvider = SlotHorizonFamily._();

/// The whole 14-day free-times horizon for one provider at one facility.
///
/// ONE provider for the strip AND the day's list, deliberately: they are two
/// views of the same read, and splitting them would let the strip claim a day has
/// times while the list below it shows none.

final class SlotHorizonProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<DaySlots>>,
          List<DaySlots>,
          FutureOr<List<DaySlots>>
        >
    with $FutureModifier<List<DaySlots>>, $FutureProvider<List<DaySlots>> {
  /// The whole 14-day free-times horizon for one provider at one facility.
  ///
  /// ONE provider for the strip AND the day's list, deliberately: they are two
  /// views of the same read, and splitting them would let the strip claim a day has
  /// times while the list below it shows none.
  SlotHorizonProvider._({
    required SlotHorizonFamily super.from,
    required SlotHorizonQuery super.argument,
  }) : super(
         retry: null,
         name: r'slotHorizonProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$slotHorizonHash();

  @override
  String toString() {
    return r'slotHorizonProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<DaySlots>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<DaySlots>> create(Ref ref) {
    final argument = this.argument as SlotHorizonQuery;
    return slotHorizon(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is SlotHorizonProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$slotHorizonHash() => r'6d632d03364b8c2c74ea1469f42fd72a0915f02d';

/// The whole 14-day free-times horizon for one provider at one facility.
///
/// ONE provider for the strip AND the day's list, deliberately: they are two
/// views of the same read, and splitting them would let the strip claim a day has
/// times while the list below it shows none.

final class SlotHorizonFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<DaySlots>>, SlotHorizonQuery> {
  SlotHorizonFamily._()
    : super(
        retry: null,
        name: r'slotHorizonProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The whole 14-day free-times horizon for one provider at one facility.
  ///
  /// ONE provider for the strip AND the day's list, deliberately: they are two
  /// views of the same read, and splitting them would let the strip claim a day has
  /// times while the list below it shows none.

  SlotHorizonProvider call(SlotHorizonQuery query) =>
      SlotHorizonProvider._(argument: query, from: this);

  @override
  String toString() => r'slotHorizonProvider';
}

/// The "Booking for…" options (D7-08).
///
/// autoDispose: the dependent list is PHI-adjacent (it names a real person), so
/// it must not outlive the flow that needed it and leak across a sign-out.

@ProviderFor(bookingSubjects)
final bookingSubjectsProvider = BookingSubjectsProvider._();

/// The "Booking for…" options (D7-08).
///
/// autoDispose: the dependent list is PHI-adjacent (it names a real person), so
/// it must not outlive the flow that needed it and leak across a sign-out.

final class BookingSubjectsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<BookingSubject>>,
          List<BookingSubject>,
          FutureOr<List<BookingSubject>>
        >
    with
        $FutureModifier<List<BookingSubject>>,
        $FutureProvider<List<BookingSubject>> {
  /// The "Booking for…" options (D7-08).
  ///
  /// autoDispose: the dependent list is PHI-adjacent (it names a real person), so
  /// it must not outlive the flow that needed it and leak across a sign-out.
  BookingSubjectsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bookingSubjectsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bookingSubjectsHash();

  @$internal
  @override
  $FutureProviderElement<List<BookingSubject>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<BookingSubject>> create(Ref ref) {
    return bookingSubjects(ref);
  }
}

String _$bookingSubjectsHash() => r'd990e3e4b17dcdecca1b668a6972f776ca23c434';
