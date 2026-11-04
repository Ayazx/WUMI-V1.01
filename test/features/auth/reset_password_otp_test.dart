import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/local_purge_service.dart';
import 'package:wumi_health/features/auth/data/auth_repository.dart';

// DF-35 — AuthRepository.verifyRecoveryOtp call shape.
//
// The reset-password screen needs a recovery session before it can call
// updateUser(password). That session is minted by verifyOTP(type: recovery)
// against the 6-digit {{ .Token }} the recovery email carries — the same
// link-independent pattern verifyEmailOtp uses for signup confirmation. This
// test pins the CALL SHAPE (email + token + OtpType.recovery), not the return,
// so the screen can never silently drift to the wrong OtpType.

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _MockPurgeService extends Mock implements LocalPurgeService {}

void main() {
  setUpAll(() {
    // `any(named: 'type')` matches an OtpType arg, so mocktail needs a fallback.
    registerFallbackValue(OtpType.recovery);
  });

  group('AuthRepository.verifyRecoveryOtp (DF-35)', () {
    late _MockSupabaseClient client;
    late _MockGoTrueClient auth;
    late AuthRepository repo;

    setUp(() {
      client = _MockSupabaseClient();
      auth = _MockGoTrueClient();
      when(() => client.auth).thenReturn(auth);
      repo = AuthRepository(supabase: client, purgeService: _MockPurgeService());
      when(() => auth.verifyOTP(
            email: any(named: 'email'),
            token: any(named: 'token'),
            type: any(named: 'type'),
          )).thenAnswer((_) async => AuthResponse());
    });

    test('verifyRecoveryOtp calls verifyOTP with type recovery', () async {
      await repo.verifyRecoveryOtp(email: 'a@example.com', token: '123456');
      verify(() => auth.verifyOTP(
            email: 'a@example.com',
            token: '123456',
            type: OtpType.recovery,
          )).called(1);
    });
  });
}
