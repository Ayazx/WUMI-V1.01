// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lab_result_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [LabResultRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface every row/sheet write (upsert · amend · attach · soft-remove ·
/// publish) routes through** (never an autoDispose notifier method invoked from a
/// transient sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-05-33). Mirrors
/// [labOrderRepositoryProvider] / `orderRepositoryProvider`.

@ProviderFor(labResultRepository)
final labResultRepositoryProvider = LabResultRepositoryProvider._();

/// The injectable [LabResultRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface every row/sheet write (upsert · amend · attach · soft-remove ·
/// publish) routes through** (never an autoDispose notifier method invoked from a
/// transient sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-05-33). Mirrors
/// [labOrderRepositoryProvider] / `orderRepositoryProvider`.

final class LabResultRepositoryProvider
    extends
        $FunctionalProvider<
          LabResultRepository,
          LabResultRepository,
          LabResultRepository
        >
    with $Provider<LabResultRepository> {
  /// The injectable [LabResultRepository]. keepAlive — the shared convention, and the
  /// **keepAlive surface every row/sheet write (upsert · amend · attach · soft-remove ·
  /// publish) routes through** (never an autoDispose notifier method invoked from a
  /// transient sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-05-33). Mirrors
  /// [labOrderRepositoryProvider] / `orderRepositoryProvider`.
  LabResultRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labResultRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labResultRepositoryHash();

  @$internal
  @override
  $ProviderElement<LabResultRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LabResultRepository create(Ref ref) {
    return labResultRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LabResultRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LabResultRepository>(value),
    );
  }
}

String _$labResultRepositoryHash() =>
    r'647d619ef2d9b1beaaf8df9a352f9f4c9a11a1b2';

/// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
/// `order_provider` draftable shape, family-keyed by the order id, over an async
/// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
/// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
/// state holds the values while the app is alive; each committed change ALSO
/// write-throughs to the server (the durable store the publish gate reads).
///
/// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
/// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
/// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
/// notifier only reconciles their state ([addAttachment] / [removeAttachment]).

@ProviderFor(LabResultNotifier)
final labResultProvider = LabResultNotifierFamily._();

/// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
/// `order_provider` draftable shape, family-keyed by the order id, over an async
/// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
/// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
/// state holds the values while the app is alive; each committed change ALSO
/// write-throughs to the server (the durable store the publish gate reads).
///
/// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
/// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
/// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
/// notifier only reconciles their state ([addAttachment] / [removeAttachment]).
final class LabResultNotifierProvider
    extends $AsyncNotifierProvider<LabResultNotifier, LabResultDraft> {
  /// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
  /// `order_provider` draftable shape, family-keyed by the order id, over an async
  /// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
  /// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
  /// state holds the values while the app is alive; each committed change ALSO
  /// write-throughs to the server (the durable store the publish gate reads).
  ///
  /// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
  /// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
  /// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
  /// notifier only reconciles their state ([addAttachment] / [removeAttachment]).
  LabResultNotifierProvider._({
    required LabResultNotifierFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'labResultProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$labResultNotifierHash();

  @override
  String toString() {
    return r'labResultProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  LabResultNotifier create() => LabResultNotifier();

  @override
  bool operator ==(Object other) {
    return other is LabResultNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$labResultNotifierHash() => r'4fb45b74b3ec4ca0bb5d48014856beec77cf859c';

/// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
/// `order_provider` draftable shape, family-keyed by the order id, over an async
/// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
/// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
/// state holds the values while the app is alive; each committed change ALSO
/// write-throughs to the server (the durable store the publish gate reads).
///
/// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
/// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
/// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
/// notifier only reconciles their state ([addAttachment] / [removeAttachment]).

final class LabResultNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          LabResultNotifier,
          AsyncValue<LabResultDraft>,
          LabResultDraft,
          FutureOr<LabResultDraft>,
          String
        > {
  LabResultNotifierFamily._()
    : super(
        retry: null,
        name: r'labResultProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
  /// `order_provider` draftable shape, family-keyed by the order id, over an async
  /// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
  /// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
  /// state holds the values while the app is alive; each committed change ALSO
  /// write-throughs to the server (the durable store the publish gate reads).
  ///
  /// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
  /// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
  /// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
  /// notifier only reconciles their state ([addAttachment] / [removeAttachment]).

  LabResultNotifierProvider call(String orderId) =>
      LabResultNotifierProvider._(argument: orderId, from: this);

  @override
  String toString() => r'labResultProvider';
}

/// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
/// `order_provider` draftable shape, family-keyed by the order id, over an async
/// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
/// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
/// state holds the values while the app is alive; each committed change ALSO
/// write-throughs to the server (the durable store the publish gate reads).
///
/// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
/// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
/// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
/// notifier only reconciles their state ([addAttachment] / [removeAttachment]).

abstract class _$LabResultNotifier extends $AsyncNotifier<LabResultDraft> {
  late final _$args = ref.$arg as String;
  String get orderId => _$args;

  FutureOr<LabResultDraft> build(String orderId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<LabResultDraft>, LabResultDraft>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<LabResultDraft>, LabResultDraft>,
              AsyncValue<LabResultDraft>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
