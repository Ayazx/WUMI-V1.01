import 'dart:convert';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/outbox/base_version.dart';
import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../data/patient_repository.dart';
import '../domain/patient_identity.dart';

part 'patient_identity_provider.g.dart';

/// The injectable [PatientRepository] (AUTH-05). keepAlive — identity is
/// account-global, mirrors [mfaRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
PatientRepository patientRepository(Ref ref) =>
    PatientRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the identity-capture screen (Plan 05 §A1).
///
/// [identity] is the caller's current identity (`null` = no identity saved
/// yet — the D2-21 soft-prompt / §A2 empty-state case). [cnicMatchesExisting]
/// is set (non-null) when the last [PatientIdentityNotifier.saveIdentity] call
/// hit the Review-M duplicate-CNIC signal — the screen reads this to show the
/// "is this your record?" affordance routing toward the Plan-09 A4c probe.
/// [saveSuccess] pulses `true` for exactly one build after a successful save
/// (the screen's "Identity saved." confirmation) and is cleared by the next
/// state transition.
class PatientIdentityState {
  const PatientIdentityState({
    this.identity,
    this.saving = false,
    this.saveError,
    this.cnicMatchesExisting = false,
    this.saveSuccess = false,
    this.queuedOffline = false,
  });

  final PatientIdentity? identity;
  final bool saving;
  final String? saveError;
  final bool cnicMatchesExisting;
  final bool saveSuccess;

  /// True for exactly one state after `saveIdentity` enqueued the write to the
  /// Plan-07 outbox instead of calling the server directly (offline case,
  /// D2-25) — the screen shows the "you're offline, this will sync" banner
  /// instead of the immediate "Identity saved." success text.
  final bool queuedOffline;

  PatientIdentityState copyWith({
    PatientIdentity? identity,
    bool? saving,
    String? saveError,
    bool clearSaveError = false,
    bool? cnicMatchesExisting,
    bool? saveSuccess,
    bool? queuedOffline,
  }) {
    return PatientIdentityState(
      identity: identity ?? this.identity,
      saving: saving ?? this.saving,
      saveError: clearSaveError ? null : (saveError ?? this.saveError),
      cnicMatchesExisting: cnicMatchesExisting ?? false,
      saveSuccess: saveSuccess ?? false,
      queuedOffline: queuedOffline ?? false,
    );
  }
}

/// Drives the identity-capture screen (Plan 05 §A1): loads the caller's
/// current identity and exposes [saveIdentity], which calls
/// `api_save_patient_identity` via [PatientRepository] and, on the
/// [cnicMatchesExisting] signal, surfaces the claim-probe routing state
/// instead of a generic error.
@riverpod
class PatientIdentityNotifier extends _$PatientIdentityNotifier {
  @override
  Future<PatientIdentityState> build() async {
    final identity = await ref.watch(patientRepositoryProvider).getMyIdentity();
    // Capture the authoritative patients.updated_at token while online, so a
    // write queued later while offline carries a real baseline (MILESTONE 003).
    await capturePatientBaseVersion(
      ref,
      online: true,
      patientId: identity?.id ?? '',
    );
    return PatientIdentityState(identity: identity);
  }

  /// Saves the entered identity. On success, refreshes [identity] and pulses
  /// [PatientIdentityState.saveSuccess]. On the Review-M duplicate-CNIC signal,
  /// sets [PatientIdentityState.cnicMatchesExisting] (routes toward the A4c
  /// probe) instead of a generic error. On any other server failure, sets
  /// [PatientIdentityState.saveError].
  ///
  /// [isOnline] callers pass connectivity state (D2-25): when `false`, the
  /// write is enqueued to the Plan-07 outbox (`OutboxEligibleOp.identityEdit`)
  /// with a fresh `idempotencyKey` instead of calling the server directly, and
  /// [PatientIdentityState.queuedOffline] is set so the screen shows the
  /// offline/queued banner rather than an immediate success state.
  Future<void> saveIdentity({
    String? identifierType,
    String? cnic,
    String? bform,
    String? passport,
    String? givenName,
    String? familyName,
    String? gender,
    DateTime? birthDate,
    required String errorMessage,
    required String cnicMatchesExistingRecordMessage,
    bool isOnline = true,
  }) async {
    final current = state.value;
    if (current == null) return;

    state = AsyncData(
      current.copyWith(saving: true, clearSaveError: true),
    );

    if (!isOnline) {
      // D2-25 — identity edits are outbox-eligible. Enqueue instead of calling
      // the server directly; the outbox replay drains it once connectivity
      // returns, using the SAME idempotent RPC (safe to replay).
      final payload = jsonEncode({
        'p_identifier_type': identifierType,
        'p_cnic': cnic,
        'p_bform': bform,
        'p_passport': passport,
        'p_given_name': givenName,
        'p_family_name': familyName,
        'p_gender': gender,
        'p_birth_date': birthDate?.toIso8601String().split('T').first,
      });
      try {
        await enqueuePatientWrite(
              ref,
              db: ref.read(outboxDatabaseProvider),
              op: OutboxEligibleOp.identityEdit,
              idempotencyKey: _generateIdempotencyKey(),
              operation: 'api_save_patient_identity',
              payload: payload,
              patientId: current.identity?.id ?? '',
              online: isOnline,
            );
      } on OfflineBaselineMissingException {
        if (!ref.mounted) return;
        state = AsyncData(
          current.copyWith(saving: false, saveError: errorMessage),
        );
        return;
      }
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(saving: false, queuedOffline: true),
      );
      return;
    }

    try {
      await ref.read(patientRepositoryProvider).saveIdentity(
            identifierType: identifierType,
            cnic: cnic,
            bform: bform,
            passport: passport,
            givenName: givenName,
            familyName: familyName,
            gender: gender,
            birthDate: birthDate,
            errorMessage: errorMessage,
            cnicMatchesExistingRecordMessage: cnicMatchesExistingRecordMessage,
          );
      final refreshed = await ref.read(patientRepositoryProvider).getMyIdentity();
      await capturePatientBaseVersion(
        ref,
        online: true,
        patientId: refreshed?.id ?? '',
      );
      if (!ref.mounted) return;
      state = AsyncData(
        PatientIdentityState(identity: refreshed, saveSuccess: true),
      );
    } on PatientIdentityException catch (e) {
      if (!ref.mounted) return;
      if (e.isCnicMatchesExistingRecord) {
        state = AsyncData(
          current.copyWith(saving: false, cnicMatchesExisting: true),
        );
      } else {
        state = AsyncData(
          current.copyWith(saving: false, saveError: e.message),
        );
      }
    }
  }

  /// Regenerates the caller's own card_token (Plan 06 §A2, D2-04) — the old
  /// token stops resolving once this returns. Refreshes [identity] with the
  /// new token on success so the health-card screen's QR updates in place.
  Future<void> regenerateCard({required String errorMessage}) async {
    final current = state.value;
    if (current == null) return;

    state = AsyncData(current.copyWith(saving: true, clearSaveError: true));
    try {
      final newToken = await ref
          .read(patientRepositoryProvider)
          .regenerateCardToken(errorMessage: errorMessage);
      final existing = current.identity;
      if (!ref.mounted) return;
      // clearSaveError — `current` was captured BEFORE the saving:true update,
      // so without this a saveError left by a PRIOR failed attempt would leak
      // into this SUCCESS state and the screen would toast the stale error
      // instead of the success message (WR-02, 02-REVIEW.md).
      state = AsyncData(
        current.copyWith(
          saving: false,
          identity: existing?.copyWith(cardToken: newToken),
          clearSaveError: true,
        ),
      );
    } on PatientIdentityException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(saving: false, saveError: e.message));
    }
  }

  static String _generateIdempotencyKey() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
