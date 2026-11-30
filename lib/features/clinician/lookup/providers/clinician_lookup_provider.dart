import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/clinician_lookup_repository.dart';
import '../domain/patient_lookup_result.dart';

import '../../../../core/outbox/outbox_provider.dart';

part 'clinician_lookup_provider.g.dart';

/// The injectable [ClinicianLookupRepository] (ENC-01). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ClinicianLookupRepository clinicianLookupRepository(Ref ref) =>
    ClinicianLookupRepository(ref.watch(supabaseClientProvider));

/// The lookup surface's discrete states (UI-SPEC §2 P2 canonical states).
enum LookupStatus { idle, loading, found, notFound, error }

/// The immutable state of the patient-lookup surface (UI-SPEC §2).
///
/// [status] drives the result card / not-found / error rendering; [result] is the
/// identity-only projection when [status] is `found`; [errorMessage] carries a
/// localized failure; [submitting] pulses true during an OPEN (the treatment
/// bootstrap).
class ClinicianLookupState {
  const ClinicianLookupState({
    this.status = LookupStatus.idle,
    this.result,
    this.errorMessage,
    this.submitting = false,
  });

  final LookupStatus status;
  final PatientLookupResult? result;
  final String? errorMessage;
  final bool submitting;

  ClinicianLookupState copyWith({
    LookupStatus? status,
    PatientLookupResult? result,
    bool clearResult = false,
    String? errorMessage,
    bool clearError = false,
    bool? submitting,
  }) {
    return ClinicianLookupState(
      status: status ?? this.status,
      result: clearResult ? null : (result ?? this.result),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      submitting: submitting ?? this.submitting,
    );
  }
}

/// Drives the patient-lookup surface (UI-SPEC §2, ENC-01): resolves a CNIC or a
/// scanned card_token to an identity-only [PatientLookupResult], and OPENs the
/// record through the non-circular treatment bootstrap. There is NO outbox branch —
/// clinical lookups/opens are online-only (D4-32); the DB is the boundary.
@riverpod
class ClinicianLookupNotifier extends _$ClinicianLookupNotifier {
  @override
  ClinicianLookupState build() => const ClinicianLookupState();

  /// Resolves a raw-13 CNIC to an identity-only result.
  Future<void> lookupByCnic(String rawCnic, {required String errorMessage}) =>
      _lookup(() => ref
          .read(clinicianLookupRepositoryProvider)
          .lookupByCnic(rawCnic, errorMessage: errorMessage));

  /// Resolves a scanned QR card_token to an identity-only result.
  Future<void> lookupByCardToken(String cardToken, {required String errorMessage}) =>
      _lookup(() => ref
          .read(clinicianLookupRepositoryProvider)
          .lookupByCardToken(cardToken, errorMessage: errorMessage));

  Future<void> _lookup(Future<PatientLookupResult> Function() run) async {
    state = state.copyWith(
        status: LookupStatus.loading, clearResult: true, clearError: true);
    try {
      final r = await run();
      if (!ref.mounted) return;
      state = r.found
          ? state.copyWith(status: LookupStatus.found, result: r)
          : state.copyWith(status: LookupStatus.notFound, clearResult: true);
    } on ClinicianLookupException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(status: LookupStatus.error, errorMessage: e.message);
    }
  }

  /// OPENs the record via the treatment bootstrap once the clinician has picked a
  /// purpose-of-use (treatment / emergency / administrative). Returns the
  /// [TreatmentOpen] (encounter + correlation + record) on success so the caller can
  /// navigate to the record screen; throws [ClinicianLookupException] (carrying the
  /// localized [errorMessage]) on failure.
  ///
  /// DF-56 — deliver the result/exception to the caller DIRECTLY, never via
  /// post-await provider state. This notifier is autoDispose: a caller that OPENs
  /// without `watch`ing it (the worklist row — `_openRecord`) has NOTHING keeping
  /// the notifier alive, so Riverpod disposes it DURING the RPC's async gap. The
  /// old code then hit `if (!ref.mounted) return null` and silently DROPPED an
  /// already-committed, successful open into the generic error path (the record
  /// bootstrap ran server-side but the app showed "couldn't look up this patient").
  /// Now only the `state` mutation is mounted-guarded; the successful [TreatmentOpen]
  /// is returned — and a genuine failure rethrown — regardless of disposal, so the
  /// fix holds for every caller whether or not it watches this provider.
  Future<TreatmentOpen> open({
    required String patientId,
    String? organizationId,
    required String purpose,
    required String errorMessage,
  }) async {
    state = state.copyWith(submitting: true, clearError: true);
    try {
      final open = await ref.read(clinicianLookupRepositoryProvider).startTreatmentEncounter(
            patientId: patientId,
            organizationId: organizationId,
            purpose: purpose,
            errorMessage: errorMessage,
          );
      if (ref.mounted) state = state.copyWith(submitting: false);
      return open;
    } on ClinicianLookupException catch (e) {
      if (ref.mounted) state = state.copyWith(submitting: false, errorMessage: e.message);
      rethrow;
    }
  }

  /// Resets the surface to idle (e.g. clearing a result to look up someone else).
  void reset() => state = const ClinicianLookupState();
}

/// The register surface's outcomes (D4-07): `success` (a claimable patient was
/// created), `alreadyActive` (a duplicate CLAIMED CNIC → open existing, never
/// re-claim), `duplicateUnclaimed` (a duplicate UNCLAIMED CNIC → open existing),
/// or `error`.
enum RegisterOutcome { idle, submitting, success, alreadyActive, duplicateUnclaimed, error, pendingSync }

/// The immutable state of the register-new-patient surface (UI-SPEC §3).
class ClinicianRegisterState {
  const ClinicianRegisterState({
    this.outcome = RegisterOutcome.idle,
    this.result,
    this.errorMessage,
  });

  final RegisterOutcome outcome;

  /// The [RegisterResult] on `success` / `alreadyActive`.
  final RegisterResult? result;
  final String? errorMessage;

  bool get submitting => outcome == RegisterOutcome.submitting;
}

/// Drives the register-new-patient surface (UI-SPEC §3, ENC-01/D4-07): submits the
/// minimal capture through the explicit provider-registration RPC and routes the
/// outcome — a duplicate CLAIMED CNIC to `alreadyActive` (open existing), a
/// duplicate UNCLAIMED CNIC to `duplicateUnclaimed` (open existing). P-12 offline:
/// on connectivity failure, durable encrypted `patientRegister` enqueue + `pendingSync`; never confirmed until server.
@riverpod
class ClinicianRegisterNotifier extends _$ClinicianRegisterNotifier {
  String? _draftRequestId;

  @override
  ClinicianRegisterState build() => const ClinicianRegisterState();

  Future<void> register({
    required String cnic,
    required String givenName,
    required String familyName,
    required DateTime birthDate,
    required String gender,
    required String phone,
    String? email,
    required String errorMessage,
    String? cnicMatchesExistingRecordMessage,
  }) async {
    state = const ClinicianRegisterState(outcome: RegisterOutcome.submitting);
    final requestId = _draftRequestId ??= _uuidV4(); // stable client key across retries
    try {
      final r = await ref.read(clinicianLookupRepositoryProvider).registerPatient(
            cnic: cnic,
            givenName: givenName,
            familyName: familyName,
            birthDate: birthDate,
            gender: gender,
            phone: phone,
            email: email,
            errorMessage: errorMessage,
            cnicMatchesExistingRecordMessage: cnicMatchesExistingRecordMessage,
            requestId: requestId, // P-12 request idempotency; same key on retry
          );
      if (!ref.mounted) return;
      _draftRequestId = null;
      state = ClinicianRegisterState(
        outcome: r.status == RegisterStatus.alreadyActive
            ? RegisterOutcome.alreadyActive
            : RegisterOutcome.success,
        result: r,
      );
    } on ClinicianLookupException catch (e) {
      if (!ref.mounted) return;
      if (e.isCnicMatchesExistingRecord) {
        _draftRequestId = null;
        state = const ClinicianRegisterState(outcome: RegisterOutcome.duplicateUnclaimed); // server-authoritative; no merge
      } else if (e.isOffline) {
        // P-12 offline: durable encrypted enqueue with ORIGINAL key; Pending sync, NOT confirmed.
        await ref.read(clinicianLookupRepositoryProvider).registerPatientOffline(
              ref.read(outboxDatabaseProvider),
              cnic: cnic, givenName: givenName, familyName: familyName, birthDate: birthDate,
              gender: gender, phone: phone, email: email, requestId: requestId,
            );
        if (!ref.mounted) return;
        _draftRequestId = null;
        state = const ClinicianRegisterState(outcome: RegisterOutcome.pendingSync);
      } else {
        // not_authorized / not_authenticated / invalid_cnic / idempotency_conflict / server error: accurate, no silent loss.
        state = ClinicianRegisterState(outcome: RegisterOutcome.error, errorMessage: e.message);
      }
    }
  }

  void reset() {
    _draftRequestId = null;
    state = const ClinicianRegisterState();
  }

  static String _uuidV4() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-${hex(6)}${hex(7)}-${hex(8)}${hex(9)}-${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
  }
}
