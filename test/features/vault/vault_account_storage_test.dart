import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/features/vault/data/vault_repository.dart';

class _Client extends Mock implements SupabaseClient {}

class _Auth extends Mock implements GoTrueClient {}

class _User extends Mock implements User {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the same device releases only the active account’s saved convenience PIN',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        VaultRepository.kBiometricPinKey: 'retired-unowned-fixture',
      });
      final client = _Client();
      final auth = _Auth();
      final user = _User();
      String? actor = 'first';
      when(() => client.auth).thenReturn(auth);
      when(
        () => auth.currentUser,
      ).thenAnswer((_) => actor == null ? null : user);
      when(() => user.id).thenAnswer((_) => actor!);

      final first = VaultRepository(client, ownerId: actor);
      expect(await first.readStoredPin(), isNull);
      await first.storePinForBiometric('first-fixture');
      expect(await first.readStoredPin(), 'first-fixture');

      actor = 'second';
      final second = VaultRepository(client, ownerId: actor);
      expect(await first.readStoredPin(), isNull);
      expect(await second.readStoredPin(), isNull);
      await first.storePinForBiometric('stale-fixture');
      await second.storePinForBiometric('second-fixture');
      await first.clearStoredPin();
      expect(await second.readStoredPin(), 'second-fixture');

      actor = null;
      expect(await second.readStoredPin(), isNull);
      actor = 'first';
      expect(await first.readStoredPin(), 'first-fixture');
    },
  );
}
