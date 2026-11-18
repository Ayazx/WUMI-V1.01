// MASTER-007 / B — the mobile worklist must pass an explicit facility to the RPC after the
// server stopped picking a first membership. Deterministic mock-client tests, no network.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/features/clinician/worklist/data/worklist_repository.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _FakeBuilder extends Fake implements PostgrestFilterBuilder<dynamic> {
  _FakeBuilder(this.future);
  final Future<dynamic> future;

  @override
  Future<R> then<R>(FutureOr<R> Function(dynamic) onValue, {Function? onError}) =>
      future.then(onValue, onError: onError);
  @override
  Future<dynamic> catchError(Function onError, {bool Function(Object)? test}) =>
      future.catchError(onError, test: test);
  @override
  Stream<dynamic> asStream() => future.asStream();
  @override
  Future<dynamic> whenComplete(FutureOr<void> Function() action) => future.whenComplete(action);
  @override
  Future<dynamic> timeout(Duration timeLimit, {FutureOr<dynamic> Function()? onTimeout}) =>
      future.timeout(timeLimit, onTimeout: onTimeout);
}

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  test('one valid facility is passed explicitly to the worklist RPC', () async {
    final client = _MockClient();
    when(() => client.rpc('api_get_my_facilities')).thenAnswer((_) =>
        _FakeBuilder(Future.value([
          {'organization_id': 'org-a', 'name': 'Clinic A', 'role': 'doctor'}
        ])));
    when(() => client.rpc('api_get_clinician_worklist', params: any(named: 'params')))
        .thenAnswer((_) => _FakeBuilder(Future.value({
              'acting_facility': 'org-a',
              'membership_count': 1,
              'counts': {'open_orders': 0}
            })));

    final summary = await WorklistRepository(client).loadWorklist();
    expect(summary.actingFacility, 'org-a');
    final call = verify(() => client.rpc('api_get_clinician_worklist',
        params: captureAny(named: 'params'))).captured.single as Map<String, dynamic>;
    expect(call['p_organization_id'], 'org-a');
  });

  test('multiple facilities fail closed with an explicit refusal, not a first-row pick', () async {
    final client = _MockClient();
    when(() => client.rpc('api_get_my_facilities')).thenAnswer((_) => _FakeBuilder(Future.value([
          {'organization_id': 'org-a', 'name': 'Clinic A', 'role': 'doctor'},
          {'organization_id': 'org-b', 'name': 'Clinic B', 'role': 'doctor'},
        ])));

    expect(() => WorklistRepository(client).loadWorklist(),
        throwsA(isA<WorklistException>().having((e) => e.toString(), 'message',
            contains('Select one facility'))));
    verifyNever(() => client.rpc('api_get_clinician_worklist',
        params: any(named: 'params')));
  });
}
