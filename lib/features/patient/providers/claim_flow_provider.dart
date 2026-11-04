import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/claim_repository.dart';
import '../domain/claim_match.dart';

part 'claim_flow_provider.g.dart';

/// The injectable [ClaimRepository] (AUTH-05/06, D2-05/§A4). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ClaimRepository claimRepository(Ref ref) =>
    ClaimRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the claim flow (A4b/A4c), driving the probe → code →
/// claim/complete state machine.
class ClaimFlowState {
  const ClaimFlowState({
    this.step = ClaimStep.probeEntry,
    this.busy = false,
    this.match,
    this.claimedPatientId,
    this.errorText,
    this.wrongCodeCount = 0,
    this.rateLimited = false,
    this.offline = false,
  });

  final ClaimStep step;
  final bool busy;

  /// The masked match from the last successful probe (A4c). Null before a probe / after
  /// "No, not mine".
  final ClaimMatch? match;

  /// Set once `api_claim_with_code` returns a `claimed`/`already_linked` status — the id the
  /// complete-info step writes against.
  final String? claimedPatientId;

  /// Inline error for the CURRENT step (wrong code, invalid claim, etc.).
  final String? errorText;

  /// How many wrong codes have been entered THIS session (drives the "try again" vs.
  /// admin-review UI copy before the server's own 2nd-attempt escalation lands).
  final int wrongCodeCount;

  /// True after the masked-probe rate limit was hit — the screen shows "please wait".
  final bool rateLimited;

  /// True after a claim-flow call failed due to connectivity (M6, online-only flow).
  final bool offline;

  ClaimFlowState copyWith({
    ClaimStep? step,
    bool? busy,
    ClaimMatch? match,
    bool clearMatch = false,
    String? claimedPatientId,
    String? errorText,
    bool clearError = false,
    int? wrongCodeCount,
    bool? rateLimited,
    bool? offline,
  }) {
    return ClaimFlowState(
      step: step ?? this.step,
      busy: busy ?? this.busy,
      match: clearMatch ? null : (match ?? this.match),
      claimedPatientId: claimedPatientId ?? this.claimedPatientId,
      errorText: clearError ? null : (errorText ?? this.errorText),
      wrongCodeCount: wrongCodeCount ?? this.wrongCodeCount,
      rateLimited: rateLimited ?? false,
      offline: offline ?? false,
    );
  }
}

/// Drives the A4b (`claim_redeem_screen.dart`) and A4c (`claim_probe_screen.dart`) claim
/// legs: probe → code entry → claim → complete-missing-info. The 2ND wrong code routes to
/// [ClaimStep.adminReview] — a terminal state with no further code field (T-02-40/41).
@riverpod
class ClaimFlowNotifier extends _$ClaimFlowNotifier {
  @override
  ClaimFlowState build() => const ClaimFlowState();

  /// A4c — probes a CNIC for an unclaimed match. On a match, advances to
  /// [ClaimStep.probeMatch]; on no match, surfaces [alreadyClaimedMessage] as the A4d branch
  /// (DF-29 — the caller cannot distinguish "no such record" from "already claimed" by design,
  /// so both render the SAME locked copy).
  Future<void> probe({
    required String cnic,
    required String errorMessage,
    required String rateLimitedMessage,
    required String offlineMessage,
    required String noMatchMessage,
  }) async {
    state = state.copyWith(busy: true, clearError: true, rateLimited: false, offline: false);
    try {
      final match = await ref.read(claimRepositoryProvider).probeUnclaimedRecord(
            cnic: cnic,
            errorMessage: errorMessage,
            rateLimitedMessage: rateLimitedMessage,
            offlineMessage: offlineMessage,
          );
      if (match == null) {
        state = state.copyWith(
          busy: false,
          step: ClaimStep.alreadyClaimed,
          errorText: noMatchMessage,
        );
        return;
      }
      state = state.copyWith(busy: false, step: ClaimStep.probeMatch, match: match);
    } on ClaimException catch (e) {
      state = state.copyWith(
        busy: false,
        errorText: e.message,
        rateLimited: e.rateLimited,
        offline: e.offline,
      );
    }
  }

  /// "Yes, this is me" — reveals the code-entry field (A4c).
  void confirmMatch() {
    state = state.copyWith(step: ClaimStep.codeEntry, clearError: true);
  }

  /// "No, not mine" — the match is declined; NO code path is offered (per §A4c contract), the
  /// flow simply resets to a fresh probe/signup continuation.
  void declineMatch() {
    state = state.copyWith(step: ClaimStep.probeEntry, clearMatch: true, clearError: true);
  }

  /// Submits [code] against [patientId] (A4b: entered directly; A4c: from the confirmed
  /// match). A correct code advances to [ClaimStep.completeInfo]; one wrong code shows an
  /// inline retry; the SECOND wrong code (server-escalated) routes to the audited
  /// [ClaimStep.adminReview] terminal — never a silent merge (T-02-40/41).
  Future<void> submitCode({
    required String patientId,
    required String code,
    required String invalidCodeMessage,
    required String adminReviewMessage,
    required String alreadyClaimedMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    state = state.copyWith(busy: true, clearError: true, offline: false);
    try {
      final status = await ref.read(claimRepositoryProvider).claimWithCode(
            patientId: patientId,
            code: code,
            invalidCodeMessage: invalidCodeMessage,
            adminReviewMessage: adminReviewMessage,
            alreadyClaimedMessage: alreadyClaimedMessage,
            errorMessage: errorMessage,
            offlineMessage: offlineMessage,
          );
      state = state.copyWith(
        busy: false,
        step: ClaimStep.completeInfo,
        claimedPatientId: patientId,
      );
      // status is 'claimed' or 'already_linked' — both mean the caller now owns the row.
      assert(status == 'claimed' || status == 'already_linked');
    } on ClaimException catch (e) {
      if (e.adminReview) {
        state = state.copyWith(
          busy: false,
          step: ClaimStep.adminReview,
          errorText: e.message,
        );
        return;
      }
      if (e.alreadyClaimed) {
        state = state.copyWith(
          busy: false,
          step: ClaimStep.alreadyClaimed,
          errorText: e.message,
        );
        return;
      }
      state = state.copyWith(
        busy: false,
        errorText: e.message,
        wrongCodeCount: state.wrongCodeCount + 1,
        offline: e.offline,
      );
    }
  }

  /// A4b/A4c completion step — writes the shared [CompleteMissingInfoValue] fields (+ email,
  /// handled separately via GoTrue's own `updateUser(email:)`, per the RPC header) against the
  /// just-claimed patient. Online-only (D2-25 does not scope claim completion into the
  /// outbox); an offline attempt surfaces [offlineMessage] rather than failing silently (M6).
  Future<void> completeInfo({
    String? email,
    DateTime? birthDate,
    String? gender,
    String? phone,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    final patientId = state.claimedPatientId;
    if (patientId == null) return;

    state = state.copyWith(busy: true, clearError: true, offline: false);
    try {
      await ref.read(claimRepositoryProvider).completeClaimInfo(
            patientId: patientId,
            email: email,
            birthDate: birthDate,
            gender: gender,
            phone: phone,
            errorMessage: errorMessage,
            offlineMessage: offlineMessage,
          );
      state = state.copyWith(busy: false, step: ClaimStep.done);
    } on ClaimException catch (e) {
      state = state.copyWith(busy: false, errorText: e.message, offline: e.offline);
    }
  }
}
