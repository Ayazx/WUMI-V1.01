import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/net/offline_detection.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';

// WR-03 (02-REVIEW.md) — regression tests proving a genuine connectivity
// failure (a bare ClientException/SocketException, NOT a PostgrestException)
// can no longer escape the PatientRepository/ConsentRepository boundary
// uncaught. Before the fix, `saveIdentity`/`regenerateCardToken`/
// `grantConsent`/`revokeConsent`/`approveRequest` only caught
// PostgrestException, so a network failure propagated as an unhandled
// AsyncError instead of the intended inline error message.
//
// Also covers the shared typed-first `looksOffline` helper (IN-02 hardening):
// detection no longer relies solely on brittle toString() matching —
// http.ClientException is type-checked first.

class _MockSupabaseClient extends Mock implements SupabaseClient {}

/// An exception whose toString mimics a raw SocketException escaping from a
/// layer below package:http (the string-fallback path of [looksOffline]).
class _RawSocketishException implements Exception {
  @override
  String toString() =>
      'SocketException: Failed host lookup: example.supabase.co';
}

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  group('looksOffline (shared helper, IN-02)', () {
    test('type-detects http.ClientException regardless of its message text',
        () {
      expect(looksOffline(http.ClientException('anything at all')), isTrue);
    });

    test('string-fallback detects a raw SocketException-ish toString', () {
      expect(looksOffline(_RawSocketishException()), isTrue);
    });

    test('does NOT classify an unrelated error as offline', () {
      expect(looksOffline(StateError('a real programming error')), isFalse);
      expect(looksOffline(const FormatException('bad json')), isFalse);
    });
  });

  group('PatientRepository connectivity-failure boundary (WR-03)', () {
    late _MockSupabaseClient client;
    late PatientRepository repo;

    setUp(() {
      client = _MockSupabaseClient();
      repo = PatientRepository(client);
    });

    test(
        'saveIdentity maps a ClientException to PatientIdentityException '
        '(never leaks the raw network exception)', () async {
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenThrow(http.ClientException('Connection failed'));

      await expectLater(
        repo.saveIdentity(
          givenName: 'Ayesha',
          errorMessage: 'save-failed-msg',
          cnicMatchesExistingRecordMessage: 'cnic-match-msg',
        ),
        throwsA(isA<PatientIdentityException>()
            .having((e) => e.message, 'message', 'save-failed-msg')),
      );
    });

    test('saveIdentity still rethrows a NON-network unknown loudly', () async {
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenThrow(StateError('programming error'));

      await expectLater(
        repo.saveIdentity(
          givenName: 'Ayesha',
          errorMessage: 'save-failed-msg',
          cnicMatchesExistingRecordMessage: 'cnic-match-msg',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test(
        'regenerateCardToken maps a ClientException to '
        'PatientIdentityException', () async {
      when(() => client.rpc(any()))
          .thenThrow(http.ClientException('Connection failed'));

      await expectLater(
        repo.regenerateCardToken(errorMessage: 'regen-failed-msg'),
        throwsA(isA<PatientIdentityException>()
            .having((e) => e.message, 'message', 'regen-failed-msg')),
      );
    });
  });

  group('ConsentRepository connectivity-failure boundary (WR-03)', () {
    late _MockSupabaseClient client;
    late ConsentRepository repo;

    setUp(() {
      client = _MockSupabaseClient();
      repo = ConsentRepository(client);
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenThrow(http.ClientException('Connection failed'));
    });

    test('grantConsent maps a ClientException to ConsentException', () async {
      await expectLater(
        repo.grantConsent(
          patientId: 'patient-123',
          granteeType: ConsentGranteeType.provider,
          scope: ConsentScope.whole,
          errorMessage: 'grant-failed-msg',
        ),
        throwsA(isA<ConsentException>()
            .having((e) => e.message, 'message', 'grant-failed-msg')),
      );
    });

    test('revokeConsent maps a ClientException to ConsentException', () async {
      await expectLater(
        repo.revokeConsent(
          consentId: 'consent-123',
          errorMessage: 'revoke-failed-msg',
        ),
        throwsA(isA<ConsentException>()
            .having((e) => e.message, 'message', 'revoke-failed-msg')),
      );
    });

    test('approveRequest maps a ClientException to ConsentException',
        () async {
      await expectLater(
        repo.approveRequest(
          consentId: 'consent-123',
          errorMessage: 'approve-failed-msg',
        ),
        throwsA(isA<ConsentException>()
            .having((e) => e.message, 'message', 'approve-failed-msg')),
      );
    });
  });
}
