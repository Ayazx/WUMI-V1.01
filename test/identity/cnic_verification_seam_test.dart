// AUTH-09 CnicVerificationService seam — real assertions (Plan 02-02).
//
// ENGINEERING.md §2.1: "If a feature genuinely needs an external dependency ... STOP and tell the
// user ... never paper over it." NADRA "Nishan Pakistan" e-KYC credentials are not yet
// obtained (PROJECT.md "Active — but blocked on external access"), so the ONLY implementation
// that exists today is [UnverifiedCnicVerificationService], and it must NEVER return
// [CnicVerificationResult.verified] — that would be exactly the fake pass ENGINEERING.md forbids.

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/identity/cnic_verification_service.dart';
import 'package:wumi_health/features/patient/domain/cnic_value_object.dart';

void main() {
  group('CnicVerificationService seam (AUTH-09)', () {
    late CnicVerificationService service;

    setUp(() {
      service = const UnverifiedCnicVerificationService();
    });

    test('the default (no-credentials) implementation returns Unverified — NEVER a fake '
        '"verified" result', () async {
      final cnic = CnicValueObject('1234512345671');
      final result = await service.verify(cnic);
      expect(result, CnicVerificationResult.unverified);
      expect(result, isNot(CnicVerificationResult.verified));
    });

    test('callers can distinguish Unverified (no provider configured) from a real '
        'provider-declined verification (CnicVerificationResult.failed) once NADRA is wired — '
        'the enum already models both states distinctly', () {
      expect(CnicVerificationResult.values, contains(CnicVerificationResult.unverified));
      expect(CnicVerificationResult.values, contains(CnicVerificationResult.failed));
      expect(
        CnicVerificationResult.unverified,
        isNot(CnicVerificationResult.failed),
      );
    });

    test('the seam never throws for a well-formed CNIC (verification is an enhancement, not '
        'a signup gate, per CONTEXT.md — it must never block patient registration)', () async {
      final cnic = CnicValueObject('9876543210987');
      await expectLater(service.verify(cnic), completes);
    });

    test('verify() is called with a validated CnicValueObject, not a raw string — a malformed '
        'CNIC is rejected earlier by CnicValueObject itself, before this seam is ever reached',
        () {
      expect(() => CnicValueObject('not-a-cnic'), throwsFormatException);
    });
  });
}
