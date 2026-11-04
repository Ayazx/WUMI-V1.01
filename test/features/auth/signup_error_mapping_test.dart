import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/local_purge_service.dart';
import 'package:wumi_health/features/auth/data/auth_repository.dart';

// DF-29 (2026-06-24) — AuthRepository.signUp error classification.
//
// Verified on the wire: under the 2024-01-01 GoTrue API the app speaks, EVERY
// signup trigger/DB failure is masked as one opaque HTTP 500
// ({"code":"unexpected_failure","message":"Database error saving new user"}) —
// the raw registration_code_* reason is NOT visible to the client. gotrue-dart
// maps any status >= 500 to AuthRetryableFetchException and records the numeric
// status in `statusCode`. So signUp discriminates by REACHABILITY:
//   • a reached-server 500 on a CODE-bearing signup  → RegistrationCodeRejectedException
//   • null status (socket/timeout) / gateway 502-504 → transient → propagate
//   • 422 user_already_exists                        → EmailAlreadyRegisteredException
//   • 429 rate-limit / other 4xx                     → transient → propagate
// This is what stops a transient stack blip from masquerading as a
// "code expired/already used" verdict (the founder's UAT symptom).

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _MockPurgeService extends Mock implements LocalPurgeService {}

void main() {
  group('AuthRepository.signUp error classification (DF-29)', () {
    late _MockSupabaseClient client;
    late _MockGoTrueClient auth;
    late AuthRepository repo;

    setUp(() {
      client = _MockSupabaseClient();
      auth = _MockGoTrueClient();
      when(() => client.auth).thenReturn(auth);
      repo = AuthRepository(supabase: client, purgeService: _MockPurgeService());
    });

    void stubSignUpThrows(Object error) {
      when(() => auth.signUp(
            email: any(named: 'email'),
            password: any(named: 'password'),
            data: any(named: 'data'),
          )).thenThrow(error);
    }

    Future<void> Function() signUp({String? code}) => () => repo.signUp(
          email: 'x@example.com',
          password: 'WumiClinicDoctor2026',
          requestedRole: 'doctor',
          registrationCode: code,
        );

    test('reached-server 500 + code → RegistrationCodeRejectedException', () async {
      stubSignUpThrows(AuthRetryableFetchException(
        message:
            '{"code":"unexpected_failure","message":"Database error saving new user"}',
        statusCode: '500',
      ));
      await expectLater(
        signUp(code: 'CLINICDOCS')(),
        throwsA(isA<RegistrationCodeRejectedException>()),
      );
    });

    test('500 but NO code → propagates as transient (generic), NOT a code verdict',
        () async {
      stubSignUpThrows(AuthRetryableFetchException(
          message: 'Database error saving new user', statusCode: '500'));
      await expectLater(
        signUp(code: null)(),
        throwsA(allOf(
          isA<AuthRetryableFetchException>(),
          isNot(isA<RegistrationCodeRejectedException>()),
        )),
      );
    });

    test('unreachable (null statusCode) + code → transient, NOT a code verdict',
        () async {
      stubSignUpThrows(AuthRetryableFetchException(
          message: 'SocketException: Connection refused'));
      await expectLater(
        signUp(code: 'CLINICDOCS')(),
        throwsA(allOf(
          isA<AuthRetryableFetchException>(),
          isNot(isA<RegistrationCodeRejectedException>()),
        )),
      );
    });

    test('gateway 503 + code → transient, NOT a code verdict', () async {
      stubSignUpThrows(AuthRetryableFetchException(
          message: 'upstream unavailable', statusCode: '503'));
      await expectLater(
        signUp(code: 'CLINICDOCS')(),
        throwsA(allOf(
          isA<AuthRetryableFetchException>(),
          isNot(isA<RegistrationCodeRejectedException>()),
        )),
      );
    });

    test('422 user_already_exists → EmailAlreadyRegisteredException', () async {
      stubSignUpThrows(AuthApiException('user already registered',
          statusCode: '422', code: 'user_already_exists'));
      await expectLater(
        signUp(code: 'CLINICDOCS')(),
        throwsA(isA<EmailAlreadyRegisteredException>()),
      );
    });

    test('429 rate-limit + code → transient (generic), NOT a code verdict',
        () async {
      stubSignUpThrows(AuthApiException('rate limited',
          statusCode: '429', code: 'over_email_send_rate_limit'));
      await expectLater(
        signUp(code: 'CLINICDOCS')(),
        throwsA(allOf(
          isA<AuthApiException>(),
          isNot(isA<RegistrationCodeRejectedException>()),
        )),
      );
    });
  });
}
