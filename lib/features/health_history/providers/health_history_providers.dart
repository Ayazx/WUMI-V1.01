import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/outbox/outbox_entries.dart';
import '../../../core/outbox/outbox_provider.dart';
import '../../onboarding/data/w13_rpc.dart';
import '../data/intake_repository.dart';

final intakeRepositoryProvider = Provider<IntakeRepository>((ref) {
  return IntakeRepository(
    ref.watch(w13RpcCallerProvider),
    enqueue: ({required requestId, required params, required baseVersion, required patientId}) async {
      await ref.read(outboxDatabaseProvider).enqueue(
            op: OutboxEligibleOp.intakeSectionSave,
            idempotencyKey: requestId,
            operation: 'api_save_intake_section',
            payload: jsonEncode(params),
            baseVersion: baseVersion,
            patientId: patientId,
          );
    },
  );
});

/// The intake for `patientId` (null = the signed-in patient).
final intakeProvider = FutureProvider.autoDispose.family<IntakeOverview, String?>(
  (ref, patientId) => ref.watch(intakeRepositoryProvider).load(patientId),
);
