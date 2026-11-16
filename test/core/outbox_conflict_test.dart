// P-05 / G-26 + G-27 — the device-side half of offline correctness.
//
// Three things must be true on the phone, not just in SQL:
//   1. a queued payload is ciphertext in the SQLite file and survives a restart;
//   2. a server `outbox_conflict` refusal is preserved for a human, not applied;
//   3. that preserved row is visible (and actionable) in the dead-letter view.
//
// The AES key is injected here because a plain `flutter_test` process has no
// platform channel; production leaves it null and ColumnCipher reads the key
// from Android Keystore / iOS Keychain.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/core/outbox/outbox_provider.dart';

final SecretKey _testCipherKey = SecretKey(
  List<int>.generate(32, (i) => (i * 11 + 3) & 0xff),
);

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _FakeRpcBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpcBuilder(this._future);
  final Future<dynamic> _future;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic) onValue, {
    Function? onError,
  }) => _future.then(onValue, onError: onError);

  @override
  Future<dynamic> catchError(Function onError, {bool Function(Object)? test}) =>
      _future.catchError(onError, test: test);

  @override
  Stream<dynamic> asStream() => _future.asStream();

  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      _future.whenComplete(action);

  @override
  Future<dynamic> timeout(
    Duration timeLimit, {
    FutureOr<dynamic> Function()? onTimeout,
  }) => _future.timeout(timeLimit, onTimeout: onTimeout);
}

const _connectivityChannel = MethodChannel(
  'dev.fluttercommunity.plus/connectivity',
);
const _connectivityEventChannel = EventChannel(
  'dev.fluttercommunity.plus/connectivity_status',
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  group('payload encryption at rest (P-05 / G-26)', () {
    test(
      'a queued write survives a restart and raw bytes contain no plaintext',
      () async {
        final dir = await Directory.systemTemp.createTemp('wumi-outbox-');
        final path = '${dir.path}/outbox.sqlite';
        const plaintext = '{"p_given_name":"Ayesha","p_family_name":"Khan"}';

        try {
          final first = OutboxDatabase.forTesting(
            NativeDatabase(File(path)),
            cipherKey: _testCipherKey,
          );
          await first.enqueue(
            op: OutboxEligibleOp.identityEdit,
            idempotencyKey: 'restart-key-1',
            operation: 'api_save_patient_identity',
            payload: plaintext,
            baseVersion: 123456,
          );
          await first.close();

          // (1) Raw bytes on disk: no patient name, no plaintext JSON fragment.
          final raw = latin1.decode(await File(path).readAsBytes());
          expect(raw, isNot(contains('Ayesha')));
          expect(raw, isNot(contains('p_given_name')));
          expect(raw, isNot(contains(plaintext)));

          // (2) Reopen: the row is still there and decrypts to the exact edit.
          final reopened = OutboxDatabase.forTesting(
            NativeDatabase(File(path)),
            cipherKey: _testCipherKey,
          );
          try {
            final entry =
                await (reopened.select(reopened.outboxEntries)
                      ..where((e) => e.idempotencyKey.equals('restart-key-1')))
                    .getSingle();
            final plain = await reopened.readPayload(entry);
            expect(plain, contains('Ayesha'));
            // The replay baseline travels inside the same encrypted envelope.
            expect(jsonDecode(plain)['_base_version'], equals(123456));

            // A wrong key cannot decrypt the row (the stored bytes are authenticated).
            final wrongKey = OutboxDatabase.forTesting(
              NativeDatabase(File(path)),
              cipherKey: SecretKey(List<int>.filled(32, 9)),
            );
            try {
              expect(reopened.decryptPayload(entry.payload), completes);
              await expectLater(
                () => wrongKey.decryptPayload(entry.payload),
                throwsA(anything),
              );
            } finally {
              await wrongKey.close();
            }
          } finally {
            await reopened.close();
          }
        } finally {
          dir.deleteSync(recursive: true);
        }
      },
    );
  });

  group('conflict refusal is preserved for the human (P-05 / G-27)', () {
    late _MockSupabaseClient client;
    late OutboxDatabase db;
    late ProviderContainer container;

    setUp(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _connectivityChannel,
        (call) async => call.method == 'check' ? ['wifi'] : null,
      );
      binding.defaultBinaryMessenger.setMockStreamHandler(
        _connectivityEventChannel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {},
          onCancel: (arguments) {},
        ),
      );

      client = _MockSupabaseClient();
      db = OutboxDatabase.forTesting(
        NativeDatabase.memory(logStatements: false),
        cipherKey: _testCipherKey,
      );
      container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          outboxDatabaseProvider.overrideWith((ref) {
            ref.onDispose(db.close);
            return db;
          }),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _connectivityChannel,
          null,
        ),
      );
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockStreamHandler(
          _connectivityEventChannel,
          null,
        ),
      );
    });

    test(
      'an outbox_conflict refusal keeps the write and shows it as a dead letter',
      () async {
        // Guard RPC refuses; the target RPC must never be reached.
        when(() => client.rpc(any(), params: any(named: 'params'))).thenAnswer(
          (_) => _FakeRpcBuilder(
            Future.error(
              const PostgrestException(
                message: 'outbox_conflict',
                code: 'P0001',
              ),
            ),
          ),
        );

        container.read(outboxReplayServiceProvider);
        final id = await db.enqueue(
          op: OutboxEligibleOp.identityEdit,
          idempotencyKey: 'conflict-key-client',
          operation: 'api_save_patient_identity',
          payload: '{"p_given_name":"Ayesha"}',
          baseVersion: 1,
        );

        container
            .read(outboxReplayServiceProvider.notifier)
            .simulateOffline(false);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await pumpEventQueue(times: 20);

        final row = await (db.select(
          db.outboxEntries,
        )..where((e) => e.id.equals(id))).getSingle();
        expect(
          row.status,
          equals('conflict'),
          reason:
              'The refused write is terminal, never applied and never retried',
        );
        expect(row.retryAt, isNull);

        // (3) Visible in the dead-letter surface the human actually opens.
        final dead = await db.deadLetterEntries();
        expect(dead, hasLength(1));
        expect(dead.single.id, equals(id));
        expect(
          dead.single.isConflict,
          isTrue,
          reason:
              'The UI must render a conflict sentence, not a generic failure',
        );

        // The original encrypted edit is intact for review — not reconstructed.
        expect(await db.readPayload(row), contains('Ayesha'));

        // A human may retry or discard a conflict row once they have reviewed it.
        await db.retryDeadLetter(id);
        expect(
          (await (db.select(
            db.outboxEntries,
          )..where((e) => e.id.equals(id))).getSingle()).status,
          equals('pending'),
        );
      },
    );

    test('a conflict row is not auto-retried by the drain loop', () async {
      when(
        () => client.rpc(any(), params: any(named: 'params')),
      ).thenAnswer((_) => _FakeRpcBuilder(Future.value('ok')));

      final id = await db.enqueue(
        op: OutboxEligibleOp.consentRevoke,
        idempotencyKey: 'conflict-key-stranded',
        operation: 'api_revoke_consent',
        payload: '{"p_consent_id":"c-1"}',
      );
      await db.markConflict(id);

      // markFailed is a no-op for a conflict row, so attemptCount/Retry cannot
      // silently turn a preserved human decision back into an auto-retry.
      await db.markFailed(id);
      final row = await (db.select(
        db.outboxEntries,
      )..where((e) => e.id.equals(id))).getSingle();
      expect(row.status, equals('conflict'));
      expect(row.attemptCount, equals(0));
      expect((await db.dequeueNext())?.id, isNot(id));
    });
  });
}
