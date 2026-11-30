import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_provider.dart';
import 'package:wumi_health/features/clinician/lookup/data/clinician_lookup_repository.dart';

String _uuidV4() {
  final rnd = Random.secure();
  final b = List<int>.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-${hex(6)}${hex(7)}-${hex(8)}${hex(9)}-${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
}

// REAL Flutter outbox + REAL local Supabase + REAL patientRegister replay branch.
// Runs in integration_test/ with unmocked dart:io HTTP against :64321.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'offline patientRegister drains via OutboxReplayService to api_register_patient with idempotency & conflict checks',
      (tester) async {
    final api = Platform.environment['SUPABASE_URL'] ?? 'http://127.0.0.1:64321';
    final anon = Platform.environment['SUPABASE_ANON_KEY'] ?? '';
    final sb = SupabaseClient(api, anon);

    final tokenResp = await http.post(
      Uri.parse('$api/auth/v1/token?grant_type=password'),
      headers: {'Content-Type': 'application/json', 'apikey': anon},
      body: jsonEncode({
        'email': 'clinic.admin@wumihealth.dev',
        'password': 'Wumi@DevTest2026',
      }),
    );
    expect(tokenResp.statusCode, 200,
        reason: 'local GoTrue synthetic auth (no secrets logged)');
    final session = jsonDecode(tokenResp.body) as Map<String, dynamic>;
    await sb.auth.setSession(
      session['refresh_token'] as String,
      accessToken: session['access_token'] as String,
    );
    expect(sb.auth.currentUser, isNotNull);

    final db = OutboxDatabase.forTesting(
      NativeDatabase.memory(logStatements: false),
    );
    final container = ProviderContainer(overrides: [
      outboxDatabaseProvider.overrideWith((ref) => db),
      supabaseClientProvider.overrideWithValue(sb),
    ]);
    addTearDown(() async {
      await db.close();
      container.dispose();
    });

    final repo = ClinicianLookupRepository(sb);
    final key = _uuidV4();
    final cnic =
        '999000${(DateTime.now().microsecondsSinceEpoch % 1000000).toString().padLeft(6, '0')}9';

    // Hold offline before enqueueing to eliminate pre-enqueue drain race.
    final notifier = container.read(outboxReplayServiceProvider.notifier);
    notifier.simulateOffline(true);

    await repo.registerPatientOffline(
      db,
      cnic: cnic,
      givenName: 'FlutterE2E',
      familyName: 'Synthetic',
      birthDate: DateTime(1990, 1, 1),
      gender: 'female',
      phone: '03001112222',
      requestId: key,
    );

    // Reconnect and drain.
    notifier.simulateOffline(false);
    await Future<void>.delayed(const Duration(seconds: 3));

    final pending = await db.dequeueNext();
    expect(pending, isNull,
        reason: 'drained on reconnect; not falsely left pending');

    final outcomes = container.read(patientRegisterOutcomesProvider);
    expect(outcomes, isNotEmpty);
    final first = outcomes.first;
    expect(first.requestId, key);
    expect(first.status, 'registered');
    expect(first.patientId, isNotNull);
    expect(first.claimCode, isNotNull);

    // Same-UUID idempotent replay returns idempotent_replay=true without creating a second patient.
    final replay = await sb.rpc('api_register_patient', params: {
      'p_cnic': cnic,
      'p_given_name': 'FlutterE2E',
      'p_family_name': 'Synthetic',
      'p_birth_date': '1990-01-01',
      'p_gender': 'female',
      'p_phone': '03001112222',
      'p_email': null,
      'p_request_id': key,
    }) as Map<String, dynamic>;
    expect(replay['idempotent_replay'], isTrue);
    expect(replay['patient_id'], first.patientId);

    // Different payload with same requestId must raise idempotency_conflict.
    await expectLater(
      sb.rpc('api_register_patient', params: {
        'p_cnic': cnic,
        'p_given_name': 'DifferentName',
        'p_family_name': 'Synthetic',
        'p_birth_date': '1990-01-01',
        'p_gender': 'female',
        'p_phone': '03001112222',
        'p_email': null,
        'p_request_id': key,
      }),
      throwsA(isA<PostgrestException>()),
    );
  });
}
