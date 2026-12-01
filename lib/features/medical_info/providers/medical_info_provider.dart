import 'dart:convert';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/outbox/base_version.dart';
import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../patient/providers/patient_identity_provider.dart';
import '../../reference_data/data/coded_catalog_repository.dart';
import '../data/medical_info_repository.dart';
import '../domain/asserted_fact.dart';

part 'medical_info_provider.g.dart';

/// The injectable [MedicalInfoRepository] (PAT-02/PAT-05). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
MedicalInfoRepository medicalInfoRepository(Ref ref) =>
    MedicalInfoRepository(ref.watch(supabaseClientProvider));

/// The injectable [CodedCatalogRepository] (the shared search-not-free-type
/// catalog lookup, D3-14/15). keepAlive — the same convention.
@Riverpod(keepAlive: true)
CodedCatalogRepository codedCatalogRepository(Ref ref) =>
    CodedCatalogRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the medical-info surface (UI-SPEC §6).
///
/// [providerRecorded] is the read-only clinician layer; [addedByYou] is the
/// editable patient layer. [submitting] pulses true during an add/edit/delete;
/// [actionError] carries a localized write failure; [queuedOffline] pulses true
/// for exactly one state after a write was enqueued to the outbox (D3-34).
class MedicalInfoState {
  const MedicalInfoState({
    this.providerRecorded = const [],
    this.addedByYou = const [],
    this.submitting = false,
    this.actionError,
    this.queuedOffline = false,
  });

  final List<AssertedFact> providerRecorded;
  final List<AssertedFact> addedByYou;
  final bool submitting;
  final String? actionError;
  final bool queuedOffline;

  MedicalInfoState copyWith({
    List<AssertedFact>? providerRecorded,
    List<AssertedFact>? addedByYou,
    bool? submitting,
    String? actionError,
    bool clearActionError = false,
    bool? queuedOffline,
  }) {
    return MedicalInfoState(
      providerRecorded: providerRecorded ?? this.providerRecorded,
      addedByYou: addedByYou ?? this.addedByYou,
      submitting: submitting ?? this.submitting,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
      queuedOffline: queuedOffline ?? false,
    );
  }
}

/// Drives the medical-info surface (UI-SPEC §6, PAT-02/PAT-05): loads the
/// caller's two-layer medical info via [MedicalInfoRepository] and exposes
/// [addFact]/[updateFact]/[deleteFact], each calling the …0051 write RPCs and
/// refreshing on success. Writes are outbox-eligible (D3-34) when [isOnline] is
/// false — the DB still enforces asserter='patient' (PAT-05) on replay, never a
/// queued payload.
@riverpod
class MedicalInfoNotifier extends _$MedicalInfoNotifier {
  @override
  Future<MedicalInfoState> build() async {
    final read = await ref.watch(medicalInfoRepositoryProvider).loadMedicalInfo();
    return MedicalInfoState(
      providerRecorded: read.providerRecorded,
      addedByYou: read.addedByYou,
    );
  }

  Future<void> _refresh() async {
    final read = await ref.read(medicalInfoRepositoryProvider).loadMedicalInfo();
    if (!ref.mounted) return;
    state = AsyncData(MedicalInfoState(
      providerRecorded: read.providerRecorded,
      addedByYou: read.addedByYou,
    ));
  }

  /// Adds an asserter='patient' fact (a coded catalog pick OR the "other / not
  /// listed" free-note). [isOnline] false enqueues via
  /// [OutboxEligibleOp.medicalInfoEdit] instead of calling the server directly.
  Future<void> addFact({
    required AssertedFactKind kind,
    String? codeSystem,
    String? codeCode,
    String? codeDisplay,
    ClinicalStatus? clinicalStatus,
    String? note,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      await _enqueueOffline('api_add_my_asserted_fact', {
        'p_kind': MedicalInfoRepository.kindWire(kind),
        'p_code_system': codeSystem,
        'p_code_code': codeCode,
        'p_code_display': codeDisplay,
        'p_clinical_status': clinicalStatus == null
            ? null
            : AssertedFact.clinicalStatusToWire(clinicalStatus),
        'p_note': note,
      }, current: current, errorMessage: errorMessage);
      return;
    }

    try {
      await ref.read(medicalInfoRepositoryProvider).addFact(
            kind: kind,
            codeSystem: codeSystem,
            codeCode: codeCode,
            codeDisplay: codeDisplay,
            clinicalStatus: clinicalStatus,
            note: note,
            errorMessage: errorMessage,
          );
      await _refresh();
    } on MedicalInfoException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  /// Updates the caller's OWN asserter='patient' fact.
  Future<void> updateFact({
    required AssertedFactKind kind,
    required String id,
    ClinicalStatus? clinicalStatus,
    String? note,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      await _enqueueOffline('api_update_my_asserted_fact', {
        'p_kind': MedicalInfoRepository.kindWire(kind),
        'p_id': id,
        'p_clinical_status': clinicalStatus == null
            ? null
            : AssertedFact.clinicalStatusToWire(clinicalStatus),
        'p_note': note,
      }, current: current, errorMessage: errorMessage);
      return;
    }

    try {
      await ref.read(medicalInfoRepositoryProvider).updateFact(
            kind: kind,
            id: id,
            clinicalStatus: clinicalStatus,
            note: note,
            errorMessage: errorMessage,
          );
      await _refresh();
    } on MedicalInfoException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  /// Deletes the caller's OWN asserter='patient' fact (a provider fact is never
  /// deletable — the server RAISEs not_authorized, PAT-05).
  Future<void> deleteFact({
    required AssertedFactKind kind,
    required String id,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      await _enqueueOffline('api_delete_my_asserted_fact', {
        'p_kind': MedicalInfoRepository.kindWire(kind),
        'p_id': id,
      }, current: current, errorMessage: errorMessage);
      return;
    }

    try {
      await ref.read(medicalInfoRepositoryProvider).deleteFact(
            kind: kind,
            id: id,
            errorMessage: errorMessage,
          );
      await _refresh();
    } on MedicalInfoException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  /// Queues an offline edit and settles the state: `queuedOffline` when the
  /// row is written, or a visible `actionError` when the write is refused for
  /// lack of a synced baseline ([OfflineBaselineMissingException]).
  Future<void> _enqueueOffline(
    String operation,
    Map<String, dynamic> payload, {
    required MedicalInfoState current,
    required String errorMessage,
  }) async {
    final identityState = await ref.read(patientIdentityProvider.future);
    try {
      await enqueuePatientWrite(
        ref,
        db: ref.read(outboxDatabaseProvider),
        op: OutboxEligibleOp.medicalInfoEdit,
        idempotencyKey: _generateIdempotencyKey(),
        operation: operation,
        payload: jsonEncode(payload),
        patientId: identityState.identity?.id ?? '',
        online: false,
      );
    } on OfflineBaselineMissingException {
      if (!ref.mounted) return;
      state = AsyncData(
          current.copyWith(submitting: false, actionError: errorMessage));
      return;
    }
    if (!ref.mounted) return;
    state = AsyncData(current.copyWith(submitting: false, queuedOffline: true));
  }

  static String _generateIdempotencyKey() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
