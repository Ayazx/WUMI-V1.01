import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';

/// The distinct server/connectivity failure the order-write flow can hit — the
/// screen maps each to its own localized message (04-UI-SPEC §7): an order on a
/// finalized/other encounter is [locked] (linked_encounter_locked_or_invalid); a
/// missing encounter is [notFound]; a capability/facility failure is
/// [permissionDenied]; a connectivity failure is [offline].
enum OrderErrorKind { offline, locked, notFound, permissionDenied, generic }

/// A typed failure carrying the [OrderErrorKind] the screen localizes. The
/// selected tests are NEVER lost on any of these (the form keeps the selection).
class OrderException implements Exception {
  const OrderException(this.kind);

  final OrderErrorKind kind;

  @override
  String toString() => 'OrderException(${kind.name})';
}

/// A pickable lab facility for the D5-01 named-lab targeting selector (id + name only).
typedef LabFacilityOption = ({String id, String name});

/// Thin wrapper over the …0061 `api_create_service_request` RPC (LAB-01) — NO
/// business logic, NO Riverpod (mirrors [EncounterRepository]). Every order funnels
/// through the SECURITY DEFINER wrapper (never a direct `service_requests` insert —
/// the clinical reason is encrypted server-side; the client has no `authz` USAGE).
/// The distinct P0001 messages are mapped to an [OrderErrorKind] so the screen shows
/// the right message and keeps the selection.
class OrderRepository {
  OrderRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The LOINC catalog system the test picker searches (reusing CodedCatalogRepository).
  static const String loincSystem = 'http://loinc.org';

  /// Places ONE order for [display] within the in-progress [encounterId]. A coded
  /// LOINC pick passes [system] + [code]; the free-text fallback passes both null.
  /// A panel is one order (one row with the panel LOINC code). Ownership is derived
  /// server-side FROM the encounter; the order is unassigned (any Phase-5 lab).
  ///
  /// [partOfEncounterId] is the D4-35 care-thread link — set SILENTLY when the test
  /// is ordered FROM a source visit; it rides the EXISTING `p_part_of_encounter_id`
  /// param (added up front in …0061; no RPC change).
  Future<void> createOrder({
    required String encounterId,
    String? system,
    String? code,
    required String display,
    required String priority,
    String? reason,
    required String fulfillmentActor,
    String? partOfEncounterId,
    String visibilityScope = 'global',
    List<String> targetFacilityIds = const [],
  }) async {
    try {
      await _supabase.rpc('api_create_service_request', params: {
        'p_encounter_id': encounterId,
        'p_system': system,
        'p_code': code,
        'p_display': display,
        'p_priority': priority,
        'p_reason': reason,
        'p_fulfillment_actor': fulfillmentActor,
        'p_part_of_encounter_id': partOfEncounterId,
        // D5-01: default 'global' keeps every existing caller unchanged; 'named'
        // rides an explicit uuid[] of addressed labs (null when the list is empty).
        'p_visibility_scope': visibilityScope,
        'p_target_facility_ids':
            targetFacilityIds.isEmpty ? null : targetFacilityIds,
      });
    } on PostgrestException catch (e) {
      throw OrderException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const OrderException(OrderErrorKind.offline);
      rethrow;
    }
  }

  /// The D5-01 named-lab picker options — active lab facilities (id + name), via the
  /// SECURITY DEFINER `api_list_lab_facilities` (…0087). An ordering clinician is not
  /// a member of the labs, so a direct `facilities` select returns zero rows; this
  /// RPC supplies the pickable set (non-PHI: id + name only).
  Future<List<LabFacilityOption>> listLabFacilities() async {
    try {
      final res = await _supabase.rpc('api_list_lab_facilities');
      final list = (res as List).cast<Map<String, dynamic>>();
      return [
        for (final f in list)
          (id: f['id'] as String, name: (f['name'] as String?) ?? ''),
      ];
    } on PostgrestException catch (e) {
      throw OrderException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) throw const OrderException(OrderErrorKind.offline);
      rethrow;
    }
  }

  OrderErrorKind _kindFor(String message) {
    if (message.contains('linked_encounter_locked_or_invalid')) {
      return OrderErrorKind.locked;
    }
    if (message.contains('encounter_not_found')) {
      return OrderErrorKind.notFound;
    }
    if (message.contains('not_authorized')) {
      return OrderErrorKind.permissionDenied;
    }
    return OrderErrorKind.generic;
  }
}
