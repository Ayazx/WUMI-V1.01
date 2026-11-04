import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/pharmacy_prescriptions_repository.dart';
import '../domain/pharmacy_prescriptions_list.dart';

part 'pharmacy_prescriptions_provider.g.dart';

/// The injectable [PharmacyPrescriptionsRepository]. keepAlive by the shared
/// convention (no socket, no claim path here — this is a plain read).
@Riverpod(keepAlive: true)
PharmacyPrescriptionsRepository pharmacyPrescriptionsRepository(Ref ref) =>
    PharmacyPrescriptionsRepository(ref.watch(supabaseClientProvider));

/// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
/// change refetches; search is applied client-side over the loaded page
/// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
/// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.
@riverpod
Future<PharmacyPrescriptionsList> pharmacyPrescriptions(
  Ref ref, {
  required String laneFilter,
}) async {
  return ref
      .watch(pharmacyPrescriptionsRepositoryProvider)
      .load(laneFilter: laneFilter);
}
