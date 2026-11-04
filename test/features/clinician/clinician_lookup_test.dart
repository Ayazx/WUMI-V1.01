import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/inline_banner.dart';
import 'package:wumi_health/features/clinician/lookup/data/clinician_lookup_repository.dart';
import 'package:wumi_health/features/clinician/lookup/domain/patient_lookup_result.dart';
import 'package:wumi_health/features/clinician/lookup/presentation/patient_lookup_screen.dart'
    show showTreatmentOpenSheet;
import 'package:wumi_health/features/clinician/lookup/providers/clinician_lookup_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 04-02 Task 2 (TDD) — proves the ENC-01 lookup spine at the logic layer:
//   • PatientLookupResult.fromJson carries the claim_state discriminator + honest
//     identity getters (displayName / initials for the avatar).
//   • TreatmentOpen.fromJson parses the non-circular bootstrap return.
//   • ClinicianLookupNotifier branches found → found, found=false → notFound, a
//     failure → error, and open() surfaces the api_start_treatment_encounter return
//     (NO outbox branch — clinical writes are online-only, D4-32).
// The repository is mocked (mocktail) — no live Supabase / camera.

class _MockLookupRepo extends Mock implements ClinicianLookupRepository {}

void main() {
  group('PatientLookupResult.fromJson — identity + claim_state (ENC-01)', () {
    test('parses a found UNCLAIMED patient', () {
      final r = PatientLookupResult.fromJson(const {
        'found': true,
        'patient_id': 'b4000000-0000-0000-0000-000000000001',
        'app_id': 'WMH-ABC1234',
        'given_name': 'Unclaimed',
        'family_name': 'LookupTarget',
        'gender': 'female',
        'birth_date': '1992-03-04',
        'photo_path': null,
        'claim_state': 'unclaimed',
      });
      expect(r.found, isTrue);
      expect(r.isUnclaimed, isTrue);
      expect(r.isAlreadyActive, isFalse);
      expect(r.displayName, 'Unclaimed LookupTarget');
      expect(r.initials, 'UL');
      expect(r.patientId, 'b4000000-0000-0000-0000-000000000001');
      expect(r.birthDate, DateTime(1992, 3, 4));
    });

    test('parses a found ALREADY-ACTIVE (claimed) patient', () {
      final r = PatientLookupResult.fromJson(const {
        'found': true,
        'patient_id': 'x',
        'given_name': 'Claimed',
        'family_name': 'Target',
        'claim_state': 'already_active',
      });
      expect(r.isAlreadyActive, isTrue);
      expect(r.isUnclaimed, isFalse);
    });

    test('parses a not-found result (found=false) without crashing on nulls', () {
      final r = PatientLookupResult.fromJson(const {'found': false});
      expect(r.found, isFalse);
      expect(r.patientId, isNull);
      expect(r.initials, '?');
    });
  });

  group('TreatmentOpen.fromJson — the non-circular bootstrap return', () {
    test('parses encounter_id / correlation_id / record', () {
      final o = TreatmentOpen.fromJson(const {
        'encounter_id': 'ec-1',
        'correlation_id': 'corr-1',
        'record': {'given_name': 'Unclaimed', 'app_id': 'WMH-1'},
      });
      expect(o.encounterId, 'ec-1');
      expect(o.correlationId, 'corr-1');
      expect(o.record['given_name'], 'Unclaimed');
    });
  });

  group('ClinicianLookupNotifier — lookup + open branching (no outbox)', () {
    late _MockLookupRepo repo;

    setUp(() => repo = _MockLookupRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        clinicianLookupRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('a found CNIC lookup moves status → found with the result', () async {
      when(() => repo.lookupByCnic(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const PatientLookupResult(
                found: true,
                patientId: 'p1',
                givenName: 'A',
                familyName: 'B',
                claimState: 'unclaimed',
              ));
      final c = makeContainer();
      await c
          .read(clinicianLookupProvider.notifier)
          .lookupByCnic('7777700001111', errorMessage: 'err');
      final s = c.read(clinicianLookupProvider);
      expect(s.status, LookupStatus.found);
      expect(s.result?.patientId, 'p1');
    });

    test('a not-found CNIC lookup moves status → notFound', () async {
      when(() => repo.lookupByCnic(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const PatientLookupResult(found: false));
      final c = makeContainer();
      await c
          .read(clinicianLookupProvider.notifier)
          .lookupByCnic('0000000000000', errorMessage: 'err');
      expect(c.read(clinicianLookupProvider).status, LookupStatus.notFound);
    });

    test('a lookup failure moves status → error with the message', () async {
      when(() => repo.lookupByCnic(any(), errorMessage: any(named: 'errorMessage')))
          .thenThrow(const ClinicianLookupException('lookup failed'));
      final c = makeContainer();
      await c
          .read(clinicianLookupProvider.notifier)
          .lookupByCnic('7777700001111', errorMessage: 'err');
      final s = c.read(clinicianLookupProvider);
      expect(s.status, LookupStatus.error);
      expect(s.errorMessage, 'lookup failed');
    });

    test('open() returns the TreatmentOpen from api_start_treatment_encounter', () async {
      when(() => repo.startTreatmentEncounter(
            patientId: any(named: 'patientId'),
            organizationId: any(named: 'organizationId'),
            purpose: any(named: 'purpose'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) async => TreatmentOpen.fromJson(const {
            'encounter_id': 'ec1',
            'correlation_id': 'c1',
            'record': {'given_name': 'A'},
          }));
      final c = makeContainer();
      final open = await c
          .read(clinicianLookupProvider.notifier)
          .open(patientId: 'p1', purpose: 'treatment', errorMessage: 'err');
      expect(open.encounterId, 'ec1');
    });

    test('open() throws ClinicianLookupException on failure (DF-56 contract — the '
        'caller gets the typed error directly, never a swallowed null)', () async {
      when(() => repo.startTreatmentEncounter(
            patientId: any(named: 'patientId'),
            organizationId: any(named: 'organizationId'),
            purpose: any(named: 'purpose'),
            errorMessage: any(named: 'errorMessage'),
          )).thenThrow(const ClinicianLookupException('open failed'));
      final c = makeContainer();
      await expectLater(
        () => c
            .read(clinicianLookupProvider.notifier)
            .open(patientId: 'p1', purpose: 'treatment', errorMessage: 'err'),
        throwsA(isA<ClinicianLookupException>()
            .having((e) => e.message, 'message', 'open failed')),
      );
    });

    // DF-56 REGRESSION — the worklist row opens a record WITHOUT `watch`ing this
    // autoDispose notifier, so Riverpod disposes it DURING the RPC's async gap. The
    // old code's `if (!ref.mounted) return null` then DROPPED the already-committed,
    // successful open into the generic "couldn't look up this patient" error path.
    // A successful open MUST reach the caller even when the notifier is disposed
    // mid-flight. This test FAILS on the pre-fix code and PASSES on the fix.
    test('open() delivers the successful TreatmentOpen even if the notifier is '
        'disposed mid-await (DF-56 regression)', () async {
      final completer = Completer<TreatmentOpen>();
      when(() => repo.startTreatmentEncounter(
            patientId: any(named: 'patientId'),
            organizationId: any(named: 'organizationId'),
            purpose: any(named: 'purpose'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) => completer.future);
      final c = makeContainer();
      final future = c
          .read(clinicianLookupProvider.notifier)
          .open(patientId: 'p1', purpose: 'treatment', errorMessage: 'err');
      // Dispose the notifier while the RPC is still in flight (the worklist path:
      // nothing keeps this autoDispose provider alive across the await).
      c.invalidate(clinicianLookupProvider);
      // The RPC then succeeds server-side AFTER disposal.
      completer.complete(TreatmentOpen.fromJson(const {
        'encounter_id': 'ec1',
        'correlation_id': 'c1',
        'record': {'given_name': 'A'},
      }));
      final open = await future;
      expect(open.encounterId, 'ec1');
    });
  });

  group('showTreatmentOpenSheet — the purpose-of-use sheet (D4-10)', () {
    testWidgets(
      'F3 — a REFUSED open is said INSIDE the sheet, not in a SnackBar behind '
      'it: only success pops the sheet, so a SnackBar renders under the modal',
      (tester) async {
        final repo = _MockLookupRepo();
        when(() => repo.startTreatmentEncounter(
              patientId: any(named: 'patientId'),
              organizationId: any(named: 'organizationId'),
              purpose: any(named: 'purpose'),
              errorMessage: any(named: 'errorMessage'),
            )).thenThrow(const ClinicianLookupException(
          "Couldn't open this record right now. Check your connection and try again.",
        ));

        const result = PatientLookupResult(
          found: true,
          patientId: 'p-1',
          givenName: 'Unclaimed',
          familyName: 'LookupTarget',
          claimState: 'unclaimed',
        );

        // The sheet is a SHARED surface reached from both the lookup and the scan
        // screens, so it is opened the way both of them open it.
        await tester.pumpWidget(ProviderScope(
          overrides: [
            clinicianLookupRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        showTreatmentOpenSheet(context, ref, result),
                    child: const Text('OPEN SHEET'),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('OPEN SHEET'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open record'));
        await tester.pumpAndSettle();

        // The sheet is STILL standing — only success pops it. That is precisely
        // why the message may not live in a SnackBar: the modal covers it.
        expect(find.text('Why are you accessing this record?'), findsOneWidget);

        // And the refusal is a child of the banner INSIDE that sheet. Asserting
        // the text alone would pass on the pre-fix build too, because `find.text`
        // matches a SnackBar just as happily as a banner — and occlusion is the
        // one thing a widget test cannot see.
        expect(
          find.descendant(
            of: find.byType(InlineBanner),
            matching: find.text(
              "Couldn't open this record right now. "
              'Check your connection and try again.',
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
