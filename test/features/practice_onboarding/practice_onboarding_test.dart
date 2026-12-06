import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/features/auth/presentation/register_screen.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';
import 'package:wumi_health/features/practice_onboarding/data/practice_onboarding_repository.dart';
import 'package:wumi_health/features/practice_onboarding/presentation/practice_onboarding_screens.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

import '../onboarding/w13_test_harness.dart';

void main() {
  test('register offers the solo doctor and dentist paths', () {
    expect(kSelectableSignupRoles, containsAll([kSoloDoctorChoice, kSoloDentistChoice]));
  });

  test('PMDC numbers are normalised like the server does', () {
    expect(normalizePmdcNumber(' 12345-p '), '12345-P');
    expect(normalizePmdcNumber('1234 5-P'), '12345-P');
    expect(normalizePmdcNumber('12-P'), isNull);
    expect(normalizePmdcNumber('ABC'), isNull);
  });

  test('uploads refuse a wrong type or an oversized file before any call', () async {
    final rpc = FakeRpc({});
    final repo = PracticeOnboardingRepository(rpc.call, (b, p, bytes, m) async {});
    await expectLater(
      repo.uploadCredential(kind: 'degree', fileName: 'scan.gif', bytes: Uint8List(10)),
      throwsA(isA<W13Failure>().having((e) => e.code, 'code', 'unsupported_mime')),
    );
    await expectLater(
      repo.uploadCredential(kind: 'degree', fileName: 'scan.pdf', bytes: Uint8List(kCredentialMaxBytes + 1)),
      throwsA(isA<W13Failure>().having((e) => e.code, 'code', 'file_too_large')),
    );
    expect(rpc.calls, isEmpty);
  });

  test('an upload writes to the path the server minted and returns its document id', () async {
    final rpc = FakeRpc({
      'api_create_credential_upload_target': (p) => {
            'document_id': 'doc-1',
            'bucket': 'practitioner-credentials',
            'path': 'uid/doc-1.pdf',
          },
    });
    final writes = <String>[];
    final repo = PracticeOnboardingRepository(rpc.call, (b, p, bytes, m) async => writes.add('$b/$p/$m'));
    final id = await repo.uploadCredential(kind: 'pmdc_certificate', fileName: 'PMDC.PDF', bytes: Uint8List(100));
    expect(id, 'doc-1');
    expect(writes, ['practitioner-credentials/uid/doc-1.pdf/application/pdf']);
    final p = rpc.paramsOf('api_create_credential_upload_target').single;
    expect(p['p_kind'], 'pmdc_certificate');
    expect(p['p_size_bytes'], 100);
  });

  testWidgets('status screen shows the reviewer note and the setup checklist once approved', (tester) async {
    final rpc = FakeRpc({
      'api_get_my_practitioner_onboarding': (p) => {
            'status': 'approved',
            'eligible': true,
            'practice_type': 'dental',
            'setup_checklist': [
              {'key': 'practice', 'done': true},
              {'key': 'hours', 'done': false},
            ],
          },
    });
    await tester.pumpWidget(w13App(
      routes: [GoRoute(path: '/s', builder: (_, _) => const PracticeOnboardingStatusScreen())],
      initialLocation: '/s',
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.w13PoStApprovedTitle), findsOneWidget);
    expect(find.text(l.w13PoSetupPractice), findsOneWidget);
    expect(find.text(l.w13PoSetupHours), findsOneWidget);
    expect(find.byKey(const Key('po_openForm')), findsNothing);
  });

  testWidgets('a needs-info application offers the form again', (tester) async {
    final rpc = FakeRpc({
      'api_get_my_practitioner_onboarding': (p) => {
            'status': 'needs_info',
            'eligible': true,
            'decision_reason': 'Upload a clearer PMDC certificate.',
            'setup_checklist': [],
          },
    });
    await tester.pumpWidget(w13App(
      routes: [GoRoute(path: '/s', builder: (_, _) => const PracticeOnboardingStatusScreen())],
      initialLocation: '/s',
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Upload a clearer PMDC certificate.'), findsOneWidget);
    expect(find.byKey(const Key('po_openForm')), findsOneWidget);
  });
}
