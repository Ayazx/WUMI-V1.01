import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/reports/data/reports_repository.dart';
import 'package:wumi_health/features/reports/domain/report_attachment.dart';
import 'package:wumi_health/features/reports/presentation/reports_list_screen.dart';
import 'package:wumi_health/features/reports/providers/reports_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-06 Task 2 — proves the Reports list (UI-SPEC §3, PAT-04): the
// loading/empty/error states with verbatim copy, a row exposing Open +
// Download-for-offline actions, the open flow calling the repo (signed-URL → OS
// viewer → in-app fallback ONLY on a no-app result), and the closed-vocabulary
// ReportAttachment.fromJson contract (StateError on a malformed row). The
// repository is mocked (mocktail) so no live Supabase/network call is made —
// mirrors trends_hub_screen_test.dart's established pattern.

class _MockReportsRepository extends Mock implements ReportsRepository {}

class _FakeReportAttachment extends Fake implements ReportAttachment {}

ReportAttachment _pdfReport() => ReportAttachment(
      id: 'af000000-0000-0000-0000-0000000000d1',
      title: 'HbA1c lab report',
      mime: 'application/pdf',
      sizeBytes: 84213,
      createdAt: DateTime(2026, 6, 5),
    );

ReportAttachment _pngReport() => ReportAttachment(
      id: 'af000000-0000-0000-0000-0000000000d2',
      title: 'CBC report scan',
      mime: 'image/png',
      sizeBytes: 41027,
      createdAt: DateTime(2026, 5, 20),
    );

void main() {
  late _MockReportsRepository repo;

  setUpAll(() {
    registerFallbackValue(_FakeReportAttachment());
  });

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockReportsRepository();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const ReportsListScreen(),
      ),
    );
  }

  void stubReports(List<ReportAttachment> items) {
    when(() => repo.loadReports(errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => items);
  }

  group('ReportsListScreen — UI-SPEC §3 (Plan 03-06 Task 2)', () {
    testWidgets('shows a loading indicator while the first read resolves',
        (tester) async {
      when(() => repo.loadReports(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return const [];
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('empty state shows the verbatim reports copy', (tester) async {
      stubReports(const []);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "No reports yet — they'll appear here once a lab or clinic "
          'publishes one for you.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('loaded state renders a row per report with the title + size',
        (tester) async {
      stubReports([_pdfReport(), _pngReport()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('HbA1c lab report'), findsOneWidget);
      expect(find.text('CBC report scan'), findsOneWidget);
      // The row meta line carries a human size (base-1000; ≥10 → no decimal).
      expect(find.textContaining('84 KB'), findsOneWidget);
    });

    testWidgets('a row exposes Open + Download-for-offline actions',
        (tester) async {
      stubReports([_pdfReport()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Open the row's overflow menu (Material Symbols icon).
      await tester.tap(find.byIcon(Symbols.more_vert).first);
      await tester.pumpAndSettle();

      expect(find.text('Open report'), findsOneWidget);
      expect(find.text('Download for offline'), findsOneWidget);
    });

    testWidgets('the open flow calls the repo signed-URL/open path (mock)',
        (tester) async {
      stubReports([_pdfReport()]);
      // The OS viewer took the file → no in-app fallback pushed.
      when(() => repo.openReport(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => ReportOpenResult(
                ReportOpenOutcome.openedInOsViewer,
                File('unused'),
              ));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Tapping the row drives the open flow.
      await tester.tap(find.text('HbA1c lab report'));
      await tester.pumpAndSettle();

      verify(() =>
              repo.openReport(any(), errorMessage: any(named: 'errorMessage')))
          .called(1);
    });

    testWidgets('an open failure surfaces the verbatim report-open error copy',
        (tester) async {
      stubReports([_pdfReport()]);
      when(() => repo.openReport(any(), errorMessage: any(named: 'errorMessage')))
          .thenThrow(const ReportsException(
        "Couldn't open this file. The link may have expired — pull to "
        'refresh, then try again.',
      ));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('HbA1c lab report'));
      await tester.pump(); // let the snack bar appear
      await tester.pump();

      expect(
        find.text(
          "Couldn't open this file. The link may have expired — pull to "
          'refresh, then try again.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('error state shows the load-error copy + a Retry button',
        (tester) async {
      when(() => repo.loadReports(errorMessage: any(named: 'errorMessage')))
          .thenThrow(const ReportsException('boom'));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Couldn't load your reports. Check your connection and tap Retry.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('ReportAttachment.fromJson — closed-vocabulary contract', () {
    test('parses a well-formed row', () {
      final r = ReportAttachment.fromJson({
        'id': 'af000000-0000-0000-0000-0000000000d1',
        'title': 'HbA1c lab report',
        'mime': 'application/pdf',
        'size_bytes': 84213,
        'created_at': '2026-06-05T00:00:00Z',
      });
      expect(r.id, 'af000000-0000-0000-0000-0000000000d1');
      expect(r.isPdf, isTrue);
      expect(r.isImage, isFalse);
      expect(r.fileExtension, 'pdf');
    });

    test('throws StateError on a malformed row missing the required id', () {
      expect(
        () => ReportAttachment.fromJson({'title': 'no id here'}),
        throwsA(isA<StateError>()),
      );
    });

    test('an image mime drives isImage + the png extension', () {
      final r = ReportAttachment.fromJson({
        'id': 'x',
        'title': 'scan',
        'mime': 'image/png',
      });
      expect(r.isImage, isTrue);
      expect(r.fileExtension, 'png');
    });
  });
}
