import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/lab/data/lab_results_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_results_list.dart';
import 'package:wumi_health/features/lab/presentation/lab_results_screen.dart';
import 'package:wumi_health/features/lab/providers/lab_results_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 05-10 — the LAB-03 Results tab (Composition ④) at the render layer
// (LabResultsRepository mocked; no live Supabase): the my-work list renders test +
// App-ID + a report-status chip, a DRAFT row shows Resume ›, and the empty state
// renders when the lab holds no reports.

class _MockLabResultsRepository extends Mock implements LabResultsRepository {}

void main() {
  Widget host(LabResultsRepository repo) => ProviderScope(
        overrides: [labResultsRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const LabResultsScreen(),
        ),
      );

  LabResultsList canned() => LabResultsList.fromRows([
        {
          'id': 'r1',
          'service_request_id': 'o1',
          'patient_app_id': 'WUMI-0007',
          'status': 'registered', // Draft → Resume ›
          'code_display': 'Complete Blood Count',
          'updated_at': '2026-07-12T09:00:00Z',
        },
        {
          'id': 'r2',
          'service_request_id': 'o2',
          'patient_app_id': 'WUMI-0008',
          'status': 'final', // Final → no Resume
          'code_display': 'Lipid Panel',
          'issued_at': '2026-07-12T10:00:00Z',
        },
      ]);

  testWidgets('renders my-work rows: test + App-ID + status chip, Draft shows Resume',
      (tester) async {
    final repo = _MockLabResultsRepository();
    when(() => repo.load(
          statusFilter: any(named: 'statusFilter'),
          search: any(named: 'search'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => canned());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // Both reports render by test name + App-ID.
    expect(find.text('Complete Blood Count'), findsOneWidget);
    expect(find.text('Lipid Panel'), findsOneWidget);
    expect(find.textContaining('WUMI-0007'), findsOneWidget);

    // The status chip renders ON THE ROW — scoped to the row's StatusPill so this proves the ROW
    // renders its status, not merely that the word appears somewhere. The filter chips are
    // ChoiceChips (not StatusPills), so a regression that stopped rendering the row status chip
    // would drop these to findsNothing even though the filter chip still shows "Draft"/"Final"
    // (I-17: the old bare `find.text('Draft'), findsWidgets` couldn't tell the two apart).
    expect(
      find.descendant(of: find.byType(StatusPill), matching: find.text('Draft')),
      findsOneWidget, // the r1 (registered → Draft) ROW status chip
    );
    expect(
      find.descendant(of: find.byType(StatusPill), matching: find.text('Final')),
      findsOneWidget, // the r2 (final) ROW status chip
    );
    expect(find.text('Resume'), findsOneWidget); // only the draft row resumes
  });

  testWidgets('renders the empty state when the lab holds no reports',
      (tester) async {
    final repo = _MockLabResultsRepository();
    when(() => repo.load(
          statusFilter: any(named: 'statusFilter'),
          search: any(named: 'search'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => const LabResultsList.empty());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('No results yet'), findsOneWidget);
    expect(find.text('Resume'), findsNothing);
  });
}
