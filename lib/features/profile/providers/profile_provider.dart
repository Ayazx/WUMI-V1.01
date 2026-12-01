import 'dart:convert';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/outbox/base_version.dart';
import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../patient/providers/patient_identity_provider.dart';
import '../data/profile_repository.dart';
import '../domain/patient_profile.dart';

part 'profile_provider.g.dart';

/// The injectable [ProfileRepository] (PAT-02 / D3-13). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ProfileRepository profileRepository(Ref ref) =>
    ProfileRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the profile surface (UI-SPEC §5 hub + §7 edit).
///
/// [profile] is the loaded identity + tiered fields. [submitting] pulses true
/// during an emergency-contact save; [actionError] carries a localized write
/// failure; [queuedOffline] pulses true for exactly one state after a save was
/// enqueued to the outbox; [saved] pulses true for exactly one state after a
/// successful online save (drives the "Saved." confirmation).
class ProfileState {
  const ProfileState({
    required this.profile,
    this.submitting = false,
    this.actionError,
    this.queuedOffline = false,
    this.saved = false,
  });

  final PatientProfile profile;
  final bool submitting;
  final String? actionError;
  final bool queuedOffline;
  final bool saved;

  ProfileState copyWith({
    PatientProfile? profile,
    bool? submitting,
    String? actionError,
    bool clearActionError = false,
    bool? queuedOffline,
    bool? saved,
  }) {
    return ProfileState(
      profile: profile ?? this.profile,
      submitting: submitting ?? this.submitting,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
      // queuedOffline/saved are one-shot pulses: default back to false so a
      // rebuild does not re-fire the SnackBar (mirrors MedicalInfoState).
      queuedOffline: queuedOffline ?? false,
      saved: saved ?? false,
    );
  }
}

/// Drives the profile surface (UI-SPEC §5/§7, PAT-02): loads the caller's
/// profile via [ProfileRepository] and exposes [saveEmergencyContact] (the FREE
/// tier). The email/phone OTP change is driven from the change sheet directly
/// against the repository (a two-step verify), then a [refresh] reloads the hub.
@riverpod
class ProfileNotifier extends _$ProfileNotifier {
  @override
  Future<ProfileState> build() async {
    final profile = await ref.watch(profileRepositoryProvider).loadProfile();
    return ProfileState(profile: profile);
  }

  /// Reloads the profile after an OTP-verified email/phone change (so the hub +
  /// edit form reflect the new value).
  Future<void> refresh() async {
    final profile = await ref.read(profileRepositoryProvider).loadProfile();
    if (!ref.mounted) return;
    state = AsyncData(ProfileState(profile: profile));
  }

  /// FREE-tier save (D3-13): persists the emergency contact. [isOnline] false
  /// enqueues the same `patients` self-UPDATE via [OutboxEligibleOp.identityEdit]
  /// (the identity/profile-edit op) instead of calling the server directly — the
  /// RLS policy still scopes the replay to the caller's own row.
  Future<void> saveEmergencyContact({
    required String name,
    required String phone,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      try {
        await _enqueue(
          'api_update_emergency_contact',
          ProfileRepository.emergencyContactPayload(name: name, phone: phone),
          online: isOnline,
        );
      } on OfflineBaselineMissingException {
        if (!ref.mounted) return;
        state = AsyncData(
            current.copyWith(submitting: false, actionError: errorMessage));
        return;
      }
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(
        // Optimistically reflect the queued values in the loaded profile.
        profile: current.profile.copyWith(
          emergencyContactName: name.trim().isEmpty ? null : name.trim(),
          emergencyContactPhone: phone.trim().isEmpty ? null : phone.trim(),
        ),
        submitting: false,
        queuedOffline: true,
      ));
      return;
    }

    try {
      await ref.read(profileRepositoryProvider).updateEmergencyContact(
            name: name,
            phone: phone,
            errorMessage: errorMessage,
          );
      final profile = await ref.read(profileRepositoryProvider).loadProfile();
      if (!ref.mounted) return;
      state = AsyncData(ProfileState(profile: profile, saved: true));
    } on ProfileException catch (e) {
      if (!ref.mounted) return;
      state =
          AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  Future<void> _enqueue(
    String operation,
    Map<String, dynamic> payload, {
    required bool online,
  }) async {
    final identityState = await ref.read(patientIdentityProvider.future);
    await enqueuePatientWrite(
      ref,
      db: ref.read(outboxDatabaseProvider),
      op: OutboxEligibleOp.identityEdit,
      idempotencyKey: _generateIdempotencyKey(),
      operation: operation,
      payload: jsonEncode(payload),
      patientId: identityState.identity?.id ?? '',
      online: online,
    );
  }

  static String _generateIdempotencyKey() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
