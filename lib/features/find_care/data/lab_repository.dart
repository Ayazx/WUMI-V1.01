import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../onboarding/data/w13_rpc.dart';

/// Patient lab search and booking (T6). Booking is a request: the patient
/// proposes a time within 30 days and the lab confirms.
class LabRepository {
  LabRepository(this._call);

  final RpcCaller _call;

  /// `{items: [{slug, name, area, city, home_collection, tests_matched}], next_cursor, directory_open}`
  Future<Map<String, dynamic>> search({String? query, String? city, bool homeCollection = false, String? cursor}) =>
      w13Rpc(_call, 'api_public_search_labs', {
        'p_query': (query?.trim().isEmpty ?? true) ? null : query!.trim(),
        'p_city': (city?.trim().isEmpty ?? true) ? null : city!.trim(),
        'p_home_collection': homeCollection ? true : null,
        'p_test_code': null,
        'p_cursor': cursor,
        'p_limit': 20,
        'p_client_key': null,
      });

  Future<Map<String, dynamic>> lab(String slug) =>
      w13Rpc(_call, 'api_public_get_lab', {'p_slug': slug, 'p_client_key': null});

  Future<Map<String, dynamic>> pendingOrders() =>
      w13Rpc(_call, 'api_list_my_pending_lab_orders', {'p_patient_id': null});

  /// `{patient_id, booking_open, items: [booking]}`
  Future<Map<String, dynamic>> myBookings() =>
      w13Rpc(_call, 'api_list_my_lab_bookings', {'p_patient_id': null});

  Future<Map<String, dynamic>> book({
    required String patientId,
    required String facilityId,
    required List<String> offeringIds,
    required String? serviceRequestId,
    required String mode,
    required DateTime slotStart,
    required Map<String, dynamic>? address,
    required String requestId,
  }) =>
      w13Rpc(_call, 'api_book_lab_visit', {
        'p_patient_id': patientId,
        'p_facility_id': facilityId,
        'p_offering_ids': offeringIds,
        'p_service_request_id': serviceRequestId,
        'p_mode': mode,
        'p_slot_start': slotStart.toUtc().toIso8601String(),
        'p_address': address,
        'p_request_id': requestId,
      });

  Future<void> cancel(String bookingId) => w13Rpc(_call, 'api_cancel_lab_booking', {
        'p_booking_id': bookingId,
        'p_reason': 'no_longer_needed',
        'p_request_id': newRequestId(),
      });
}

final labRepositoryProvider = Provider<LabRepository>((ref) => LabRepository(ref.watch(w13RpcCallerProvider)));

final labProfileProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, slug) => ref.watch(labRepositoryProvider).lab(slug),
);

final pendingLabOrdersProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(labRepositoryProvider).pendingOrders());

final myLabBookingsProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(labRepositoryProvider).myBookings());
