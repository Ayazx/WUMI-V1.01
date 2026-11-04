// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'outbox_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the [OutboxDatabase] drift singleton.
///
/// keepAlive: true — the database must live for the entire app lifecycle.
/// ref.onDispose closes the db connection on hot-restart or test teardown.

@ProviderFor(outboxDatabase)
final outboxDatabaseProvider = OutboxDatabaseProvider._();

/// Provides the [OutboxDatabase] drift singleton.
///
/// keepAlive: true — the database must live for the entire app lifecycle.
/// ref.onDispose closes the db connection on hot-restart or test teardown.

final class OutboxDatabaseProvider
    extends $FunctionalProvider<OutboxDatabase, OutboxDatabase, OutboxDatabase>
    with $Provider<OutboxDatabase> {
  /// Provides the [OutboxDatabase] drift singleton.
  ///
  /// keepAlive: true — the database must live for the entire app lifecycle.
  /// ref.onDispose closes the db connection on hot-restart or test teardown.
  OutboxDatabaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboxDatabaseProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboxDatabaseHash();

  @$internal
  @override
  $ProviderElement<OutboxDatabase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OutboxDatabase create(Ref ref) {
    return outboxDatabase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OutboxDatabase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OutboxDatabase>(value),
    );
  }
}

String _$outboxDatabaseHash() => r'fdd3fe32af66059e0811f92e6d3c466e41fe2325';

/// Manages the [OutboxReplayService] lifecycle as a class-based Riverpod
/// Notifier (D-16 / SC#5).
///
/// CRITICAL DESIGN NOTE:
/// This MUST be a class-based `Notifier`, NOT a void functional provider.
/// The void functional form has no `.notifier` accessor, so
/// `ref.read(outboxReplayServiceNotifierProvider.notifier).simulateOffline(val)`
/// in [HomeSkeletonScreen] would fail to compile.
///
/// The class-based form generates `outboxReplayServiceNotifierProvider` with
/// a `.notifier` accessor that returns the [OutboxReplayServiceNotifier]
/// instance, exposing [simulateOffline].
///
/// keepAlive: true — the service must live for the entire app lifecycle.

@ProviderFor(OutboxReplayServiceNotifier)
final outboxReplayServiceProvider = OutboxReplayServiceNotifierProvider._();

/// Manages the [OutboxReplayService] lifecycle as a class-based Riverpod
/// Notifier (D-16 / SC#5).
///
/// CRITICAL DESIGN NOTE:
/// This MUST be a class-based `Notifier`, NOT a void functional provider.
/// The void functional form has no `.notifier` accessor, so
/// `ref.read(outboxReplayServiceNotifierProvider.notifier).simulateOffline(val)`
/// in [HomeSkeletonScreen] would fail to compile.
///
/// The class-based form generates `outboxReplayServiceNotifierProvider` with
/// a `.notifier` accessor that returns the [OutboxReplayServiceNotifier]
/// instance, exposing [simulateOffline].
///
/// keepAlive: true — the service must live for the entire app lifecycle.
final class OutboxReplayServiceNotifierProvider
    extends $NotifierProvider<OutboxReplayServiceNotifier, void> {
  /// Manages the [OutboxReplayService] lifecycle as a class-based Riverpod
  /// Notifier (D-16 / SC#5).
  ///
  /// CRITICAL DESIGN NOTE:
  /// This MUST be a class-based `Notifier`, NOT a void functional provider.
  /// The void functional form has no `.notifier` accessor, so
  /// `ref.read(outboxReplayServiceNotifierProvider.notifier).simulateOffline(val)`
  /// in [HomeSkeletonScreen] would fail to compile.
  ///
  /// The class-based form generates `outboxReplayServiceNotifierProvider` with
  /// a `.notifier` accessor that returns the [OutboxReplayServiceNotifier]
  /// instance, exposing [simulateOffline].
  ///
  /// keepAlive: true — the service must live for the entire app lifecycle.
  OutboxReplayServiceNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboxReplayServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboxReplayServiceNotifierHash();

  @$internal
  @override
  OutboxReplayServiceNotifier create() => OutboxReplayServiceNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void>(value),
    );
  }
}

String _$outboxReplayServiceNotifierHash() =>
    r'bc9d234c2a668e448354e8bb3dcb6efe4fdf9e03';

/// Manages the [OutboxReplayService] lifecycle as a class-based Riverpod
/// Notifier (D-16 / SC#5).
///
/// CRITICAL DESIGN NOTE:
/// This MUST be a class-based `Notifier`, NOT a void functional provider.
/// The void functional form has no `.notifier` accessor, so
/// `ref.read(outboxReplayServiceNotifierProvider.notifier).simulateOffline(val)`
/// in [HomeSkeletonScreen] would fail to compile.
///
/// The class-based form generates `outboxReplayServiceNotifierProvider` with
/// a `.notifier` accessor that returns the [OutboxReplayServiceNotifier]
/// instance, exposing [simulateOffline].
///
/// keepAlive: true — the service must live for the entire app lifecycle.

abstract class _$OutboxReplayServiceNotifier extends $Notifier<void> {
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

/// Reactive [Stream<int>] counting pending outbox entries.
///
/// Used by [HomeSkeletonScreen] for the live pending-count badge (SC#5).
/// Re-emits every time an entry is enqueued, marked done, or marked failed.

@ProviderFor(outboxPendingCount)
final outboxPendingCountProvider = OutboxPendingCountProvider._();

/// Reactive [Stream<int>] counting pending outbox entries.
///
/// Used by [HomeSkeletonScreen] for the live pending-count badge (SC#5).
/// Re-emits every time an entry is enqueued, marked done, or marked failed.

final class OutboxPendingCountProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  /// Reactive [Stream<int>] counting pending outbox entries.
  ///
  /// Used by [HomeSkeletonScreen] for the live pending-count badge (SC#5).
  /// Re-emits every time an entry is enqueued, marked done, or marked failed.
  OutboxPendingCountProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboxPendingCountProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboxPendingCountHash();

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    return outboxPendingCount(ref);
  }
}

String _$outboxPendingCountHash() =>
    r'4197821bd7da85e86a7fcef34fbda5ad611681b5';

/// Reactive list of `failed` (dead-letter) outbox entries.
///
/// Used by [OutboxDeadLetterScreen] (UI-SPEC §A5) to render the per-item
/// Retry/Discard list. Re-emits whenever an entry dead-letters (max-attempts
/// reached), is retried (leaves the failed set), or is discarded.

@ProviderFor(outboxDeadLetter)
final outboxDeadLetterProvider = OutboxDeadLetterProvider._();

/// Reactive list of `failed` (dead-letter) outbox entries.
///
/// Used by [OutboxDeadLetterScreen] (UI-SPEC §A5) to render the per-item
/// Retry/Discard list. Re-emits whenever an entry dead-letters (max-attempts
/// reached), is retried (leaves the failed set), or is discarded.

final class OutboxDeadLetterProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<OutboxDeadLetterItem>>,
          List<OutboxDeadLetterItem>,
          Stream<List<OutboxDeadLetterItem>>
        >
    with
        $FutureModifier<List<OutboxDeadLetterItem>>,
        $StreamProvider<List<OutboxDeadLetterItem>> {
  /// Reactive list of `failed` (dead-letter) outbox entries.
  ///
  /// Used by [OutboxDeadLetterScreen] (UI-SPEC §A5) to render the per-item
  /// Retry/Discard list. Re-emits whenever an entry dead-letters (max-attempts
  /// reached), is retried (leaves the failed set), or is discarded.
  OutboxDeadLetterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboxDeadLetterProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboxDeadLetterHash();

  @$internal
  @override
  $StreamProviderElement<List<OutboxDeadLetterItem>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<OutboxDeadLetterItem>> create(Ref ref) {
    return outboxDeadLetter(ref);
  }
}

String _$outboxDeadLetterHash() => r'7e63193c97c5ea38e405600c2c4f3e82b47f3fd2';
