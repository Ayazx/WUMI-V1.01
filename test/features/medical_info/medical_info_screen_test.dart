import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/inline_banner.dart';
import 'package:wumi_health/features/medical_info/data/medical_info_repository.dart';
import 'package:wumi_health/features/medical_info/domain/asserted_fact.dart';
import 'package:wumi_health/features/medical_info/presentation/add_fact_sheet.dart';
import 'package:wumi_health/features/medical_info/presentation/medical_info_screen.dart';
import 'package:wumi_health/features/medical_info/providers/medical_info_provider.dart';
import 'package:wumi_health/features/reference_data/data/coded_catalog_repository.dart';
import 'package:wumi_health/features/reference_data/domain/coded_item.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-04 Task 2 — proves the patient-reported medical-info screen (UI-SPEC §6,
// PAT-02/PAT-05): the loading/empty/error states, the TWO labeled layers, a
// provider row's PAT-05 block + provenance drill-down (NO delete), a self-added
// row's edit/delete affordances, the coded-catalog SEARCH (never a raw code
// field) with the "other / not listed" free-note, and the closed-vocabulary
// AssertedFact.fromJson contract.
//
// Both repositories are mocked (mocktail) so no live Supabase/network call is
// made — mirrors timeline_screen_test.dart's established pattern.

class _MockMedicalInfoRepository extends Mock implements MedicalInfoRepository {}

class _MockCodedCatalogRepository extends Mock
    implements CodedCatalogRepository {}

AssertedFact _providerAllergy() => AssertedFact(
      kind: AssertedFactKind.allergy,
      id: 'prov-1',
      codeSystem: 'urn:wumi:allergen',
      codeCode: 'penicillin',
      codeDisplay: 'Penicillin',
      clinicalStatus: ClinicalStatus.active,
      verificationStatus: VerificationStatus.confirmed,
      note: 'Documented rash.',
      recordedDate: DateTime(2026, 6, 14),
      asserter: AsserterKind.practitioner,
      provenance: const FactProvenance(
        recorderName: 'Dr Ayesha Khan',
        recorderRole: 'doctor',
        facilityName: 'City Clinic',
      ),
    );

AssertedFact _selfAllergy() => AssertedFact(
      kind: AssertedFactKind.allergy,
      id: 'self-1',
      codeSystem: 'urn:wumi:allergen',
      codeCode: 'dust-mite',
      codeDisplay: 'House dust mite',
      clinicalStatus: ClinicalStatus.active,
      verificationStatus: VerificationStatus.unconfirmed,
      note: 'Self-reported.',
      recordedDate: DateTime(2026, 6, 20),
      asserter: AsserterKind.patient,
    );

void main() {
  late _MockMedicalInfoRepository repo;
  late _MockCodedCatalogRepository catalog;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockMedicalInfoRepository();
    catalog = _MockCodedCatalogRepository();
    // Default search stub — an allergen hit for any query.
    when(() => catalog.searchCodes(
          system: any(named: 'system'),
          query: any(named: 'query'),
          errorMessage: any(named: 'errorMessage'),
          limit: any(named: 'limit'),
        )).thenAnswer((_) async => const [
          CodedItem(
            system: 'urn:wumi:allergen',
            code: 'peanut',
            display: 'Peanut',
          ),
        ]);
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        medicalInfoRepositoryProvider.overrideWithValue(repo),
        codedCatalogRepositoryProvider.overrideWithValue(catalog),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const MedicalInfoScreen(),
      ),
    );
  }

  void stubRead({
    List<AssertedFact> provider = const [],
    List<AssertedFact> added = const [],
  }) {
    when(() => repo.loadMedicalInfo(
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer(
      (_) async => MedicalInfoRead(providerRecorded: provider, addedByYou: added),
    );
  }

  group('MedicalInfoScreen — UI-SPEC §6 (Plan 03-04 Task 2)', () {
    testWidgets('shows a loading indicator while the first read resolves',
        (tester) async {
      when(() => repo.loadMedicalInfo(
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return const MedicalInfoRead(providerRecorded: [], addedByYou: []);
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('renders BOTH labeled layers with per-section empty copy',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      stubRead();

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Recorded by your provider'), findsOneWidget);
      expect(find.text('Added by you'), findsWidgets);
      expect(
        find.text('No allergies or conditions recorded by a provider yet.'),
        findsOneWidget,
      );
      expect(find.text("You haven't added anything yet — tap Add."),
          findsOneWidget);
    });

    testWidgets('error state shows the load-error copy + a Retry button',
        (tester) async {
      when(() => repo.loadMedicalInfo(
            errorMessage: any(named: 'errorMessage'),
          )).thenThrow(const MedicalInfoException('boom'));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets(
      'a provider row opens a detail with the PAT-05 block and NO delete',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubRead(provider: [_providerAllergy()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Penicillin'), findsOneWidget);
        await tester.tap(find.text('Penicillin'));
        await tester.pumpAndSettle();

        // PAT-05 integrity block is shown (verbatim shape); provenance is drilled
        // (recorder name); there is NO delete/edit affordance on a provider row.
        expect(find.textContaining('Only they can change it'), findsOneWidget);
        expect(find.textContaining('Dr Ayesha Khan'), findsWidgets);
        expect(find.widgetWithText(TextButton, 'Delete'), findsNothing);
        expect(find.widgetWithText(OutlinedButton, 'Edit'), findsNothing);
      },
    );

    testWidgets(
      'a self-added row shows the self badge + edit/delete affordances',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubRead(added: [_selfAllergy()]);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Added by you · self-reported'), findsWidgets);

        await tester.tap(find.text('House dust mite'));
        await tester.pumpAndSettle();

        // The self-fact detail exposes BOTH an Edit and a Delete.
        expect(find.widgetWithText(OutlinedButton, 'Edit'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Delete'), findsOneWidget);
      },
    );

    testWidgets(
      'the add-allergy sheet searches the catalog (no raw code field) + offers '
      'the other/not-listed free note',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubRead();

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add allergy'));
        await tester.pumpAndSettle();

        // The coded SEARCH field is present + the other/not-listed affordance.
        expect(find.text('Search allergies…'), findsOneWidget);
        expect(find.text("Can't find it? Add it as a note"), findsOneWidget);

        // Typing ≥2 chars queries the catalog and renders a result.
        await tester.enterText(find.byType(TextField).first, 'pea');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        verify(() => catalog.searchCodes(
              system: any(named: 'system'),
              query: any(named: 'query'),
              errorMessage: any(named: 'errorMessage'),
              limit: any(named: 'limit'),
            )).called(greaterThanOrEqualTo(1));
        expect(find.text('Peanut'), findsWidgets);
      },
    );

    testWidgets(
      'F2 — a REFUSED save is said INSIDE the sheet, not in a SnackBar behind '
      'it: the sheet stays open, so a SnackBar renders under the modal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubRead();
        // Concrete enum values rather than `any()`: mocktail needs a registered
        // fallback for an enum-typed named argument, and the sheet always sends
        // these two for an allergy added at the default clinical status.
        when(() => repo.addFact(
              kind: AssertedFactKind.allergy,
              codeSystem: any(named: 'codeSystem'),
              codeCode: any(named: 'codeCode'),
              codeDisplay: any(named: 'codeDisplay'),
              clinicalStatus: ClinicalStatus.active,
              note: any(named: 'note'),
              errorMessage: any(named: 'errorMessage'),
            )).thenThrow(const MedicalInfoException(
          "Couldn't save this right now. Please try again in a moment.",
        ));

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add allergy'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'pea');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peanut').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // The sheet is STILL standing — the failure path deliberately keeps it
        // open so the user can retry. That is precisely why the message may not
        // live in a SnackBar: the modal covers it, and so does the screen's own
        // InlineBanner fallback underneath.
        expect(find.byType(AddFactSheet), findsOneWidget);

        // And the refusal is a child of a banner INSIDE that sheet. Asserting the
        // text alone would pass on the pre-fix build too, because `find.text`
        // matches a SnackBar just as happily as a banner — and occlusion is the
        // one thing a widget test cannot see. The descendant relationship is what
        // makes this row discriminate.
        //
        // It is scoped to the SHEET deliberately: the screen underneath renders
        // the same copy in its own InlineBanner, and that one is exactly the
        // fallback the modal was covering.
        expect(
          find.descendant(
            of: find.byType(AddFactSheet),
            matching: find.descendant(
              of: find.byType(InlineBanner),
              matching: find.text(
                "Couldn't save this right now. Please try again in a moment.",
              ),
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('AssertedFact.fromJson — closed-vocabulary contract (Task 2)', () {
    test('round-trips a known api_get_my_medical_info item shape', () {
      final fact = AssertedFact.fromJson(const {
        'kind': 'allergy',
        'id': 'a-1',
        'code_system': 'urn:wumi:allergen',
        'code_code': 'penicillin',
        'code_display': 'Penicillin',
        'clinical_status': 'active',
        'verification_status': 'confirmed',
        'note': 'Rash.',
        'recorded_date': '2026-06-14T00:00:00.000Z',
        'asserter': 'practitioner',
        'provenance': {
          'recorder_name': 'Dr Khan',
          'recorder_role': 'doctor',
          'facility_name': 'City Clinic',
        },
      });

      expect(fact.kind, AssertedFactKind.allergy);
      expect(fact.asserter, AsserterKind.practitioner);
      expect(fact.isEditable, false);
      expect(fact.clinicalStatus, ClinicalStatus.active);
      expect(fact.provenance?.recorderName, 'Dr Khan');
    });

    test('a patient fact is editable and carries no provenance', () {
      final fact = AssertedFact.fromJson(const {
        'kind': 'condition',
        'id': 'c-1',
        'code_display': 'Asthma',
        'asserter': 'patient',
      });
      expect(fact.asserter, AsserterKind.patient);
      expect(fact.isEditable, true);
      expect(fact.provenance, isNull);
    });

    test('throws StateError on an UNRECOGNIZED asserter (closed vocabulary)', () {
      expect(
        () => AssertedFact.fromJson(const {
          'kind': 'allergy',
          'id': 'x',
          'code_display': 'x',
          'asserter': 'bogus',
        }),
        throwsStateError,
      );
    });

    test('throws StateError on an UNRECOGNIZED clinical_status', () {
      expect(
        () => AssertedFact.fromJson(const {
          'kind': 'allergy',
          'id': 'x',
          'code_display': 'x',
          'asserter': 'patient',
          'clinical_status': 'not-a-status',
        }),
        throwsStateError,
      );
    });
  });

  group('CodedItem — the search-not-free-type primitive (Task 2)', () {
    test('an empty code marks the other/not-listed free note', () {
      const item = CodedItem(system: '', code: '', display: '');
      expect(item.isFreeNote, true);
    });

    test('a real catalog pick is not a free note', () {
      const item = CodedItem(
        system: 'urn:wumi:allergen',
        code: 'peanut',
        display: 'Peanut',
      );
      expect(item.isFreeNote, false);
    });
  });

  group('AddFactMode — the three add surfaces (Task 2)', () {
    test('the three CTAs map to the three modes', () {
      expect(AddFactMode.values, hasLength(3));
      expect(AddFactMode.values, contains(AddFactMode.allergy));
      expect(AddFactMode.values, contains(AddFactMode.condition));
      expect(AddFactMode.values, contains(AddFactMode.bloodGroup));
    });
  });
}
