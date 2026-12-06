import 'w13_rpc.dart';

/// The frozen `next_step` values (WAVE13-CONTRACTS.md §3.1). Web and Flutter
/// render from the server's value and never compute it locally.
const List<String> kOnboardingNextSteps = <String>[
  'answer_entry_question',
  'find_record',
  'confirm_match',
  'claim_with_code',
  'claim_with_otp',
  'claim_in_person_pending',
  'choose_path',
  'minimum_identity',
  'intake',
  'deferred_waiting_for_visit',
  'done',
];

/// URL step under `/patient/welcome/` for each `next_step` (same slugs as the
/// web's `/patient/welcome/<slug>`). `lost` is reached from `confirm` only.
const Map<String, String> kWelcomeSlugByStep = <String, String>{
  'answer_entry_question': 'question',
  'find_record': 'find',
  'confirm_match': 'confirm',
  'claim_with_code': 'code',
  'claim_with_otp': 'otp',
  'claim_in_person_pending': 'desk',
  'choose_path': 'setup',
  'minimum_identity': 'identity',
  'intake': 'intake',
  'deferred_waiting_for_visit': 'waiting',
};

/// Reasons accepted instead of an ID document (`p_no_identifier_reason`).
const List<String> kNoIdReasons = <String>[
  'not_issued_yet',
  'child_without_bform',
  'lost_or_expired',
  'will_show_at_visit',
];

/// The masked view of a found record: never the full CNIC (H-1).
class MaskedRecord {
  const MaskedRecord({this.initials, this.birthYear, this.maskedIdentifier});

  factory MaskedRecord.fromJson(Map<String, dynamic>? json) => MaskedRecord(
        initials: json?['initials'] as String?,
        birthYear: (json?['birth_year'] as num?)?.toInt(),
        maskedIdentifier: json?['masked_identifier'] as String?,
      );

  final String? initials;
  final int? birthYear;
  final String? maskedIdentifier;
}

/// `api_get_my_onboarding_state()`.
class OnboardingState {
  const OnboardingState({
    required this.nextStep,
    required this.version,
    this.status,
    this.entryAnswer,
    this.path,
    this.hasPatientRow = false,
    this.hasMinimumIdentity = false,
    this.intakeStatus,
    this.pendingAssistKind,
    this.candidatePatientId,
    this.candidateMasked = const MaskedRecord(),
  });

  factory OnboardingState.fromJson(Map<String, dynamic> json) {
    final assist = w13Map(json['pending_claim_assist']);
    final candidate = w13Map(json['candidate']);
    final step = json['next_step'] as String?;
    return OnboardingState(
      // An unknown value from a newer server is treated as "nothing to do".
      nextStep: kOnboardingNextSteps.contains(step) ? step! : 'done',
      version: (json['version'] as num?)?.toInt() ?? 1,
      status: json['status'] as String?,
      entryAnswer: json['entry_answer'] as String?,
      path: json['path'] as String?,
      hasPatientRow: json['has_patient_row'] == true,
      hasMinimumIdentity: json['has_minimum_identity'] == true,
      intakeStatus: json['intake_status'] as String?,
      pendingAssistKind: assist?['kind'] as String?,
      candidatePatientId: candidate?['patient_id'] as String?,
      candidateMasked: MaskedRecord.fromJson(w13Map(candidate?['masked'])),
    );
  }

  final String nextStep;
  final int version;
  final String? status;
  final String? entryAnswer;
  final String? path;
  final bool hasPatientRow;
  final bool hasMinimumIdentity;
  final String? intakeStatus;
  final String? pendingAssistKind;
  final String? candidatePatientId;
  final MaskedRecord candidateMasked;

  bool get isDone => nextStep == 'done';

  /// The welcome slug for [nextStep]; null when onboarding is finished.
  String? get slug => kWelcomeSlugByStep[nextStep];

  /// The home-card progress (same percentages as the web card).
  int get percent => switch (nextStep) {
        'answer_entry_question' => 0,
        'find_record' || 'choose_path' => 25,
        'minimum_identity' => 40,
        'confirm_match' || 'deferred_waiting_for_visit' => 50,
        'claim_with_code' || 'intake' => 60,
        'claim_with_otp' || 'claim_in_person_pending' => 75,
        _ => 100,
      };
}

/// Outcome of a claim attempt with a clinic code or a one-time code.
enum ClaimOutcome { linked, wrongCode, locked, cannotLink }

/// Thin wrapper over the Track 1 RPCs (migration 261) plus the existing
/// `api_claim_with_code` / `api_save_patient_identity` / `api_complete_claim_info`
/// the web welcome flow also calls. No business rules live here: the server
/// decides `next_step`, matches and links.
class OnboardingRepository {
  OnboardingRepository(this._call);

  final RpcCaller _call;

  Future<OnboardingState> getState() async => OnboardingState.fromJson(
        await w13Rpc(_call, 'api_get_my_onboarding_state'),
      );

  Future<OnboardingState> setAnswer(
    String answer, {
    required int baseVersion,
    required String requestId,
  }) async =>
      OnboardingState.fromJson(await w13Rpc(_call, 'api_set_onboarding_answer', {
        'p_entry_answer': answer,
        'p_base_version': baseVersion,
        'p_request_id': requestId,
      }));

  Future<OnboardingState> choosePath(
    String path, {
    required int baseVersion,
    required String requestId,
    String? noIdentifierReason,
  }) async =>
      OnboardingState.fromJson(await w13Rpc(_call, 'api_choose_onboarding_path', {
        'p_path': path,
        'p_base_version': baseVersion,
        'p_request_id': requestId,
        // Omitted when null so the frozen three-argument form is used.
        if (noIdentifierReason != null) 'p_no_identifier_reason': noIdentifierReason,
      }));

  /// `api_find_clinic_record`: true on a match. "Not found", "already claimed"
  /// and "rate limited" all come back as false, by design (H-1).
  Future<bool> findRecord(String identifierDigits, {required String requestId}) async {
    final result = await w13Rpc(_call, 'api_find_clinic_record', {
      'p_identifier': identifierDigits,
      'p_request_id': requestId,
    });
    return result['result'] == 'match';
  }

  Future<void> markNotMe(String patientId, {required String requestId}) =>
      w13Rpc(_call, 'api_mark_record_not_me', {
        'p_patient_id': patientId,
        'p_request_id': requestId,
      });

  /// The existing walk-in code claim (`…0042`), unchanged. Its wrong-code and
  /// lock answers are returned values, not raises.
  Future<ClaimOutcome> claimWithCode(String patientId, String code) async {
    try {
      final result = await w13Rpc(_call, 'api_claim_with_code', {
        'p_patient_id': patientId,
        'p_code': code,
        'p_pending_consent': null,
      });
      return switch (result['status']) {
        'claimed' || 'already_linked' => ClaimOutcome.linked,
        'admin_review' => ClaimOutcome.locked,
        _ => ClaimOutcome.wrongCode,
      };
    } on W13Failure catch (e) {
      if (e.offline) rethrow;
      // already_claimed and the rest: only "it can't be linked online" is said.
      return ClaimOutcome.cannotLink;
    }
  }

  /// True when a code was sent; false means "use reception" (the OTP path is
  /// off until a sender and verified phones exist).
  Future<bool> requestOtp(String patientId, {required String requestId}) async {
    final result = await w13Rpc(_call, 'api_request_claim_otp', {
      'p_patient_id': patientId,
      'p_request_id': requestId,
    });
    return result['result'] == 'sent';
  }

  Future<ClaimOutcome> claimWithOtp(
    String patientId,
    String code, {
    required String requestId,
  }) async {
    final result = await w13Rpc(_call, 'api_claim_with_otp', {
      'p_patient_id': patientId,
      'p_code': code,
      'p_request_id': requestId,
    });
    if (result['linked'] == true) return ClaimOutcome.linked;
    return result['status'] == 'locked_admin_review'
        ? ClaimOutcome.locked
        : ClaimOutcome.wrongCode;
  }

  Future<void> requestInPersonClaim(String patientId, {required String requestId}) =>
      w13Rpc(_call, 'api_request_in_person_claim', {
        'p_patient_id': patientId,
        'p_request_id': requestId,
      });

  /// Minimum identity (same three calls, in the same order, as the web's
  /// `saveMinimumIdentity`): create the patient row, store the phone, then
  /// choose the path with the "no ID yet" reason when there is no document.
  Future<OnboardingState> saveMinimumIdentity({
    required String givenName,
    required String familyName,
    required DateTime birthDate,
    required String gender,
    required String phone,
    required String? idType,
    required String? idValue,
    required String? noIdReason,
    required String path,
    required int baseVersion,
    required String requestId,
  }) async {
    final patientId = await w13RpcRaw(_call, 'api_save_patient_identity', {
      'p_identifier_type': idType,
      'p_cnic': idType == 'cnic' ? idValue : null,
      'p_bform': idType == 'bform' ? idValue : null,
      'p_passport': idType == 'passport' ? idValue : null,
      'p_given_name': givenName,
      'p_family_name': familyName,
      'p_gender': gender,
      'p_birth_date': _wireDate(birthDate),
    });
    await w13Rpc(_call, 'api_complete_claim_info', {
      'p_patient_id': patientId,
      'p_email': null,
      'p_birth_date': null,
      'p_gender': null,
      'p_phone': phone,
    });
    return choosePath(
      path,
      baseVersion: baseVersion,
      requestId: requestId,
      noIdentifierReason: idType == null ? noIdReason : null,
    );
  }
}

/// `YYYY-MM-DD` from digits, never through a locale-sensitive formatter.
String _wireDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// CNIC or B-form: 13 digits, dashes and spaces allowed. Returns digits or null.
String? normalizeIdentifier(String raw) {
  final text = raw.trim();
  if (!RegExp(r'^[\d\s-]+$').hasMatch(text)) return null;
  final digits = text.replaceAll(RegExp(r'\D'), '');
  return digits.length == 13 ? digits : null;
}
