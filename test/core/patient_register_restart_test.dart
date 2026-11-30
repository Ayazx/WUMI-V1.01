import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/features/clinician/lookup/data/clinician_lookup_repository.dart';

void main() {
  test('patientRegister survives app termination + restart; stranded replaying recovered; original key kept', () async {
    final tmp = Directory.systemTemp.createTempSync('p12restart');
    final file = File('${tmp.path}/outbox.sqlite');
    final repo = ClinicianLookupRepository(SupabaseClient('http://127.0.0.1:1', 'synthetic-anon'));
    const key = 'restart-stable-1';

    // 1. capture OFFLINE on a persistent on-disk DB; 2. terminate (close db)
    {
      final db = OutboxDatabase.forTesting(NativeDatabase(file));
      await repo.registerPatientOffline(db,
          cnic: '9990000111123', givenName: 'Restart', familyName: 'Synthetic',
          birthDate: DateTime(1990, 1, 1), gender: 'female', phone: '03001112222', requestId: key);
      await db.close(); // simulate app termination
    }

    // 3. RESTART: reopen persistent DB; pending op still present; original key; encrypted
    {
      final db = OutboxDatabase.forTesting(NativeDatabase(file));
      var pending = await db.dequeueNext();
      expect(pending, isNotNull);
      expect(pending!.eligibleOp, 'patient_register');
      expect(pending.operation, 'api_register_patient');
      expect(pending.idempotencyKey, key);
      var decoded = jsonDecode(await db.decryptPayload(pending.payload)) as Map<String, dynamic>;
      expect(decoded['p_request_id'], key);
      expect(decoded['p_cnic'], '9990000111123');
      // raw bytes not plaintext
      expect(pending.payload.contains('Restart'), isFalse);
      expect(pending.payload.contains('9990000111123'), isFalse);

      // simulate killed mid-replay: it was 'replaying' when terminated
      // (dequeueNext moved it to replaying); terminate
      await db.close();
    }

    // 4. RESTART again; recoverStrandedReplaying safely re-queues; original key used; no duplicate insert
    {
      final db = OutboxDatabase.forTesting(NativeDatabase(file));
      final recovered = await db.recoverStrandedReplaying();
      expect(recovered, greaterThanOrEqualTo(1)); // stranded replaying -> pending
      final again = await db.dequeueNext();
      expect(again, isNotNull);
      expect(again!.idempotencyKey, key);
      expect(again.attemptCount, 0); // recovery did not consume an attempt; not lost
      expect(await db.dequeueNext(), isNull); // still exactly one logical op
      await db.close();
    }
    try { tmp.deleteSync(recursive: true); } catch (_) {}
  });
}
