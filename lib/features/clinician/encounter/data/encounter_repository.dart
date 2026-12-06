import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../domain/consultation_document.dart';
import '../domain/encounter_draft.dart';

/// The distinct server/connectivity failure the encounter write flow can hit —
/// the screen maps each to its own localized message (04-UI-SPEC §6): a finalized
/// encounter's child write is [locked]; a re-save of a finalized encounter is
/// [notEditable]; a wrong id is [notFound]; a connectivity failure is [offline].
enum EncounterErrorKind {
  offline,
  locked,
  notEditable,
  notFound,
  permissionDenied,
  conflict,
  generic,
}

/// A typed failure carrying the [EncounterErrorKind] the screen localizes. The
/// draft is NEVER lost on any of these (the local encrypted draft survives — D4-32).
class EncounterException implements Exception {
  const EncounterException(this.kind);

  final EncounterErrorKind kind;

  @override
  String toString() => 'EncounterException(${kind.name})';
}

/// A vital-sign normal band from `public.reference_ranges` (non-PHI lookup).
class VitalBand {
  const VitalBand({required this.unit, this.normalLow, this.normalHigh});

  final String unit;
  final double? normalLow;
  final double? normalHigh;
}

/// Current authorized consultation snapshot used as the base of an edit.
class ConsultationSnapshot {
  const ConsultationSnapshot({
    required this.patientId,
    required this.updatedAt,
    required this.classCode,
    required this.status,
    this.reason,
    this.note,
    this.assessment,
    this.document,
  });

  final String patientId;
  final String updatedAt;
  final String classCode;
  final String status;
  final String? reason;
  final String? note;
  final String? assessment;
  final ConsultationDocument? document;
}

/// Thin wrapper over the …0060 encounter write RPCs (ENC-02) — NO business logic,
/// NO Riverpod (mirrors [MedicalInfoRepository]). Every method funnels through the
/// SECURITY DEFINER `api_*` wrappers (never a direct clinical-table insert — the
/// narratives are encrypted server-side; the client has no `authz` USAGE). The
/// distinct P0001 error codes are mapped to an [EncounterErrorKind] so the screen
/// shows the right message and keeps the draft.
class EncounterRepository {
  EncounterRepository(this._supabase);

  final SupabaseClient _supabase;

  static const String icd10System = 'http://hl7.org/fhir/sid/icd-10';

  /// Creates (null [encounterId]) or updates an in-progress encounter and returns
  /// its id. The create path mints the …0038 treatment grant.
  ///
  /// [partOfEncounterId] + [episodeOfCareId] are the D4-35 care-thread links, set
  /// SILENTLY when this visit is documented FROM another visit (a follow-up) — they
  /// ride the EXISTING `api_save_encounter` params (added up front in …0060; no RPC
  /// change). On the UPDATE path the RPC COALESCEs them, so a plain re-save never
  /// clears an already-set link.
  Future<String> saveEncounter({
    required String patientId,
    required String organizationId,
    required String classCode,
    String? reason,
    String? note,
    String? assessment,
    String? encounterId,
    String? partOfEncounterId,
    String? episodeOfCareId,
    String? expectedUpdatedAt,
  }) async {
    return _guard(() async {
      final id = await _supabase.rpc(
        'api_save_encounter',
        params: {
          'p_patient_id': patientId,
          'p_organization_id': organizationId,
          'p_class_code': classCode,
          'p_reason': reason,
          'p_note': note,
          'p_assessment': assessment,
          'p_encounter_id': encounterId,
          'p_part_of_encounter_id': partOfEncounterId,
          'p_episode_of_care_id': episodeOfCareId,
          if (expectedUpdatedAt != null)
            'p_expected_updated_at': expectedUpdatedAt,
        },
      );
      return id as String;
    });
  }

  Future<ConsultationSnapshot> readConsultation({
    required String encounterId,
    required String organizationId,
  }) => _guard(() async {
    final result = await _supabase.rpc(
      'api_read_consultation',
      params: {
        'p_encounter_id': encounterId,
        'p_organization_id': organizationId,
      },
    );
    final row = Map<String, dynamic>.from(result as Map);
    final Object? document = row['stale'] == true ? null : row['document'];
    return ConsultationSnapshot(
      patientId: row['patient_id'] as String,
      updatedAt: row['updated_at'] as String,
      classCode: row['class_code'] as String,
      status: row['status'] as String,
      reason: row['reason'] as String?,
      note: row['note'] as String?,
      assessment: row['assessment'] as String?,
      document: document == null
          ? null
          : ConsultationDocument.fromJson(
              Map<String, dynamic>.from(document as Map),
            ),
    );
  });

  Future<String> commitConsultation({
    required EncounterDraft draft,
    required ConsultationDocument document,
    required String requestKey,
    String? partOfEncounterId,
    String? episodeOfCareId,
  }) => _guard(() async {
    final result = await _supabase.rpc(
      'api_commit_mobile_consultation',
      params: {
        'p_request_key': requestKey,
        'p_patient_id': draft.patientId,
        'p_organization_id': draft.organizationId,
        'p_encounter_id': draft.encounterId,
        'p_expected_updated_at': draft.updatedAt,
        'p_reason': draft.reason,
        'p_assessment': draft.assessment,
        'p_document': document.toJson(),
        'p_class_code': draft.classCode,
        'p_part_of_encounter_id': partOfEncounterId,
        'p_episode_of_care_id': episodeOfCareId,
        'p_diagnoses': [
          for (final diagnosis in draft.diagnoses)
            {
              'code_system': diagnosis.codeSystem,
              'code_code': diagnosis.codeCode,
              'display': diagnosis.display,
              'note': diagnosis.isCoded
                  ? diagnosis.note
                  : (diagnosis.note ?? diagnosis.display),
            },
        ],
        'p_vitals': [
          for (final vital in draft.vitals)
            if (vital.value != null) vital.toJson(),
        ],
      },
    );
    return result as String;
  });

  /// Reads the current server `updated_at` for G-65 optimistic locking.
  Future<String?> fetchEncounterUpdatedAt(String encounterId) async {
    try {
      final row = await _supabase
          .from('encounters')
          .select('updated_at')
          .eq('id', encounterId)
          .maybeSingle();
      return row?['updated_at'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Adds one diagnosis to an in-progress encounter (a coded ICD-10 pick, or the
  /// free-text fallback = null [system]/[code] + a [note]).
  Future<void> addDiagnosis({
    required String encounterId,
    String? system,
    String? code,
    String? display,
    int? rank,
    String? note,
  }) async {
    await _guard(() async {
      await _supabase.rpc(
        'api_add_encounter_diagnosis',
        params: {
          'p_encounter_id': encounterId,
          'p_system': system,
          'p_code': code,
          'p_display': display,
          'p_rank': rank,
          'p_note': note,
        },
      );
      return null;
    });
  }

  /// Records one vital observation (plain typed value[x]) into an in-progress
  /// encounter; it auto-flows into the Phase-3 trends.
  Future<void> recordObservation({
    required String encounterId,
    required String codeSystem,
    required String codeCode,
    required String codeDisplay,
    required double value,
    required String unit,
  }) async {
    await _guard(() async {
      await _supabase.rpc(
        'api_record_observation',
        params: {
          'p_encounter_id': encounterId,
          'p_code_system': codeSystem,
          'p_code_code': codeCode,
          'p_code_display': codeDisplay,
          'p_value_quantity': value,
          'p_value_unit': unit,
          'p_effective_time': null,
          'p_note': null,
        },
      );
      return null;
    });
  }

  /// Flips the encounter to `finished` (read-only).
  Future<void> finalizeEncounter({required String encounterId}) async {
    await _guard(() async {
      await _supabase.rpc(
        'api_finalize_encounter',
        params: {'p_encounter_id': encounterId},
      );
      return null;
    });
  }

  /// Appends a timestamped addendum (encrypted, append-only) — the sanctioned
  /// post-finalize edit path; flips the encounter to `amended`.
  Future<void> addAddendum({
    required String encounterId,
    required String text,
  }) async {
    await _guard(() async {
      await _supabase.rpc(
        'api_add_encounter_addendum',
        params: {'p_encounter_id': encounterId, 'p_text': text},
      );
      return null;
    });
  }

  /// Loads the non-PHI vital-sign normal bands (`public.reference_ranges`) keyed
  /// by LOINC code, for the out-of-range chip. A failure returns an empty map (the
  /// chip simply does not render — never a false positive).
  Future<Map<String, VitalBand>> loadReferenceRanges() async {
    try {
      final rows =
          await _supabase
                  .from('reference_ranges')
                  .select('loinc_code, unit, normal_low, normal_high')
              as List<dynamic>;
      final out = <String, VitalBand>{};
      for (final r in rows.cast<Map<String, dynamic>>()) {
        final code = r['loinc_code'] as String?;
        if (code == null) continue;
        out[code] = VitalBand(
          unit: (r['unit'] as String?) ?? '',
          normalLow: (r['normal_low'] as num?)?.toDouble(),
          normalHigh: (r['normal_high'] as num?)?.toDouble(),
        );
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  /// Runs [action], mapping a PostgrestException's P0001 message + a connectivity
  /// failure onto the typed [EncounterErrorKind] (the WR-03 offline boundary).
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw EncounterException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const EncounterException(EncounterErrorKind.offline);
      }
      rethrow;
    }
  }

  EncounterErrorKind _kindFor(String message) {
    if (message.contains('linked_encounter_locked_or_invalid')) {
      return EncounterErrorKind.locked;
    }
    if (message.contains('encounter_not_editable')) {
      return EncounterErrorKind.notEditable;
    }
    if (message.contains('encounter_not_found')) {
      return EncounterErrorKind.notFound;
    }
    if (message.contains('not_authorized')) {
      return EncounterErrorKind.permissionDenied;
    }
    if (message.contains('encounter_conflict')) {
      return EncounterErrorKind.conflict;
    }
    return EncounterErrorKind.generic;
  }
}
