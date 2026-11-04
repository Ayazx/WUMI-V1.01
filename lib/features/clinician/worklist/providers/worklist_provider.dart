import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/worklist_repository.dart';
import '../domain/worklist_summary.dart';

part 'worklist_provider.g.dart';

/// The injectable [WorklistRepository] (D4-02). keepAlive — the shared convention.
@Riverpod(keepAlive: true)
WorklistRepository worklistRepository(Ref ref) =>
    WorklistRepository(ref.watch(supabaseClientProvider));

/// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
/// null defaults to the primary membership server-side). The read is AUDITED +
/// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
/// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
/// renders as the specific error + Retry.
@riverpod
class WorklistNotifier extends _$WorklistNotifier {
  @override
  Future<WorklistSummary> build(String? organizationId) {
    return ref.watch(worklistRepositoryProvider).loadWorklist(
          organizationId: organizationId,
          errorMessage: null,
        );
  }

  /// Retry / pull-to-refresh — re-runs [build] (a fresh AUDITED read).
  void refresh() => ref.invalidateSelf();

  /// Cancels a placed order (the "My open orders" destructive) then refreshes the
  /// worklist so the cancelled order drops off. Rethrows [WorklistException] with
  /// the localized [errorMessage] so the caller can surface a SnackBar; the DB is
  /// the real boundary (a server rejection never mutates local state).
  Future<void> cancelOrder(
    String serviceRequestId, {
    required String errorMessage,
  }) async {
    await ref.read(worklistRepositoryProvider).cancelOrder(
          serviceRequestId,
          errorMessage: errorMessage,
        );
    ref.invalidateSelf();
  }
}
