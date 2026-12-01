import 'dart:convert';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/outbox/base_version.dart';
import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../patient/providers/patient_identity_provider.dart';
import '../data/consent_repository.dart';
import '../domain/consent_grant.dart';

part 'consent_list_provider.g.dart';

/// The injectable [ConsentRepository] (CONSENT-01/02). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ConsentRepository consentRepository(Ref ref) =>
    ConsentRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the consent grant/revoke list (Plan 06 §A3).
///
/// [grants] is the full list from `api_list_my_consents`; [actionError] is a
/// generic inline failure for a grant/revoke/approve/deny call; [queuedOffline]
/// pulses `true` for exactly one state after a grant/revoke was enqueued to the
/// outbox instead of calling the server directly (D2-25 offline case).
class ConsentListState {
  const ConsentListState({
    this.grants = const [],
    this.submitting = false,
    this.actionError,
    this.queuedOffline = false,
  });

  final List<ConsentGrant> grants;
  final bool submitting;
  final String? actionError;
  final bool queuedOffline;

  List<ConsentGrant> get pending => grants
      .where((g) => g.effectiveStatus == ConsentStatus.pending)
      .toList(growable: false);

  List<ConsentGrant> get active => grants
      .where((g) => g.effectiveStatus == ConsentStatus.active)
      .toList(growable: false);

  List<ConsentGrant> get revokedOrExpired => grants
      .where((g) => g.effectiveStatus == ConsentStatus.revoked)
      .toList(growable: false);

  ConsentListState copyWith({
    List<ConsentGrant>? grants,
    bool? submitting,
    String? actionError,
    bool clearActionError = false,
    bool? queuedOffline,
  }) {
    return ConsentListState(
      grants: grants ?? this.grants,
      submitting: submitting ?? this.submitting,
      actionError:
          clearActionError ? null : (actionError ?? this.actionError),
      queuedOffline: queuedOffline ?? false,
    );
  }
}

/// Drives the consent grant/revoke list (Plan 06 §A3): loads the caller's
/// consents and exposes [grant]/[revoke]/[approveRequest]/[denyRequest], each
/// calling the Plan-03 RPCs via [ConsentRepository] and refreshing [grants] on
/// success. Grant/revoke are outbox-eligible (D2-25) when [isOnline] is false.
@riverpod
class ConsentListNotifier extends _$ConsentListNotifier {
  @override
  Future<ConsentListState> build() async {
    final grants = await ref.watch(consentRepositoryProvider).listMyConsents();
    return ConsentListState(grants: grants);
  }

  Future<void> _refresh() async {
    final grants = await ref.read(consentRepositoryProvider).listMyConsents();
    if (!ref.mounted) return;
    state = AsyncData(ConsentListState(grants: grants));
  }

  /// Loads the list if it is not already warm, and returns it.
  ///
  /// A consent WRITE must not depend on whether anything happened to be
  /// watching the list first. Both writes below used to open with
  /// `final current = state.value; if (current == null) return;` — a SILENT
  /// no-op that the caller could not distinguish from success, because both
  /// returned `void`. `scan_provider_badge_screen` then read `actionError`
  /// (null, since there was no state to carry one) and announced **"Access
  /// granted to `<the provider>`"** for a consent that was never written.
  ///
  /// The technique is not new here — this file already awaits
  /// `patientIdentityProvider.future` for exactly this reason, and says so:
  /// *"so a not-yet-resolved identity load does not silently no-op the grant"*.
  /// It simply was never applied to the notifier's OWN state (M-006).
  Future<ConsentListState?> _loaded() async {
    final warm = state.value;
    if (warm != null) return warm;
    try {
      await future;
    } catch (_) {
      // A failed load is a real "cannot proceed" — reported, never silent.
      return null;
    }
    if (!ref.mounted) return null;
    return state.value;
  }

  /// Grants access to a provider/facility (the A3 grant-flow bottom-sheet's
  /// terminal action). [isOnline] false enqueues via
  /// [OutboxEligibleOp.consentGrant] instead of calling the server directly.
  ///
  /// Returns **false** when the grant could not be attempted at all, so a
  /// caller never reports success for a write that did not happen. A server
  /// refusal is NOT this case: that surfaces through `actionError` as before.
  Future<bool> grant({
    required ConsentGranteeType granteeType,
    String? granteeUserId,
    String? granteeFacilityId,
    required ConsentScope scope,
    ConsentCategory? category,
    DateTime? expiresAt,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = await _loaded();
    if (current == null) return false;

    // Await (not just `.read().value`) so a not-yet-resolved identity load
    // (e.g. a fresh app start where nothing has watched the provider yet)
    // does not silently no-op the grant — the future always resolves once
    // the caller's identity is fetched.
    final identityState =
        await ref.read(patientIdentityProvider.future);
    final patientId = identityState.identity?.id;
    if (patientId == null) return false;

    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      final payload = jsonEncode({
        'p_patient_id': patientId,
        'p_grantee_type': granteeType.name,
        'p_grantee_user_id': granteeUserId,
        'p_grantee_facility_id': granteeFacilityId,
        'p_scope': scope.name,
        'p_category': category?.name,
        'p_expires_at': expiresAt?.toIso8601String(),
      });
      try {
        await enqueuePatientWrite(
              ref,
              db: ref.read(outboxDatabaseProvider),
              op: OutboxEligibleOp.consentGrant,
              idempotencyKey: _generateIdempotencyKey(),
              operation: 'api_grant_consent',
              payload: payload,
              patientId: patientId,
              online: isOnline,
            );
      } on OfflineBaselineMissingException {
        // Refused, not queued: surface it the same way as a server refusal.
        if (!ref.mounted) return true;
        state = AsyncData(current.copyWith(submitting: false, actionError: errorMessage));
        return true;
      }
      if (!ref.mounted) return true;
      state = AsyncData(current.copyWith(submitting: false, queuedOffline: true));
      return true;
    }

    try {
      await ref.read(consentRepositoryProvider).grantConsent(
            patientId: patientId,
            granteeType: granteeType,
            granteeUserId: granteeUserId,
            granteeFacilityId: granteeFacilityId,
            scope: scope,
            category: category,
            expiresAt: expiresAt,
            errorMessage: errorMessage,
          );
      await _refresh();
      return true;
    } on ConsentException catch (e) {
      if (!ref.mounted) return true;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
      // The attempt HAPPENED and the reason is now in `actionError`, which the
      // callers already surface — this is a refusal, not a silent drop.
      return true;
    }
  }

  /// Revokes [consentId] immediately (CONSENT-02 — takes effect at the DB).
  ///
  /// Returns **false** when the revoke could not be attempted, for the same
  /// reason [grant] does: a caller must never report success for a write that
  /// did not happen.
  Future<bool> revoke({
    required String consentId,
    required String errorMessage,
    bool isOnline = true,
  }) async {
    final current = await _loaded();
    if (current == null) return false;

    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));

    if (!isOnline) {
      final payload = jsonEncode({'p_consent_id': consentId});
      final identityState = await ref.read(patientIdentityProvider.future);
      try {
        await enqueuePatientWrite(
              ref,
              db: ref.read(outboxDatabaseProvider),
              op: OutboxEligibleOp.consentRevoke,
              idempotencyKey: _generateIdempotencyKey(),
              operation: 'api_revoke_consent',
              payload: payload,
              patientId: identityState.identity?.id ?? '',
              online: isOnline,
            );
      } on OfflineBaselineMissingException {
        if (!ref.mounted) return true;
        state = AsyncData(current.copyWith(submitting: false, actionError: errorMessage));
        return true;
      }
      if (!ref.mounted) return true;
      state = AsyncData(current.copyWith(submitting: false, queuedOffline: true));
      return true;
    }

    try {
      await ref
          .read(consentRepositoryProvider)
          .revokeConsent(consentId: consentId, errorMessage: errorMessage);
      await _refresh();
      return true;
    } on ConsentException catch (e) {
      if (!ref.mounted) return true;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
      // Attempted, and refused for a stated reason -- not a silent drop.
      return true;
    }
  }

  /// Approves a pending provider-request row (D2-13, CR-03 fix). Calls
  /// `api_approve_consent_request(request.id)`, which flips the SAME
  /// 'proposed' row to 'active' server-side — no grantee id ever needs to be
  /// re-derived or re-supplied client-side, so the request's original
  /// grantee is always the one who ends up with access (never an orphan,
  /// untargeted duplicate row).
  Future<void> approveRequest({
    required ConsentGrant request,
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;

    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));
    try {
      await ref.read(consentRepositoryProvider).approveRequest(
            consentId: request.id,
            errorMessage: errorMessage,
          );
      await _refresh();
    } on ConsentException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  /// Denies a pending provider-request row (D2-13) — a revoke of the
  /// 'proposed' row; it never becomes active.
  Future<void> denyRequest({
    required String consentId,
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;

    state = AsyncData(current.copyWith(submitting: true, clearActionError: true));
    try {
      await ref
          .read(consentRepositoryProvider)
          .denyRequest(consentId: consentId, errorMessage: errorMessage);
      await _refresh();
    } on ConsentException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(submitting: false, actionError: e.message));
    }
  }

  static String _generateIdempotencyKey() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
