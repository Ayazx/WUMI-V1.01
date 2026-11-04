import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/step_up_gate.dart';

// AUTH-07 (D-39/D-50/D-52) — StepUpGate.check() is a PURE assurance-level gate.
// Plan 01-09 completes it: all 5 branches now have active assertions (0 skips),
// including the biometricRequired case the Wave-0 skeleton had stubbed out.
//
// The gate reads the `aal` claim from the session's access-token JWT (GoTrue
// mints aal2 after a successful MFA verify — Flutter cannot fake it, T-01-37) and
// combines it with the verified-factor list. Pure ⇒ unit-testable with no live
// backend: we hand it JWT-backed fake sessions + real Factor fixtures.

/// A minimal [Session] stand-in exposing only the [accessToken] the gate reads.
class _FakeSession extends Fake implements Session {
  _FakeSession(this.accessToken);
  @override
  final String accessToken;
}

/// Builds an unsigned JWT (header.payload.signature) whose payload carries [aal].
/// The gate never verifies the signature (GoTrue already signed it; the value is
/// used only for cosmetic routing), so a dummy signature segment is fine.
String _jwtWithAal(String aal) {
  String seg(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final header = seg({'alg': 'HS256', 'typ': 'JWT'});
  final payload = seg({'sub': 'user-123', 'aal': aal});
  return '$header.$payload.sig';
}

/// A verified TOTP [Factor] fixture (the only field combination the gate's
/// `factors.isNotEmpty` check cares about).
Factor _verifiedTotpFactor() => Factor(
      id: 'factor-1',
      friendlyName: 'Authenticator',
      factorType: FactorType.totp,
      status: FactorStatus.verified,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('StepUpGate.check (AUTH-07 / D-39/D-50/D-52)', () {
    final aal1Session = _FakeSession(_jwtWithAal('aal1'));
    final aal2Session = _FakeSession(_jwtWithAal('aal2'));

    test('(1) null session → mfaRequired (nothing assured yet)', () {
      final result = StepUpGate.check(null, const []);
      expect(result, equals(StepUpResult.mfaRequired));
    });

    test('(2) aal2 session → allowed (MFA satisfied this session)', () {
      final result = StepUpGate.check(aal2Session, const []);
      expect(result, equals(StepUpResult.allowed));
    });

    test('(3) aal1 session + a verified factor → mfaRequired (challenge owed)',
        () {
      final result = StepUpGate.check(aal1Session, [_verifiedTotpFactor()]);
      expect(result, equals(StepUpResult.mfaRequired));
    });

    test(
        '(4) aal1 session, no factors, biometric available → biometricRequired',
        () {
      // This branch was stubbed/skipped in the Wave-0 skeleton (Plan 08); it is
      // GREEN now (Plan 09 — the biometric step-up is live).
      final result = StepUpGate.check(
        aal1Session,
        const [],
        biometricAvailable: true,
      );
      expect(result, equals(StepUpResult.biometricRequired));
    });

    test('(5) aal1 session, no factors, no biometric → allowed', () {
      // Nothing is owed: no factor to challenge, no biometric step-up available.
      final result = StepUpGate.check(aal1Session, const []);
      expect(result, equals(StepUpResult.allowed));
    });
  });
}
