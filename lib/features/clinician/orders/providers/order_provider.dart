import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/order_repository.dart';
import '../domain/service_order.dart';

// The LOINC test picker reuses the shared CodedCatalogRepository (the "search,
// not free-type" catalog lookup) — re-exported so the order slice imports it
// from one place, exactly like the encounter slice re-exports it.
export '../../../medical_info/providers/medical_info_provider.dart'
    show codedCatalogRepositoryProvider;

part 'order_provider.g.dart';

/// The identifying argument for one order form (the family key): the in-progress
/// [encounterId] the order attaches to (the RPC derives patient/facility FROM it).
/// [partOfEncounterId] is the D4-35 care-thread link — non-null only when the test
/// is ordered FROM a source visit; threaded silently to the write RPC.
typedef OrderArgs = ({String encounterId, String? partOfEncounterId});

/// The injectable [OrderRepository]. keepAlive — the shared convention.
@Riverpod(keepAlive: true)
OrderRepository orderRepository(Ref ref) =>
    OrderRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the order-test form (composition ⑦): a persistent
/// multi-select [selected] list, a shared [priority] + [reason], and the DF-46
/// [patientFulfillable] flag. [placed] pulses true after a successful place;
/// [actionError] carries the last localized write failure (the selection is kept).
class OrderFormState {
  const OrderFormState({
    this.selected = const [],
    this.priority = OrderPriority.routine,
    this.reason,
    this.patientFulfillable = false,
    this.visibilityScope = 'global',
    this.targetFacilityIds = const [],
    this.availableLabs,
    this.labsLoading = false,
    this.submitting = false,
    this.actionError,
    this.placed = false,
  });

  final List<SelectedTest> selected;
  final OrderPriority priority;
  final String? reason;
  final bool patientFulfillable;

  /// D5-01 order visibility: 'global' (any Phase-5 lab — the default) or 'named'
  /// (only the labs in [targetFacilityIds] see the order).
  final String visibilityScope;
  final List<String> targetFacilityIds;

  /// The pickable lab set for 'named' targeting — null until first loaded.
  final List<LabFacilityOption>? availableLabs;
  final bool labsLoading;

  final bool submitting;
  final OrderErrorKind? actionError;
  final bool placed;

  OrderFormState copyWith({
    List<SelectedTest>? selected,
    OrderPriority? priority,
    String? reason,
    bool? patientFulfillable,
    String? visibilityScope,
    List<String>? targetFacilityIds,
    List<LabFacilityOption>? availableLabs,
    bool? labsLoading,
    bool? submitting,
    OrderErrorKind? actionError,
    bool clearActionError = false,
    bool? placed,
  }) =>
      OrderFormState(
        selected: selected ?? this.selected,
        priority: priority ?? this.priority,
        reason: reason ?? this.reason,
        patientFulfillable: patientFulfillable ?? this.patientFulfillable,
        visibilityScope: visibilityScope ?? this.visibilityScope,
        targetFacilityIds: targetFacilityIds ?? this.targetFacilityIds,
        availableLabs: availableLabs ?? this.availableLabs,
        labsLoading: labsLoading ?? this.labsLoading,
        submitting: submitting ?? this.submitting,
        actionError: clearActionError ? null : (actionError ?? this.actionError),
        placed: placed ?? this.placed,
      );
}

/// Drives the order-test form (LAB-01). Online-only (NO outbox branch — a clinical
/// order needs a connection, D4-32). Holds the multi-select selection + shared
/// priority/reason/fulfillment; [placeOrders] calls `api_create_service_request`
/// once per selected test (a panel is one order) and keeps the selection on failure.
@riverpod
class OrderNotifier extends _$OrderNotifier {
  late OrderArgs _args;

  @override
  OrderFormState build(OrderArgs args) {
    _args = args;
    return const OrderFormState();
  }

  /// Adds a test/panel to the persistent Selected list (deduped by [SelectedTest.key]).
  void addTest(SelectedTest test) {
    if (state.selected.any((t) => t.key == test.key)) return;
    state = state.copyWith(
      selected: [...state.selected, test],
      clearActionError: true,
      placed: false,
    );
  }

  /// Removes one test/panel from the Selected list.
  void removeTest(SelectedTest test) {
    state = state.copyWith(
      selected: state.selected.where((t) => t.key != test.key).toList(),
      clearActionError: true,
      placed: false,
    );
  }

  void setPriority(OrderPriority priority) =>
      state = state.copyWith(priority: priority, clearActionError: true);

  void setReason(String? reason) =>
      state = state.copyWith(reason: reason, clearActionError: true);

  void setPatientFulfillable(bool value) =>
      state = state.copyWith(patientFulfillable: value, clearActionError: true);

  /// D5-01: switch between 'global' (default) and 'named' targeting. Selecting
  /// 'named' lazily loads the pickable lab set the first time.
  void setVisibilityScope(String scope) {
    state = state.copyWith(visibilityScope: scope, clearActionError: true);
    if (scope == 'named' && state.availableLabs == null && !state.labsLoading) {
      loadLabs();
    }
  }

  /// Adds/removes a lab facility from the 'named' targeting set.
  void toggleTargetFacility(String facilityId) {
    final next = state.targetFacilityIds.contains(facilityId)
        ? state.targetFacilityIds.where((id) => id != facilityId).toList()
        : [...state.targetFacilityIds, facilityId];
    state = state.copyWith(targetFacilityIds: next, clearActionError: true);
  }

  /// Loads the pickable lab facilities for the 'named' selector (once).
  Future<void> loadLabs() async {
    if (state.labsLoading) return;
    state = state.copyWith(labsLoading: true);
    try {
      final labs = await ref.read(orderRepositoryProvider).listLabFacilities();
      if (!ref.mounted) return;
      state = state.copyWith(availableLabs: labs, labsLoading: false);
    } on OrderException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(labsLoading: false, actionError: e.kind);
    }
  }

  /// Places every selected test as its own ServiceRequest (a panel = one order),
  /// sharing the priority + reason + fulfillment actor. Returns true on success;
  /// on the first failure it surfaces the typed error and KEEPS the selection.
  Future<bool> placeOrders() async {
    final s = state;
    if (s.submitting || s.selected.isEmpty) return false;
    state = s.copyWith(submitting: true, clearActionError: true, placed: false);

    final repo = ref.read(orderRepositoryProvider);
    final actor = s.patientFulfillable ? 'patient' : 'lab';
    final reason =
        (s.reason == null || s.reason!.trim().isEmpty) ? null : s.reason!.trim();
    // D5-01: only send 'named' when at least one lab is actually chosen — otherwise
    // fall back to 'global' so an order is never created invisible to every lab.
    final scope = s.visibilityScope == 'named' && s.targetFacilityIds.isNotEmpty
        ? 'named'
        : 'global';
    final targets = scope == 'named' ? s.targetFacilityIds : const <String>[];
    try {
      for (final test in s.selected) {
        await repo.createOrder(
          encounterId: _args.encounterId,
          system: test.codeSystem,
          code: test.codeCode,
          display: test.display,
          priority: s.priority.wire,
          reason: reason,
          fulfillmentActor: actor,
          partOfEncounterId: _args.partOfEncounterId, // D4-35 silent care-thread link
          visibilityScope: scope,
          targetFacilityIds: targets,
        );
      }
      if (!ref.mounted) return true;
      state = state.copyWith(submitting: false, placed: true);
      return true;
    } on OrderException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(submitting: false, actionError: e.kind);
      return false;
    }
  }
}
