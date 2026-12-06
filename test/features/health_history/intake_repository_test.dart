import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/features/health_history/data/intake_repository.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';

import '../onboarding/w13_test_harness.dart';

void main() {
  final queued = <Map<String, dynamic>>[];
  Future<void> enqueue({
    required String requestId,
    required Map<String, dynamic> params,
    required int baseVersion,
    required String patientId,
  }) async =>
      queued.add({'id': requestId, 'params': params, 'base': baseVersion, 'patient': patientId});

  setUp(queued.clear);

  test('online save sends the section version and a request id', () async {
    final rpc = FakeRpc({
      'api_save_intake_section': (p) => {'section': p['p_section'], 'status': 'completed', 'version': 4},
    });
    final repo = IntakeRepository(rpc.call, enqueue: enqueue);
    final r = await repo.saveSection(
      patientId: null,
      section: 'allergies',
      answers: {'status': 'none_known'},
      items: const [],
      serverVersion: 3,
    );
    expect(r.queued, isFalse);
    expect(r.version, 4);
    final p = rpc.paramsOf('api_save_intake_section').single;
    expect(p['p_base_version'], 3);
    expect(p['p_payload'], {'answers': {'status': 'none_known'}, 'items': [], 'complete': true});
    expect(queued, isEmpty);
  });

  test('offline save goes to the outbox with the same request id, and a second save chains', () async {
    final rpc = FakeRpc({
      'api_save_intake_section': (p) => throw const W13Failure('offline', offline: true),
    });
    final repo = IntakeRepository(rpc.call, enqueue: enqueue);
    final first = await repo.saveSection(
      patientId: 'p1', section: 'medications', answers: {'status': 'none'}, items: const [], serverVersion: 2);
    final second = await repo.saveSection(
      patientId: 'p1', section: 'medications', answers: {'status': 'unknown'}, items: const [], serverVersion: 2);

    expect(first.queued && second.queued, isTrue);
    expect(queued.map((q) => q['base']), [2, 3], reason: 'the second save builds on the first');
    final tried = rpc.paramsOf('api_save_intake_section');
    expect(queued[0]['id'], tried[0]['p_request_id']);
    expect(queued[1]['id'], tried[1]['p_request_id']);
    expect((queued[0]['params'] as Map).containsKey('p_base_version'), isFalse,
        reason: 'the replay branch supplies p_base_version from _base_version');
    expect(queued[0]['patient'], 'p1');
  });

  test('a refusal is not queued', () async {
    final rpc = FakeRpc({
      'api_save_intake_section': (p) => throw const W13Failure('version_conflict'),
    });
    final repo = IntakeRepository(rpc.call, enqueue: enqueue);
    await expectLater(
      repo.saveSection(patientId: null, section: 'allergies', answers: {'status': 'unknown'}, items: const [], serverVersion: 1),
      throwsA(isA<W13Failure>().having((e) => e.code, 'code', 'version_conflict')),
    );
    expect(queued, isEmpty);
  });

  test('overview parses sections in order and fills any the server left out', () {
    final o = IntakeOverview.fromJson({
      'patient_id': 'p1',
      'acting_as': 'self',
      'sections': [
        {'key': 'allergies', 'status': 'completed', 'version': 2, 'payload': {'answers': {'status': 'has_items'}, 'items': [{'display': 'Penicillin', 'category': 'medication'}]}, 'locked_items': []},
      ],
    });
    expect(o.answerable.length, 14);
    expect(o.section('allergies')!.items.single['display'], 'Penicillin');
    expect(o.answerable.first.key, 'about_you');
    expect(o.answerable.first.status, 'not_started');
  });

  test('server items are trimmed to the keys the schema allows', () {
    final cleaned = cleanIntakeItem('lifestyle', {
      'item_key': 'tobacco_smoked', 'answer': 'current', 'per_day': 5, 'unexpected': 'x', 'note': null,
    });
    expect(cleaned, {'item_key': 'tobacco_smoked', 'answer': 'current', 'per_day': 5});
  });

  test('the outbox op round-trips', () {
    expect(OutboxEligibleOp.fromWireValue('intake_section_save'), OutboxEligibleOp.intakeSectionSave);
  });
}
