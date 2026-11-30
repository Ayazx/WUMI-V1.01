import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart' show OutboxEligibleOp;
import 'package:wumi_health/features/clinician/lookup/data/clinician_lookup_repository.dart';

void main() {
  test('patientRegister is an eligible op', () {
    expect(OutboxEligibleOp.patientRegister.wireValue, 'patient_register');
    expect(OutboxEligibleOp.fromWireValue('patient_register'), OutboxEligibleOp.patientRegister);
  });

  test('registerPatientOffline enqueues encrypted patient_register with stable key + p_request_id', () async {
    final db = OutboxDatabase.forTesting(NativeDatabase.memory(logStatements: false));
    final repo = ClinicianLookupRepository(SupabaseClient('http://127.0.0.1:1', 'synthetic-anon'));

    final key = await repo.registerPatientOffline(
      db,
      cnic: '9990000111123',
      givenName: 'Offline',
      familyName: 'Synthetic',
      birthDate: DateTime(1990, 1, 1),
      gender: 'female',
      phone: '03001112222',
      email: null,
      requestId: 'req-stable-1',
    );

    expect(key, 'req-stable-1'); // stable client key returned; Pending != confirmed

    final entry = await db.dequeueNext();
    expect(entry, isNotNull);
    expect(entry!.operation, 'api_register_patient');
    expect(entry.eligibleOp, 'patient_register');
    expect(entry.idempotencyKey, 'req-stable-1');
    expect(entry.attemptCount, 0);
    expect(await db.dequeueNext(), isNull); // one logical op; no duplicate insert

    final decoded = jsonDecode(await db.decryptPayload(entry.payload)) as Map<String, dynamic>;
    expect(decoded['p_request_id'], 'req-stable-1');
    expect(decoded['p_cnic'], '9990000111123');
    expect(decoded['p_given_name'], 'Offline');
    expect(decoded['p_family_name'], 'Synthetic');
    expect(decoded['p_birth_date'], '1990-01-01');
    expect(decoded['p_gender'], 'female');
    expect(decoded['p_phone'], '03001112222');
    expect(decoded['_base_version'], 0);
    expect(decoded['_patient_id'], '');

    final raw = entry.payload; // ciphertext at rest; no plaintext PHI
    expect(raw.contains('Offline'), isFalse);
    expect(raw.contains('9990000111123'), isFalse);

    await db.close();
  });

  test('registerPatientOffline generates a stable UUID v4 key when not supplied', () async {
    final db = OutboxDatabase.forTesting(NativeDatabase.memory(logStatements: false));
    final repo = ClinicianLookupRepository(SupabaseClient('http://127.0.0.1:1', 'synthetic-anon'));
    final key = await repo.registerPatientOffline(db,
        cnic: '9990000222234', givenName: 'A', familyName: 'B', birthDate: DateTime(1991, 2, 3), gender: 'male', phone: '03001112223');
    final uuidV4 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    expect(uuidV4.hasMatch(key), isTrue);
    final e = await db.dequeueNext();
    expect(e!.idempotencyKey, key);
    expect((jsonDecode(await db.decryptPayload(e.payload)) as Map)['p_request_id'], key);
    await db.close();
  });
}
