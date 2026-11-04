// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'order_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [OrderRepository]. keepAlive — the shared convention.

@ProviderFor(orderRepository)
final orderRepositoryProvider = OrderRepositoryProvider._();

/// The injectable [OrderRepository]. keepAlive — the shared convention.

final class OrderRepositoryProvider
    extends
        $FunctionalProvider<OrderRepository, OrderRepository, OrderRepository>
    with $Provider<OrderRepository> {
  /// The injectable [OrderRepository]. keepAlive — the shared convention.
  OrderRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'orderRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$orderRepositoryHash();

  @$internal
  @override
  $ProviderElement<OrderRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  OrderRepository create(Ref ref) {
    return orderRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OrderRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OrderRepository>(value),
    );
  }
}

String _$orderRepositoryHash() => r'c957f8b6a7a6fd0b62bfadb1a73733cd095f0e64';

/// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
/// order needs a connection, D4-32). Holds the multi-select selection + shared
/// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
/// once per selected test (a panel is one order) and keeps the selection on failure.

@ProviderFor(OrderNotifier)
final orderProvider = OrderNotifierFamily._();

/// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
/// order needs a connection, D4-32). Holds the multi-select selection + shared
/// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
/// once per selected test (a panel is one order) and keeps the selection on failure.
final class OrderNotifierProvider
    extends $NotifierProvider<OrderNotifier, OrderFormState> {
  /// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
  /// order needs a connection, D4-32). Holds the multi-select selection + shared
  /// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
  /// once per selected test (a panel is one order) and keeps the selection on failure.
  OrderNotifierProvider._({
    required OrderNotifierFamily super.from,
    required OrderArgs super.argument,
  }) : super(
         retry: null,
         name: r'orderProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$orderNotifierHash();

  @override
  String toString() {
    return r'orderProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  OrderNotifier create() => OrderNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OrderFormState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OrderFormState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OrderNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$orderNotifierHash() => r'82bb2995605a2036de91447912de73995abf8d6d';

/// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
/// order needs a connection, D4-32). Holds the multi-select selection + shared
/// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
/// once per selected test (a panel is one order) and keeps the selection on failure.

final class OrderNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          OrderNotifier,
          OrderFormState,
          OrderFormState,
          OrderFormState,
          OrderArgs
        > {
  OrderNotifierFamily._()
    : super(
        retry: null,
        name: r'orderProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
  /// order needs a connection, D4-32). Holds the multi-select selection + shared
  /// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
  /// once per selected test (a panel is one order) and keeps the selection on failure.

  OrderNotifierProvider call(OrderArgs args) =>
      OrderNotifierProvider._(argument: args, from: this);

  @override
  String toString() => r'orderProvider';
}

/// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
/// order needs a connection, D4-32). Holds the multi-select selection + shared
/// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
/// once per selected test (a panel is one order) and keeps the selection on failure.

abstract class _$OrderNotifier extends $Notifier<OrderFormState> {
  late final _$args = ref.$arg as OrderArgs;
  OrderArgs get args => _$args;

  OrderFormState build(OrderArgs args);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<OrderFormState, OrderFormState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<OrderFormState, OrderFormState>,
              OrderFormState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
