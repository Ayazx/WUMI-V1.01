import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'analytics_models.dart';
import 'analytics_repository.dart';

typedef RoleAnalyticsQuery = ({String facilityId, String roleView, int days});
typedef PatientHealthAnalyticsQuery = ({String? patientId, int days});

final analyticsRepositoryProvider = Provider<AnalyticsRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return AnalyticsRepository(supabase);
});

final roleAnalyticsProvider = FutureProvider.autoDispose
    .family<RoleAnalyticsData, RoleAnalyticsQuery>((ref, query) async {
  final repo = ref.watch(analyticsRepositoryProvider);
  return repo.getRoleAnalytics(
    facilityId: query.facilityId,
    roleView: query.roleView,
    days: query.days,
  );
});

final patientHealthAnalyticsProvider = FutureProvider.autoDispose
    .family<PatientHealthAnalyticsData, PatientHealthAnalyticsQuery>(
        (ref, query) async {
  final repo = ref.watch(analyticsRepositoryProvider);
  return repo.getPatientHealthAnalytics(
    patientId: query.patientId,
    days: query.days,
  );
});

final platformAnalyticsProvider = FutureProvider.autoDispose
    .family<PlatformAnalyticsData, int>((ref, days) async {
  final repo = ref.watch(analyticsRepositoryProvider);
  return repo.getPlatformAnalytics(days: days);
});
