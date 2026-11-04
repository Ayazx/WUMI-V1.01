import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/lookup/data/clinician_lookup_repository.dart';
import 'package:wumi_health/features/clinician/lookup/domain/patient_lookup_result.dart';
import 'package:wumi_health/features/clinician/lookup/presentation/register_patient_screen.dart';
import 'package:wumi_health/features/clinician/lookup/providers/clinician_lookup_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 04-02 Task 3 (TDD) — proves the provider-registration outcome routing (D4-07):
//   • RegisterResult.fromJson carries the auto-selected claim path (email vs
//     printed_code) + the returned claim code.
//   • ClinicianRegisterNotifier branches: registered → success, already_active →
//     alreadyActive (OPEN existing, never re-claim), cnic_matches_existing_record
//     (unclaimed dup) → duplicateUnclaimed (routes to clinician LOOKUP; the
//     claim probe is the patient's own journey -- S3 / DF-138), else → error.
// The repository is mocked (mocktail) — no live Supabase.

class _MockLookupRepo extends Mock implements ClinicianLookupRepository {}

void main() {
  group('RegisterResult.fromJson — claim-path discriminator', () {
    test('registered + printed_code path (no email)', () {
      final r = RegisterResult.fromJson(const {
        'status': 'registered',
        'patient_id': 'p1',
        'app_id': 'WMH-1',
        'claim_path': 'printed_code',
        'claim_code': '445566',
      });
      expect(r.status, RegisterStatus.registered);
      expect(r.isEmailPath, isFalse);
      expect(r.claimCode, '445566');
      expect(r.appId, 'WMH-1');
    });

    test('registered + email path', () {
      final r = RegisterResult.fromJson(const {
        'status': 'registered',
        'patient_id': 'p1',
        'claim_path': 'email',
        'claim_code': '112233',
      });
      expect(r.isEmailPath, isTrue);
    });

    test('already_active', () {
      final r = RegisterResult.fromJson(const {
        'status': 'already_active',
        'patient_id': 'p2',
      });
      expect(r.status, RegisterStatus.alreadyActive);
      expect(r.patientId, 'p2');
    });
  });

  group('ClinicianRegisterNotifier — outcome routing (D4-07)', () {
    late _MockLookupRepo repo;

    setUp(() => repo = _MockLookupRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        clinicianLookupRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    void stubRegister(Future<RegisterResult> Function() answer) {
      when(() => repo.registerPatient(
            cnic: any(named: 'cnic'),
            givenName: any(named: 'givenName'),
            familyName: any(named: 'familyName'),
            birthDate: any(named: 'birthDate'),
            gender: any(named: 'gender'),
            phone: any(named: 'phone'),
            email: any(named: 'email'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) => answer());
    }

    Future<void> callRegister(ProviderContainer c) =>
        c.read(clinicianRegisterProvider.notifier).register(
              cnic: '9999900003333',
              givenName: 'A',
              familyName: 'B',
              birthDate: DateTime(1990, 1, 1),
              gender: 'female',
              phone: '03001234567',
              email: null,
              errorMessage: 'err',
            );

    test('a registered result → success outcome with the claim path', () async {
      stubRegister(() async => RegisterResult.fromJson(const {
            'status': 'registered',
            'patient_id': 'p1',
            'claim_path': 'printed_code',
            'claim_code': '445566',
          }));
      final c = makeContainer();
      await callRegister(c);
      final s = c.read(clinicianRegisterProvider);
      expect(s.outcome, RegisterOutcome.success);
      expect(s.result?.claimCode, '445566');
    });

    test('an already_active result → alreadyActive (open existing, NOT claim)', () async {
      stubRegister(() async => RegisterResult.fromJson(const {
            'status': 'already_active',
            'patient_id': 'p2',
          }));
      final c = makeContainer();
      await callRegister(c);
      final s = c.read(clinicianRegisterProvider);
      expect(s.outcome, RegisterOutcome.alreadyActive);
      expect(s.result?.patientId, 'p2');
    });

    test('a cnic_matches_existing_record raise → duplicateUnclaimed (claim-probe)', () async {
      stubRegister(() async =>
          throw const ClinicianLookupException('dup', isCnicMatchesExistingRecord: true));
      final c = makeContainer();
      await callRegister(c);
      expect(c.read(clinicianRegisterProvider).outcome,
          RegisterOutcome.duplicateUnclaimed);
    });

    test('a generic failure → error outcome with the message', () async {
      stubRegister(() async => throw const ClinicianLookupException('boom'));
      final c = makeContainer();
      await callRegister(c);
      final s = c.read(clinicianRegisterProvider);
      expect(s.outcome, RegisterOutcome.error);
      expect(s.errorMessage, 'boom');
    });
  });

  group('RegisterPatientScreen — leaving after a successful registration', () {
    testWidgets(
      'F5 — Done with NOTHING to pop GOES to the lookup surface instead of '
      'throwing GoError("There is nothing to pop") out of a sync gesture',
      (tester) async {
        final repo = _MockLookupRepo();
        when(() => repo.registerPatient(
              cnic: any(named: 'cnic'),
              givenName: any(named: 'givenName'),
              familyName: any(named: 'familyName'),
              birthDate: any(named: 'birthDate'),
              gender: any(named: 'gender'),
              phone: any(named: 'phone'),
              email: any(named: 'email'),
              errorMessage: any(named: 'errorMessage'),
              cnicMatchesExistingRecordMessage:
                  any(named: 'cnicMatchesExistingRecordMessage'),
            )).thenAnswer((_) async => RegisterResult.fromJson(const {
              'status': 'registered',
              'patient_id': 'p1',
              'claim_path': 'printed_code',
              'claim_code': '445566',
            }));

        // The DEBUG-JUMP stack: `/clinician/register` is a TOP-LEVEL route the
        // debug menu enters with `context.go`, so exactly ONE page is on the
        // stack and there is nothing to pop.
        final router = GoRouter(
          initialLocation: RouteNames.clinicianRegisterPatient,
          routes: [
            GoRoute(
              path: RouteNames.clinicianPatientLookup,
              builder: (_, _) => const Scaffold(body: Text('PATIENT LOOKUP')),
            ),
            GoRoute(
              path: RouteNames.clinicianRegisterPatient,
              builder: (_, _) => const RegisterPatientScreen(),
            ),
          ],
        );

        await tester.pumpWidget(ProviderScope(
          overrides: [
            clinicianLookupRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();

        // Drive the notifier rather than re-typing the whole form: the screen's
        // own `ref.listen` is what raises the success dialog, and that listener
        // is the path under test.
        final container =
            ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
        await container.read(clinicianRegisterProvider.notifier).register(
              cnic: '9999900003333',
              givenName: 'A',
              familyName: 'B',
              birthDate: DateTime(1990, 1, 1),
              gender: 'female',
              phone: '03001234567',
              errorMessage: 'err',
            );
        await tester.pumpAndSettle();
        expect(find.text('Patient registered'), findsOneWidget);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // Pre-fix this tap ran a bare `context.pop()` on an empty back stack. In
        // go_router 17.3.0 that THROWS, and because the handler is synchronous
        // the throw surfaces to the user as an error screen rather than being
        // swallowed. Landing on the lookup surface is what proves the guard.
        expect(tester.takeException(), isNull);
        expect(find.text('PATIENT LOOKUP'), findsOneWidget);
      },
    );
  });
}
