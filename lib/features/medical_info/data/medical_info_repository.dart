import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/asserted_fact.dart';

/// A non-localized fallback used ONLY when a failure escapes the initial page
/// load (whose message is rendered by the screen's `.when(error:)`); every
/// user-initiated call passes the localized string.
const String _fallbackMessage = 'Could not load your medical info.';

/// A typed failure for the patient-reported medical-info read/write (PAT-02 /
/// PAT-05). Carries a user-safe, already-localized message; mirrors
/// [TimelineException]'s shape (`lib/features/timeline/data/timeline_repository.dart`).
class MedicalInfoException implements Exception {
  const MedicalInfoException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'MedicalInfoException: $message';
}

/// The two-layer projection returned by `api_get_my_medical_info` (…0051):
/// [providerRecorded] (asserter='practitioner', read-only) + [addedByYou]
/// (asserter='patient', editable).
class MedicalInfoRead {
  const MedicalInfoRead({
    required this.providerRecorded,
    required this.addedByYou,
  });

  final List<AssertedFact> providerRecorded;
  final List<AssertedFact> addedByYou;
}

/// Thin wrapper over the …0051 medical-info RPCs — the ONLY plaintext-note
/// read/write path (T-03-13: the read RPC decrypts server-side; the write RPCs
/// encrypt server-side; the key never leaves the Vault, so the repo never selects
/// or writes a `note_cipher` column directly). NO business logic, NO Riverpod —
/// mirrors [TimelineRepository]'s shape.
class MedicalInfoRepository {
  MedicalInfoRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's own medical info split into the two layers
  /// (`api_get_my_medical_info`). [errorMessage] is OPTIONAL — the initial page
  /// load is surfaced through the notifier's [AsyncValue] and rendered by the
  /// screen's `.when(error:)`; a user-initiated refresh passes the localized
  /// string. Wraps a `PostgrestException` or a connectivity failure (the shared
  /// `looksOffline` boundary, WR-03); non-network unknowns rethrow.
  Future<MedicalInfoRead> loadMedicalInfo({String? errorMessage}) async {
    try {
      final result = await _supabase.rpc('api_get_my_medical_info')
          as Map<String, dynamic>;
      return MedicalInfoRead(
        providerRecorded: _parseLayer(result['provider_recorded']),
        addedByYou: _parseLayer(result['added_by_you']),
      );
    } on PostgrestException {
      throw MedicalInfoException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw MedicalInfoException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Adds an asserter='patient' fact via `api_add_my_asserted_fact` (…0051 — the
  /// note is encrypted server-side). [codeSystem]/[codeCode]/[codeDisplay] are
  /// the curated catalog pick (all null for the "other / not listed" free-note
  /// path, which then requires a non-empty [note]). The server HARD-CODES
  /// asserter='patient' and resolves the patient from `auth.uid()` — the client
  /// can never write a provider fact or another patient's row (PAT-05).
  Future<void> addFact({
    required AssertedFactKind kind,
    String? codeSystem,
    String? codeCode,
    String? codeDisplay,
    ClinicalStatus? clinicalStatus,
    String? note,
    required String errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_add_my_asserted_fact', params: {
        'p_kind': _kindWire(kind),
        'p_code_system': codeSystem,
        'p_code_code': codeCode,
        'p_code_display': codeDisplay,
        'p_clinical_status':
            clinicalStatus == null ? null : AssertedFact.clinicalStatusToWire(clinicalStatus),
        'p_note': note,
      });
    } on PostgrestException {
      throw MedicalInfoException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw MedicalInfoException(errorMessage);
      }
      rethrow;
    }
  }

  /// Updates the caller's OWN asserter='patient' fact (`api_update_my_asserted_fact`).
  /// A provider fact → `not_authorized` server-side (PAT-05).
  Future<void> updateFact({
    required AssertedFactKind kind,
    required String id,
    ClinicalStatus? clinicalStatus,
    String? note,
    required String errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_update_my_asserted_fact', params: {
        'p_kind': _kindWire(kind),
        'p_id': id,
        'p_clinical_status':
            clinicalStatus == null ? null : AssertedFact.clinicalStatusToWire(clinicalStatus),
        'p_note': note,
      });
    } on PostgrestException {
      throw MedicalInfoException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw MedicalInfoException(errorMessage);
      }
      rethrow;
    }
  }

  /// Deletes the caller's OWN asserter='patient' fact (`api_delete_my_asserted_fact`).
  /// A provider fact → `not_authorized` server-side (PAT-05 — never deletable).
  Future<void> deleteFact({
    required AssertedFactKind kind,
    required String id,
    required String errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_delete_my_asserted_fact', params: {
        'p_kind': _kindWire(kind),
        'p_id': id,
      });
    } on PostgrestException {
      throw MedicalInfoException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw MedicalInfoException(errorMessage);
      }
      rethrow;
    }
  }

  static List<AssertedFact> _parseLayer(dynamic layer) {
    if (layer is! List) return const [];
    return layer
        .cast<Map<String, dynamic>>()
        .map(AssertedFact.fromJson)
        .toList(growable: false);
  }

  /// The `p_kind` wire value — exposed so the offline outbox payload can build
  /// the same wire the RPC expects without duplicating the mapping.
  static String kindWire(AssertedFactKind kind) => _kindWire(kind);

  static String _kindWire(AssertedFactKind kind) => switch (kind) {
        AssertedFactKind.allergy => 'allergy',
        AssertedFactKind.condition => 'condition',
      };
}
