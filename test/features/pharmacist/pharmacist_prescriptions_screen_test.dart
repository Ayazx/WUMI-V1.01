import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/pharmacist/data/pharmacy_prescriptions_repository.dart';
import 'package:wumi_health/features/pharmacist/domain/pharmacy_prescriptions_list.dart';
import 'package:wumi_health/features/pharmacist/presentation/pharmacist_prescriptions_screen.dart';
import 'package:wumi_health/features/pharmacist/providers/pharmacy_prescriptions_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 06-12 — the RX-04 Prescriptions tab (Composition ④) at the render layer
// (PharmacyPrescriptionsRepository mocked; no live Supabase): the my-work list renders
// the drug + App-ID + a status chip, a Partially-filled row shows Resume ›, and the
// empty state renders when the pharmacy holds no claimed scripts.

class _MockRepo extends Mock implements PharmacyPrescriptionsRepository {}

void main() {
  Widget host(PharmacyPrescriptionsRepository repo) => ProviderScope(
        overrides: [
          pharmacyPrescriptionsRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const PharmacistPrescriptionsScreen(),
        ),
      );

  PharmacyPrescriptionsList canned() => PharmacyPrescriptionsList.fromRows([
        {
          'id': 'rx1',
          'patient_app_id': 'WMH-4471001',
          'lane': 'partially_filled', // → Resume ›
          'status': 'active',
          'medication_code_display': 'Ciprofloxacin 500 mg',
          'dispense_quantity': 14,
          'dispense_unit': 'tablet',
          'dispensed_so_far': 8,
        },
        {
          'id': 'rx2',
          'patient_app_id': 'WMH-4455002',
          'lane': 'dispensed', // → no Resume
          'status': 'completed',
          'medication_code_display': 'Metformin 500 mg',
          'dispense_count': 2,
        },
      ]);

  testWidgets(
      'renders my-work rows: drug + App-ID + status chip; Partially-filled shows Resume',
      (tester) async {
    final repo = _MockRepo();
    // Default filter is Pending; return the same canned page regardless of lane so
    // both rows render for the assertion.
    when(() => repo.load(
          laneFilter: any(named: 'laneFilter'),
          search: any(named: 'search'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => canned());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // Both scripts render by drug name (revealed — these are claimed).
    expect(find.text('Ciprofloxacin 500 mg'), findsOneWidget);
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(find.textContaining('WMH-4471001'), findsOneWidget);
    // The partial-fill balance sub-line ("8 of 14 tablet").
    expect(find.textContaining('8 of 14'), findsOneWidget);
    // The open-ended dispense counter ("Dispensed 2×").
    expect(find.textContaining('Dispensed 2'), findsOneWidget);

    // The status chip renders ON THE ROW (scoped to the row's StatusPill so this
    // proves the ROW status renders, not merely that the word appears somewhere; the
    // filter chips are ChoiceChips, not StatusPills).
    expect(
      find.descendant(
          of: find.byType(StatusPill),
          matching: find.text('Partially filled')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: find.byType(StatusPill), matching: find.text('Dispensed')),
      findsOneWidget,
    );
    expect(find.text('Resume'), findsOneWidget); // only the partial row resumes
  });

  testWidgets('renders the empty state when the pharmacy holds no scripts',
      (tester) async {
    final repo = _MockRepo();
    when(() => repo.load(
          laneFilter: any(named: 'laneFilter'),
          search: any(named: 'search'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => const PharmacyPrescriptionsList.empty());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('No prescriptions yet'), findsOneWidget);
    expect(find.text('Resume'), findsNothing);
  });
}
