// ════════════════════════════════════════════════════════════════════════════
// Phase-4 · ENCRYPTED ENCOUNTER LOCAL DRAFT STORE + logout purge (D4-32, Review HIGH).
// ════════════════════════════════════════════════════════════════════════════
// Proves the in-progress encounter draft is:
//   • persisted to flutter_secure_storage (encrypted-at-rest — NOT plaintext
//     SharedPreferences OR plaintext drift, ENGINEERING §11) and round-trips, so it
//     survives backgrounding/app-close, AND
//   • PURGED on logout — the D-40 LocalPurgeService.purge() deleteAll() step wipes
//     the draft from the shared secure-storage namespace (Review HIGH logout-purge test).
//
// The FlutterSecureStorage mock is backed by an in-memory map (mirrors
// logout_test.dart's _MockSecureStorage) so a real write → deleteAll → read
// round-trip is observable without a platform channel.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/auth/local_purge_service.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/features/clinician/encounter/data/encounter_draft_store.dart';
import 'package:wumi_health/features/clinician/encounter/domain/encounter_draft.dart';

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

class _MockOutbox extends Mock implements OutboxDatabase {}

void main() {
  late _MockSecureStorage storage;
  late Map<String, String> backing;

  setUp(() {
    storage = _MockSecureStorage();
    backing = {};
    when(() => storage.write(
            key: any(named: 'key'), value: any(named: 'value')))
        .thenAnswer((inv) async {
      backing[inv.namedArguments[#key] as String] =
          inv.namedArguments[#value] as String;
    });
    when(() => storage.read(key: any(named: 'key')))
        .thenAnswer((inv) async => backing[inv.namedArguments[#key]]);
    when(() => storage.delete(key: any(named: 'key')))
        .thenAnswer((inv) async {
      backing.remove(inv.namedArguments[#key]);
    });
    when(() => storage.readAll())
        .thenAnswer((_) async => Map<String, String>.of(backing));
    when(() => storage.deleteAll()).thenAnswer((_) async => backing.clear());
  });

  const draft = EncounterDraft(
    patientId: 'patient-1',
    organizationId: 'org-1',
    reason: 'confidential reason',
    note: 'confidential note',
  );

  test('a second author cannot restore the first author’s draft for the same visit', () async {
    String? actor = 'first';
    final first = EncounterDraftStore(ownerId: actor, currentOwner: () => actor, storage: storage);
    await first.save(draft);
    actor = 'second';
    final second = EncounterDraftStore(ownerId: actor, currentOwner: () => actor, storage: storage);
    expect(await second.load(draft.patientId, null), isNull);
    expect(await first.load(draft.patientId, null), isNull);
    await expectLater(first.save(draft), throwsStateError);
    actor = 'first';
    expect((await first.load(draft.patientId, null))?.note, draft.note);
  });

  test('the draft round-trips through secure storage (encrypted-at-rest, survives backgrounding)',
      () async {
    final store = EncounterDraftStore(ownerId: 'author', currentOwner: () => 'author', storage: storage);

    await store.save(draft);
    // The write went to flutter_secure_storage (never SharedPreferences/drift).
    verify(() => storage.write(
        key: any(named: 'key'), value: any(named: 'value'))).called(1);

    final restored = await store.load('patient-1', null);
    expect(restored, isNotNull);
    expect(restored!.reason, 'confidential reason');
    expect(restored.note, 'confidential note');
    expect(restored.patientId, 'patient-1');
  });

  test('logging out PURGES the encounter draft (LocalPurgeService.purge → gone)',
      () async {
    final store = EncounterDraftStore(ownerId: 'author', currentOwner: () => 'author', storage: storage);
    await store.save(draft);
    expect(await store.load('patient-1', null), isNotNull);

    // The D-40 logout purge, sharing the SAME secure storage the draft lives in.
    final outbox = _MockOutbox();
    when(() => outbox.clearOutbox()).thenAnswer((_) async => 0);
    final purge = LocalPurgeService(
      outbox: outbox,
      secureStorage: storage,
      deleteAesKey: () async {},
    );
    await purge.purge();

    expect(await store.load('patient-1', null), isNull,
        reason: 'logout must wipe the encrypted encounter draft (Review HIGH)');
  });
}
