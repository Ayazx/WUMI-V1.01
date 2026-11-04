import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/record_sharing.dart';

/// A typed failure for the record-sharing flows (D4-13, migration …0065).
/// Carries a user-safe, already-localized [message] plus discriminating flags the
/// UI acts on distinctly — mirrors [VaultException]'s shape.
///
/// - [stepUpFailed] — the server rejected the step-up proof for a posture change
///   (`step_up_required`); the toggle reverts and the UI asks the patient to retry.
/// - [notFound] — a hide/reveal targeted a resource that does not exist or is not
///   the caller's (`not_found`); the UI surfaces a calm "no longer available".
/// - [offline] — a connectivity failure (the change can't be reconciled offline).
class RecordSharingException implements Exception {
  const RecordSharingException(
    this.message, {
    this.stepUpFailed = false,
    this.notFound = false,
    this.offline = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;
  final bool stepUpFailed;
  final bool notFound;
  final bool offline;

  @override
  String toString() => 'RecordSharingException: $message';
}

/// Thin wrapper over the consent-posture boundary (migration …0065):
///   * `api_set_record_sharing_posture(p_posture, p_stepup_password)` — the
///     STEP-UP-gated global posture change (the server bcrypt-verifies the
///     account password before applying — DF-49: bind the proof to the mutation).
///   * `api_hide_record_from_providers(p_type, p_id)` — Open-posture per-item
///     blocklist (validates ownership → `not_found`).
///   * `api_reveal_record_to_providers(p_type, p_id)` — expose a specific Vault
///     item to providers (validates ownership → `not_found`).
///   * a self-scoped read of `patients.record_sharing_posture` — the current default.
///
/// NO business logic, NO Riverpod (mirrors [VaultRepository]/[ConsentRepository]).
class RecordSharingRepository {
  RecordSharingRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the patient's current record-sharing posture (self-scoped read of
  /// `patients.record_sharing_posture`). Fails closed to [RecordSharingPosture.private]
  /// when there is no session / no patient row (never guesses Open).
  Future<RecordSharingPosture> loadPosture() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return RecordSharingPosture.private;
    final row = await _supabase
        .from('patients')
        .select('record_sharing_posture')
        .eq('user_id', uid)
        .maybeSingle();
    return RecordSharingPosture.fromWire(row?['record_sharing_posture'] as String?);
  }

  /// Sets the global posture behind a REQUIRED step-up ([stepUpPassword] — the
  /// account password the server re-verifies via `api_set_record_sharing_posture`).
  /// A wrong/absent proof throws a [RecordSharingException] with [stepUpFailed].
  /// [errorMessage]/[stepUpFailedMessage]/[offlineMessage] are already-localized.
  Future<void> setPosture(
    RecordSharingPosture posture, {
    required String stepUpPassword,
    required String errorMessage,
    required String stepUpFailedMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc('api_set_record_sharing_posture', params: {
        'p_posture': posture.wire,
        'p_stepup_password': stepUpPassword,
      });
    } on PostgrestException catch (e) {
      if (e.message.contains('step_up_required')) {
        throw RecordSharingException(stepUpFailedMessage, stepUpFailed: true);
      }
      throw RecordSharingException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw RecordSharingException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Hides a single item from providers (Open-posture per-item blocklist,
  /// `api_hide_record_from_providers`). A stale / not-owned resource throws with
  /// [notFound].
  Future<void> hideFromProviders({
    required String resourceType,
    required String resourceId,
    required String errorMessage,
    required String notFoundMessage,
    required String offlineMessage,
  }) async {
    await _mutateShare(
      rpc: 'api_hide_record_from_providers',
      resourceType: resourceType,
      resourceId: resourceId,
      errorMessage: errorMessage,
      notFoundMessage: notFoundMessage,
      offlineMessage: offlineMessage,
    );
  }

  /// Reveals a specific Vault item to providers (`api_reveal_record_to_providers`).
  Future<void> revealToProviders({
    required String resourceType,
    required String resourceId,
    required String errorMessage,
    required String notFoundMessage,
    required String offlineMessage,
  }) async {
    await _mutateShare(
      rpc: 'api_reveal_record_to_providers',
      resourceType: resourceType,
      resourceId: resourceId,
      errorMessage: errorMessage,
      notFoundMessage: notFoundMessage,
      offlineMessage: offlineMessage,
    );
  }

  Future<void> _mutateShare({
    required String rpc,
    required String resourceType,
    required String resourceId,
    required String errorMessage,
    required String notFoundMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc(rpc, params: {
        'p_resource_type': resourceType,
        'p_resource_id': resourceId,
      });
    } on PostgrestException catch (e) {
      if (e.message.contains('not_found')) {
        throw RecordSharingException(notFoundMessage, notFound: true);
      }
      throw RecordSharingException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw RecordSharingException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }
}
