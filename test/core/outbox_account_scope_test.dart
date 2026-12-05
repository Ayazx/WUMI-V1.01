import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';

void main() {
  test(
    'opening a second account cannot claim or enqueue the first account’s offline work',
    () async {
      final dir = await Directory.systemTemp.createTemp('wumi-account-test');
      addTearDown(() => dir.delete(recursive: true));
      final key = SecretKey(List.generate(32, (i) => i));
      String? actor = 'first';
      OutboxDatabase open(String? owner) => OutboxDatabase.forTesting(
        NativeDatabase(
          File('${dir.path}/${OutboxDatabase.storeName(owner)}.sqlite'),
        ),
        cipherKey: key,
        ownerId: owner,
        currentUserId: () => actor,
      );
      Future<int> enqueue(OutboxDatabase db) => db.enqueue(
        op: OutboxEligibleOp.identityEdit,
        idempotencyKey: 'synthetic-request',
        operation: 'api_save_patient_identity',
        payload: '{"p_test":true}',
      );

      final first = open(actor);
      await enqueue(first);
      actor = 'second';
      expect(first.activeOwner, isFalse);
      expect(await first.dequeueNext(), isNull);
      await expectLater(enqueue(first), throwsStateError);
      await first.close();

      final second = open(actor);
      expect(await second.dequeueNext(), isNull);
      await second.close();
      actor = null;
      final signedOut = open(actor);
      await expectLater(enqueue(signedOut), throwsStateError);
      await signedOut.close();

      actor = 'first';
      final restored = open(actor);
      expect(
        (await restored.dequeueNext())?.idempotencyKey,
        'synthetic-request',
      );
      restored.closeForLogout();
      await expectLater(enqueue(restored), throwsStateError);
      await restored.close();
    },
  );
}
