import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'referral_models.dart';
import 'referral_repository.dart';

/// Query key for [facilityReferralsProvider].
typedef FacilityReferralsQuery = ({
  String facilityId,
  String direction,
  String? status,
});

/// Repository provider backed by the shared [supabaseClientProvider].
final referralRepositoryProvider = Provider<ReferralRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return ReferralRepository(supabase);
});

/// Signed-in patient's cross-facility specialist referrals
/// (`api_list_my_referrals`).
final myReferralsProvider =
    FutureProvider.autoDispose<List<ClinicalReferral>>((ref) async {
  final repo = ref.watch(referralRepositoryProvider);
  return repo.listMyReferrals();
});

/// Facility-scoped incoming/outgoing clinical referrals
/// (`api_list_facility_referrals`).
final facilityReferralsProvider = FutureProvider.autoDispose
    .family<List<ClinicalReferral>, FacilityReferralsQuery>((ref, query) async {
  final repo = ref.watch(referralRepositoryProvider);
  return repo.listFacilityReferrals(
    facilityId: query.facilityId,
    direction: query.direction,
    status: query.status,
  );
});
