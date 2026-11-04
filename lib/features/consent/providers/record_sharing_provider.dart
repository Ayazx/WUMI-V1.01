import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/record_sharing_repository.dart';
import '../domain/record_sharing.dart';

part 'record_sharing_provider.g.dart';

/// The injectable [RecordSharingRepository] (D4-13). keepAlive — mirrors
/// [vaultRepositoryProvider]/[consentRepositoryProvider].
@Riverpod(keepAlive: true)
RecordSharingRepository recordSharingRepository(Ref ref) =>
    RecordSharingRepository(ref.watch(supabaseClientProvider));

/// Drives the patient Record-sharing section (UI-SPEC §10, comp ⑩). Loads the
/// current posture, then applies a step-up-gated posture change: the posture
/// switch is OPTIMISTIC (the card flips immediately) and RECONCILED — on the
/// server rejecting the step-up (or any error) the notifier REVERTS to the prior
/// posture and surfaces a localized [RecordSharingState.error]. The step-up proof
/// (the account password) is passed straight through to the RPC, which re-verifies
/// it server-side (the change is never a bare RPC call — D4-13 / DF-49).
@riverpod
class RecordSharingNotifier extends _$RecordSharingNotifier {
  @override
  Future<RecordSharingState> build() async {
    final posture = await ref.watch(recordSharingRepositoryProvider).loadPosture();
    return RecordSharingState(posture: posture);
  }

  RecordSharingState get _state =>
      state.value ?? const RecordSharingState();

  /// Changes the global posture behind the required step-up. [stepUpPassword] is
  /// the account password captured by the AUTH-07 step-up prompt BEFORE this call;
  /// the server re-verifies it. A no-op if [posture] already matches. On failure
  /// the optimistic flip is REVERTED and [RecordSharingException.message] is set
  /// on the state (and re-thrown so the caller can branch on the failure kind).
  Future<void> setPosture(
    RecordSharingPosture posture, {
    required String stepUpPassword,
    required String errorMessage,
    required String stepUpFailedMessage,
    required String offlineMessage,
  }) async {
    final previous = _state;
    if (previous.posture == posture) return;

    // Optimistic flip (reconciled below).
    state = AsyncData(previous.copyWith(posture: posture, saving: true, error: null));
    try {
      await ref.read(recordSharingRepositoryProvider).setPosture(
            posture,
            stepUpPassword: stepUpPassword,
            errorMessage: errorMessage,
            stepUpFailedMessage: stepUpFailedMessage,
            offlineMessage: offlineMessage,
          );
      if (!ref.mounted) return;
      state = AsyncData(_state.copyWith(saving: false, error: null));
    } on RecordSharingException catch (e) {
      if (!ref.mounted) return;
      // Reconcile: revert to the prior posture + surface the localized failure.
      state = AsyncData(previous.copyWith(saving: false, error: e.message));
      rethrow;
    }
  }

  /// Hides a single item from providers (Open-posture per-item revoke). Surfaced
  /// from the timeline detail sheet via [PerItemShareAction]. Re-throws the typed
  /// exception so the caller can show the confirmed / not-found copy.
  Future<void> hideItem({
    required String resourceType,
    required String resourceId,
    required String errorMessage,
    required String notFoundMessage,
    required String offlineMessage,
  }) async {
    await ref.read(recordSharingRepositoryProvider).hideFromProviders(
          resourceType: resourceType,
          resourceId: resourceId,
          errorMessage: errorMessage,
          notFoundMessage: notFoundMessage,
          offlineMessage: offlineMessage,
        );
  }

  /// Reveals a specific Vault item to providers (the reveal path).
  Future<void> revealItem({
    required String resourceType,
    required String resourceId,
    required String errorMessage,
    required String notFoundMessage,
    required String offlineMessage,
  }) async {
    await ref.read(recordSharingRepositoryProvider).revealToProviders(
          resourceType: resourceType,
          resourceId: resourceId,
          errorMessage: errorMessage,
          notFoundMessage: notFoundMessage,
          offlineMessage: offlineMessage,
        );
  }
}
