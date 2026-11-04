import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/consent/providers/consent_list_provider.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';

/// A consent WRITE must never fail silently.
///
/// `grant()` and `revoke()` both used to open with
/// `final current = state.value; if (current == null) return;` and both
/// returned `void`. So when the list was not warm the write was skipped and the
/// caller could not tell: `scan_provider_badge_screen` read `actionError` —
/// null, because there was no state to carry one — and announced **"Access
/// granted"** for a consent that was never written. A patient would believe
/// they had shared their record.
///
/// Two properties are pinned here:
///
/// 1. A cold notifier still performs the write (it loads first), rather than
///    dropping it. This is the same technique the file already applied to
///    `patientIdentityProvider.future` and never applied to its own state.
/// 2. When the write genuinely cannot be attempted, the caller is TOLD —
///    the return is `false`, not an indistinguishable `void`.
class _MockConsentRepository extends Mock implements ConsentRepository {}

class _MockPatientRepository extends Mock implements PatientRepository {}

void main() {
  late _MockConsentRepository consentRepo;
  late _MockPatientRepository patientRepo;

  const patientId = 'e0000000-0000-0000-0000-0000000000d1';

  setUp(() {
    consentRepo = _MockConsentRepository();
    patientRepo = _MockPatientRepository();

    when(() => patientRepo.getMyIdentity()).thenAnswer(
      (_) async => const PatientIdentity(
        id: patientId,
        appId: 'WMH-0000000O',
        cardToken: 'token',
        identifiers: [],
        givenName: 'Dev',
        familyName: 'Patient',
      ),
    );
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        consentRepositoryProvider.overrideWithValue(consentRepo),
        patientRepositoryProvider.overrideWithValue(patientRepo),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test(
    'a COLD notifier still writes the grant — it must not be dropped because '
    'nothing happened to be watching the list',
    () async {
      when(() => consentRepo.listMyConsents())
          .thenAnswer((_) async => <ConsentGrant>[]);
      // Concrete values, not any(): mocktail needs registerFallbackValue for
      // enum-typed named arguments, and the exact call is known here anyway.
      when(
        () => consentRepo.grantConsent(
          patientId: patientId,
          granteeType: ConsentGranteeType.provider,
          granteeUserId: 'd0000000-0000-0000-0000-000000000002',
          granteeFacilityId: null,
          scope: ConsentScope.whole,
          category: null,
          expiresAt: null,
          errorMessage: 'error',
        ),
      ).thenAnswer((_) async => 'new-consent-id');

      final container = makeContainer();

      // Deliberately NOT read/awaited first — this is the cold case, exactly
      // what a deep link or a debug jump into the scan screen produces.
      final ok = await container
          .read(consentListProvider.notifier)
          .grant(
            granteeType: ConsentGranteeType.provider,
            granteeUserId: 'd0000000-0000-0000-0000-000000000002',
            scope: ConsentScope.whole,
            errorMessage: 'error',
          );

      expect(ok, isTrue, reason: 'the caller must be told it happened');
      // The point of the whole test: the RPC was actually called.
      verify(
        () => consentRepo.grantConsent(
          patientId: patientId,
          granteeType: ConsentGranteeType.provider,
          granteeUserId: 'd0000000-0000-0000-0000-000000000002',
          granteeFacilityId: null,
          scope: ConsentScope.whole,
          category: null,
          expiresAt: null,
          errorMessage: 'error',
        ),
      ).called(1);
    },
  );

  test(
    'when the list cannot load at all, grant() reports FALSE instead of '
    'looking like success',
    () async {
      when(() => consentRepo.listMyConsents())
          .thenThrow(const ConsentException('list unavailable'));

      final container = makeContainer();

      final ok = await container
          .read(consentListProvider.notifier)
          .grant(
            granteeType: ConsentGranteeType.provider,
            granteeUserId: 'd0000000-0000-0000-0000-000000000002',
            scope: ConsentScope.whole,
            errorMessage: 'error',
          );

      expect(
        ok,
        isFalse,
        reason: 'a caller that cannot distinguish this from success will '
            'announce a consent that was never written',
      );
      verifyNever(
        () => consentRepo.grantConsent(
          patientId: patientId,
          granteeType: ConsentGranteeType.provider,
          granteeUserId: 'd0000000-0000-0000-0000-000000000002',
          granteeFacilityId: null,
          scope: ConsentScope.whole,
          category: null,
          expiresAt: null,
          errorMessage: 'error',
        ),
      );
    },
  );

  test('revoke() carries the same contract', () async {
    when(() => consentRepo.listMyConsents())
        .thenThrow(const ConsentException('list unavailable'));

    final container = makeContainer();

    final ok = await container
        .read(consentListProvider.notifier)
        .revoke(consentId: 'c1', errorMessage: 'error');

    expect(ok, isFalse);
    verifyNever(
      () => consentRepo.revokeConsent(
        consentId: 'c1',
        errorMessage: 'error',
      ),
    );
  });
}
