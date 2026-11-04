import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/lab_results_repository.dart';
import '../domain/lab_results_list.dart';

part 'lab_results_provider.g.dart';

/// The injectable [LabResultsRepository]. keepAlive by the shared convention (no
/// socket, no claim path here — this is a plain read).
@Riverpod(keepAlive: true)
LabResultsRepository labResultsRepository(Ref ref) =>
    LabResultsRepository(ref.watch(supabaseClientProvider));

/// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
/// filter-chip change refetches; search is applied client-side over the loaded page
/// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
/// = `ref.invalidate(labResultsProvider(statusFilter: …))`.
@riverpod
Future<LabResultsList> labResults(Ref ref, {String? statusFilter}) async {
  return ref.watch(labResultsRepositoryProvider).load(statusFilter: statusFilter);
}
