import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';

part 'phone_verify_provider.g.dart';

/// The state of the AUTH-08 phone add+verify flow (UI-SPEC 3.3 / D-51).
enum PhoneVerifyStep {
  /// Entering the phone number.
  enterPhone,

  /// Code sent (kDebugMode / test-OTP) — entering the 6-digit code.
  enterCode,

  /// Number verified.
  verified,
}

/// Drives the phone add+verify integration point (AUTH-08, D-51).
///
/// PRODUCTION GATE (D-29 / DF-13): real SMS delivery needs a gateway the founder
/// has not yet provisioned. In [kReleaseMode], [sendCode] throws a [StateError]
/// (and the UI disables Send + shows the honest "coming soon" InfoBanner — this
/// is a built-then-STOPPED integration point, NOT a fake-success stub,
/// ENGINEERING.md §2.1). In kDebugMode it uses Supabase **fixed test-OTP** numbers
/// (`[auth.sms.test_otp]` in config.toml, D-56) so the flow is fully exercisable
/// locally with no gateway and no SMS sent.
@riverpod
class PhoneVerify extends _$PhoneVerify {
  @override
  PhoneVerifyStep build() => PhoneVerifyStep.enterPhone;

  /// Sends the verification code to [normalizedPhone] (E.164, e.g. +923001234567).
  ///
  /// kReleaseMode: throws [StateError] — the gateway is not configured (DF-13).
  /// kDebugMode: calls `updateUser(phone:)` which triggers a phone-change OTP;
  /// against a `[auth.sms.test_otp]` number GoTrue accepts the fixed code with
  /// NO SMS sent. Advances to [PhoneVerifyStep.enterCode] on success.
  Future<void> sendCode(String normalizedPhone) async {
    if (kReleaseMode) {
      // Hard stop in production — there is no SMS gateway yet (D-29 / DF-13).
      // The UI already disables Send + shows the coming-soon notice; this guards
      // the path even if a caller bypasses the disabled button.
      throw StateError('SMS gateway not configured — see DF-13');
    }
    final supabase = ref.read(supabaseClientProvider);
    await supabase.auth.updateUser(UserAttributes(phone: normalizedPhone));
    state = PhoneVerifyStep.enterCode;
  }

  /// Verifies the [code] for [normalizedPhone] (type `phoneChange` — confirming a
  /// newly-added number). On success the number is a VERIFIED field (D-51) and
  /// the flow advances to [PhoneVerifyStep.verified].
  Future<void> verifyCode(String normalizedPhone, String code) async {
    if (kReleaseMode) {
      throw StateError('SMS gateway not configured — see DF-13');
    }
    final supabase = ref.read(supabaseClientProvider);
    await supabase.auth.verifyOTP(
      phone: normalizedPhone,
      token: code,
      type: OtpType.phoneChange,
    );
    state = PhoneVerifyStep.verified;
  }

  /// Return to the phone-entry step (e.g. to correct a typo'd number).
  void reset() => state = PhoneVerifyStep.enterPhone;
}
