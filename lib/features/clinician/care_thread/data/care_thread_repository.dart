import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/care_thread.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial thread load
/// (whose message the screen's error state renders); every user-initiated retry /
/// action passes the localized string.
const String _fallbackMessage = 'Could not load this care thread.';

/// A typed failure for the D4-35/36 care-thread flow. Carries a user-safe,
/// already-localized message; mirrors [ClinicianRecordException]'s shape.
class CareThreadException implements Exception {
  const CareThreadException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'CareThreadException: $message';
}

/// Thin wrapper over the …0068 care-thread RPCs (D4-35/36) — NO business logic, NO
/// Riverpod (mirrors [ClinicianRecordRepository]). Every read goes through the
/// AUDITED SECURITY DEFINER `api_get_care_thread` (never a direct `.select()` — a
/// cross-actor select is self-or-bypass → 0 rows + skips the audit). The
/// action-driven [bookFollowUp] handoff PASSES the source visit's link params
/// (part_of_encounter_id + episode_of_care_id) to the EXISTING `api_save_encounter`
/// wrapper so the thread forms silently — no write RPC signature change (Review
/// HIGH explicit handoff).
class CareThreadRepository {
  CareThreadRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the whole care thread for the anchor [encounterId] via
  /// `api_get_care_thread` (audited, per-row consent/vault-scoped).
  Future<CareThread> loadThread(
    String encounterId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_care_thread', params: {
        'p_encounter_id': encounterId,
      }) as Map<String, dynamic>;
      return CareThread.fromJson(result);
    } on PostgrestException {
      throw CareThreadException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw CareThreadException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Opens/names an optional episode via `api_start_episode` and (when
  /// [encounterId] is given) attaches the anchor visit to it — the "Name this
  /// episode" affordance (D4-36).
  Future<void> startEpisode({
    required String patientId,
    required String title,
    String? typeSystem,
    String? typeCode,
    String? typeDisplay,
    String? encounterId,
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_start_episode', params: {
        'p_patient_id': patientId,
        'p_title': title,
        'p_type_system': typeSystem,
        'p_type_code': typeCode,
        'p_type_display': typeDisplay,
        'p_encounter_id': encounterId,
      });
    } on PostgrestException {
      throw CareThreadException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw CareThreadException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// The action-driven handoff (D4-35): creates a minimal in-progress follow-up
  /// encounter FROM the source visit, SILENTLY setting the link params — the source
  /// visit as `part_of_encounter_id` and its `episode_of_care_id` — on the EXISTING
  /// `api_save_encounter` wrapper (no RPC change). Returns the new encounter id so
  /// the caller can navigate into it (document / order / refill), each child then
  /// joining the thread through this encounter.
  Future<String> bookFollowUp({
    required String patientId,
    required String organizationId,
    required String partOfEncounterId,
    String? episodeOfCareId,
    String? errorMessage,
  }) async {
    try {
      final id = await _supabase.rpc('api_save_encounter', params: {
        'p_patient_id': patientId,
        'p_organization_id': organizationId,
        'p_class_code': 'AMB',
        'p_part_of_encounter_id': partOfEncounterId,
        'p_episode_of_care_id': episodeOfCareId,
      });
      return id as String;
    } on PostgrestException {
      throw CareThreadException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw CareThreadException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
