import 'dart:async';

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

// CR-01 (02-REVIEW.md) — regression test proving `replayCallback` in
// `OutboxReplayServiceNotifier.build()` actually invokes the real Supabase
// RPC named by the queued entry's `operation`, decoding `payload` as the RPC
// params, instead of the Phase-0 demo stub (`debugPrint` + unconditional
// `return true`) that silently discarded every queued write.
//
// Before the CR-01 fix, this test would FAIL: the stub never called
// `client.rpc(...)` at all, so `verify(() => client.rpc(...)).called(1)`
// would report 0 invocations and the entry would still be marked 'done'
// despite the "server" (the mock) never having been called.

class _MockSupabaseClient extends Mock implements SupabaseClient {}

/// `supabase.rpc(...)` returns a [PostgrestFilterBuilder], which is
/// awaitable. Mirrors the `_FakeRpcBuilder` pattern already established in
/// `test/features/auth/perm_version_refresher_test.dart` /
/// `test/features/auth/biometric_provider_test.dart`.
class _FakeRpcBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeRpcBuilder(this._future);
  final Future<dynamic> _future;

  @override
  Future<R> then<R>(FutureOr<R> Function(dynamic) onValue,
          {Function? onError}) =>
      _future.then(onValue, onError: onError);

  @override
  Future<dynamic> catchError(Function onError, {bool Function(Object)? test}) =>
      _future.catchError(onError, test: test);

  @override
  Stream<dynamic> asStream() => _future.asStream();

  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) =>
      _future.whenComplete(action);

  @override
  Future<dynamic> timeout(Duration timeLimit,
          {FutureOr<dynamic> Function()? onTimeout}) =>
      _future.timeout(timeLimit, onTimeout: onTimeout);
}

/// Fixed test-only AES key — avoids the platform keystore channel while still
/// exercising the real AES-GCM encrypt/decrypt path (P-05 / G-26).
final SecretKey _testCipherKey =
    SecretKey(List<int>.generate(32, (i) => (i * 7 + 1) & 0xff));

OutboxDatabase _makeDb() => OutboxDatabase.forTesting(
      NativeDatabase.memory(logStatements: false),
      cipherKey: _testCipherKey,
    );

/// The connectivity_plus method channel — [OutboxReplayService.start] calls
/// `Connectivity().checkConnectivity()`, which without a mocked platform
/// response throws `MissingPluginException` in a plain `flutter_test`
/// environment (no real platform channel). Stubbed to report "wifi" so the
/// service's real drain path runs deterministically.
const _connectivityChannel =
    MethodChannel('dev.fluttercommunity.plus/connectivity');

/// The connectivity_plus event channel backing `onConnectivityChanged` —
/// [OutboxReplayService.start] subscribes to it immediately; without a mock
/// handler the subscribe/cancel round-trip throws `MissingPluginException`.
const _connectivityEventChannel =
    EventChannel('dev.fluttercommunity.plus/connectivity_status');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  group('OutboxReplayServiceNotifier.build() replayCallback wiring (CR-01)',
      () {
    late _MockSupabaseClient client;
    late OutboxDatabase db;
    late ProviderContainer container;

    setUp(() {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _connectivityChannel,
        (call) async {
          if (call.method == 'check') return ['wifi'];
          return null;
        },
      );
      binding.defaultBinaryMessenger.setMockStreamHandler(
        _connectivityEventChannel,
        MockStreamHandler.inline(
          onListen: (arguments, events) {},
          onCancel: (arguments) {},
        ),
      );

      client = _MockSupabaseClient();
      db = _makeDb();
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
      addTearDown(() => binding.defaultBinaryMessenger
          .setMockMethodCallHandler(_connectivityChannel, null));
      addTearDown(() => binding.defaultBinaryMessenger
          .setMockStreamHandler(_connectivityEventChannel, null));
    });

    test(
        'a queued identityEdit entry causes the REAL api_save_patient_identity '
        'RPC to be called with the decoded payload as params (not silently '
        'discarded)', () async {
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpcBuilder(Future.value('patient-id-123')));

      // Force provider creation (build() wires replayCallback + calls
      // service.start(), which performs an immediate drain check).
      container.read(outboxReplayServiceProvider);

      await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'wiring-test-key-1',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Ayesha","p_family_name":"Khan"}',
      );

      // start()'s immediate drain check runs asynchronously off
      // checkConnectivity(); in the test environment connectivity_plus
      // reports a real result, so give the event loop a few turns to let it
      // settle before asserting. If the device under test has NO
      // connectivity, this codepath falls back to the explicit drain call
      // below via simulateOffline(false), which forces a real check+drain.
      container
          .read(outboxReplayServiceProvider.notifier)
          .simulateOffline(false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await pumpEventQueue(times: 20);

      verify(() => client.rpc(
            'api_save_patient_identity',
            params: {'p_given_name': 'Ayesha', 'p_family_name': 'Khan'},
          )).called(greaterThanOrEqualTo(1));

      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.idempotencyKey.equals('wiring-test-key-1')))
          .getSingle();
      expect(row.status, equals('done'),
          reason:
              'The RPC call succeeded (mock resolved), so the entry must be '
              'marked done — proving the callback is wired to a real RPC '
              'call rather than the Phase-0 stub which always returned true '
              'WITHOUT ever calling client.rpc(...).');
    });

    test(
        'a queued consentGrant entry calls api_grant_consent with the decoded '
        'payload', () async {
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpcBuilder(Future.value('consent-id-456')));

      container.read(outboxReplayServiceProvider);

      await db.enqueue(
        op: OutboxEligibleOp.consentGrant,
        idempotencyKey: 'wiring-test-key-2',
        operation: 'api_grant_consent',
        payload: '{"p_patient_id":"patient-123","p_grantee_type":"provider"}',
      );

      container
          .read(outboxReplayServiceProvider.notifier)
          .simulateOffline(false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await pumpEventQueue(times: 20);

      verify(() => client.rpc(
            'api_grant_consent',
            params: {
              'p_patient_id': 'patient-123',
              'p_grantee_type': 'provider',
            },
          )).called(greaterThanOrEqualTo(1));
    });

    test(
        'a PostgrestException from the RPC is treated as a replay failure '
        '(entry stays pending with a scheduled retry, NOT marked done)',
        () async {
      when(() => client.rpc(any(), params: any(named: 'params'))).thenAnswer(
        (_) => _FakeRpcBuilder(
          Future.error(
            const PostgrestException(message: 'not_authorized', code: 'P0001'),
          ),
        ),
      );

      container.read(outboxReplayServiceProvider);

      final id = await db.enqueue(
        op: OutboxEligibleOp.consentRevoke,
        idempotencyKey: 'wiring-test-key-3',
        operation: 'api_revoke_consent',
        payload: '{"p_consent_id":"consent-789"}',
      );

      container
          .read(outboxReplayServiceProvider.notifier)
          .simulateOffline(false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await pumpEventQueue(times: 20);

      final row =
          await (db.select(db.outboxEntries)..where((e) => e.id.equals(id)))
              .getSingle();
      expect(row.status, equals('pending'),
          reason: 'A failed RPC call must NOT mark the entry done — it stays '
              'pending with attemptCount incremented and a backoff retryAt '
              'set, per the existing markFailed machinery.');
      expect(row.attemptCount, equals(1));
      expect(row.retryAt, isNotNull);
    });

    test(
        'an entry stranded in replaying by a previous process is recovered '
        'on service start and actually replayed (WR-06, 02-REVIEW.md)',
        () async {
      when(() => client.rpc(any(), params: any(named: 'params')))
          .thenAnswer((_) => _FakeRpcBuilder(Future.value('ok')));

      // Strand the entry BEFORE the service starts — exactly the on-disk
      // state a crash between dequeueNext() and markDone/markFailed leaves
      // behind. Before the WR-06 fix, start()'s drain never saw this row
      // (dequeueNext selects only 'pending') and it was lost forever.
      await db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'wiring-test-key-stranded',
        operation: 'api_save_patient_identity',
        payload: '{"p_given_name":"Stranded"}',
      );
      final stranded = await db.dequeueNext(); // → 'replaying', then "crash"
      expect(stranded, isNotNull);

      container.read(outboxReplayServiceProvider); // build() → start()

      container
          .read(outboxReplayServiceProvider.notifier)
          .simulateOffline(false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await pumpEventQueue(times: 20);

      verify(() => client.rpc(
            'api_save_patient_identity',
            params: {'p_given_name': 'Stranded'},
          )).called(greaterThanOrEqualTo(1));

      final row = await (db.select(db.outboxEntries)
            ..where((e) => e.idempotencyKey.equals('wiring-test-key-stranded')))
          .getSingle();
      expect(row.status, equals('done'),
          reason: 'The stranded entry must be recovered to pending on start '
              'and then drained through the normal replay path — never '
              'silently dropped.');
    });
  });
}
