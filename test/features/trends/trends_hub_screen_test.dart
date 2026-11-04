import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/trends/data/trends_repository.dart';
import 'package:wumi_health/features/trends/domain/trend_series.dart';
import 'package:wumi_health/features/trends/presentation/trends_hub_screen.dart';
import 'package:wumi_health/features/trends/providers/trends_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-05 Task 2 — proves the trends hub (UI-SPEC §4, PAT-03): the
// loading/insufficient-data/error/offline states, the vitals grid + featured
// fl_chart detail, the range control switching the series, the out-of-range
// SHAPE marker (not colour-only), and the closed-vocabulary TrendSummary.fromJson
// contract. The repository is mocked (mocktail) so no live Supabase/network call
// is made — mirrors medical_info_screen_test.dart's established pattern.

class _MockTrendsRepository extends Mock implements TrendsRepository {}

// A heart-rate summary with an in-band latest reading + a 2-point spark.
TrendSummary _hrSummary() => TrendSummary(
      codeCode: '8867-4',
      codeDisplay: 'Heart rate',
      valueUnit: 'beats/min',
      readingCount: 2,
      latestValue: 76,
      normalLow: 60,
      normalHigh: 100,
      recentPoints: [
        TrendPoint(occurredAt: DateTime(2026, 3, 7), value: 82),
        TrendPoint(occurredAt: DateTime(2026, 6, 5), value: 76),
      ],
    );

// A systolic-BP summary whose LATEST reading (128) is OUT of the 90–120 band.
TrendSummary _bpSummary() => TrendSummary(
      codeCode: '8480-6',
      codeDisplay: 'Systolic blood pressure',
      valueUnit: 'mmHg',
      readingCount: 2,
      latestValue: 128,
      normalLow: 90,
      normalHigh: 120,
      recentPoints: [
        TrendPoint(occurredAt: DateTime(2026, 3, 7), value: 138),
        TrendPoint(occurredAt: DateTime(2026, 6, 5), value: 128),
      ],
    );

TrendSeries _hrSeries() => TrendSeries(
      codeCode: '8867-4',
      valueUnit: 'beats/min',
      points: [
        TrendPoint(occurredAt: DateTime(2026, 3, 7), value: 82),
        TrendPoint(occurredAt: DateTime(2026, 6, 5), value: 76),
      ],
      normalLow: 60,
      normalHigh: 100,
      low: 76,
      avg: 79,
      high: 82,
    );

// A BP series with an out-of-range point (138 > 120) for the shape-marker test.
TrendSeries _bpSeries() => TrendSeries(
      codeCode: '8480-6',
      valueUnit: 'mmHg',
      points: [
        TrendPoint(occurredAt: DateTime(2026, 3, 7), value: 138),
        TrendPoint(occurredAt: DateTime(2026, 6, 5), value: 128),
      ],
      normalLow: 90,
      normalHigh: 120,
      low: 128,
      avg: 133,
      high: 138,
    );

void main() {
  late _MockTrendsRepository repo;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockTrendsRepository();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        trendsRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const TrendsHubScreen(),
      ),
    );
  }

  void stubTrends(List<TrendSummary> summaries) {
    when(() => repo.loadTrends(errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => summaries);
  }

  void stubSeries(TrendSeries series) {
    when(() => repo.loadSeries(
          code: any(named: 'code'),
          unit: any(named: 'unit'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => series);
  }

  group('TrendsHubScreen — UI-SPEC §4 (Plan 03-05 Task 2)', () {
    testWidgets('shows a loading indicator while the first read resolves',
        (tester) async {
      when(() => repo.loadTrends(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return const [];
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('insufficient-data state shows the verbatim copy', (tester) async {
      stubTrends(const []);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Need at least 2 readings to show a trend. As your vitals and '
          'results build up, graphs appear here.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('loaded state renders the vitals grid + a featured fl_chart',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      stubTrends([_hrSummary()]);
      stubSeries(_hrSeries());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The metric label appears (grid card + featured header).
      expect(find.text('Heart rate'), findsWidgets);
      // A real fl_chart renders (the grid dot-free sparkline and/or the detail).
      expect(find.byType(LineChart), findsWidgets);
      // The featured detail shows the low/avg/high stats + Readings list.
      expect(find.text('Readings'), findsOneWidget);
      expect(find.text('Average'), findsOneWidget);
    });

    testWidgets('error state shows the load-error copy + a Retry button',
        (tester) async {
      when(() => repo.loadTrends(errorMessage: any(named: 'errorMessage')))
          .thenThrow(const TrendsException('boom'));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Couldn't load your trends. Check your connection and tap Retry.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('offline (repo throws TrendsException) surfaces the error state, never a raw error',
        (tester) async {
      // The repo maps a connectivity failure to TrendsException (WR-03); the hub
      // renders its calm error state, not an unhandled exception.
      when(() => repo.loadTrends(errorMessage: any(named: 'errorMessage')))
          .thenThrow(const TrendsException('offline'));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the range control switches the detail series (client-side)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      stubTrends([_hrSummary()]);
      stubSeries(_hrSeries());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Tapping a different range (1Y) is a client-side window change — no
      // additional loadSeries call, and the chart stays rendered.
      final oneYear = find.text('1Y');
      expect(oneYear, findsOneWidget);
      await tester.tap(oneYear);
      await tester.pumpAndSettle();

      expect(find.byType(LineChart), findsWidgets);
      // loadSeries was called once (initial feature) — the range change did not
      // re-query (it windows the already-loaded series).
      verify(() => repo.loadSeries(
            code: any(named: 'code'),
            unit: any(named: 'unit'),
            errorMessage: any(named: 'errorMessage'),
          )).called(1);
    });

    testWidgets(
      'an out-of-range reading renders the abnormal SHAPE marker (square, not colour-only)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 2000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        stubTrends([_bpSummary()]);
        stubSeries(_bpSeries());

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Find the featured detail's LineChart (dots enabled) and assert its
        // dot painter returns a SQUARE for the out-of-range point (138 > 120)
        // and a CIRCLE for the in-range point (128 is out too here — both are
        // out of the 90–120 band, so both are squares; at least one square
        // proves the SHAPE marker, never colour-only).
        final charts = tester.widgetList<LineChart>(find.byType(LineChart));
        final detailChart = charts.firstWhere(
          (c) => c.data.lineBarsData.isNotEmpty &&
              (c.data.lineBarsData.first.dotData.show),
          orElse: () => charts.first,
        );
        final bar = detailChart.data.lineBarsData.first;
        final spots = bar.spots;
        // The out-of-range spot (value 138) must paint as a FlDotSquarePainter.
        final oorSpot = spots.firstWhere((s) => s.y > 120);
        final painter = bar.dotData.getDotPainter(oorSpot, 0, bar, 0);
        expect(
          painter,
          isA<FlDotSquarePainter>(),
          reason: 'out-of-range points must use a distinct SHAPE (square), '
              'not colour alone (D3-33 / WCAG 1.4.1)',
        );
      },
    );

    testWidgets('the out-of-range vitals card shows the "Out of range" status chip',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      stubTrends([_bpSummary()]);
      stubSeries(_bpSeries());

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Out of range'), findsWidgets);
    });
  });

  group('TrendSummary.fromJson contract', () {
    test('parses a well-formed row with band bounds + recent points', () {
      final s = TrendSummary.fromJson({
        'code_code': '8867-4',
        'code_display': 'Heart rate',
        'value_unit': 'beats/min',
        'reading_count': 2,
        'latest_value': 76,
        'normal_low': 60,
        'normal_high': 100,
        'recent_points': [
          {'occurred_at': '2026-03-07T00:00:00Z', 'value': 82},
          {'occurred_at': '2026-06-05T00:00:00Z', 'value': 76},
        ],
      });
      expect(s.codeCode, '8867-4');
      expect(s.readingCount, 2);
      expect(s.normalHigh, 100);
      expect(s.recentPoints.length, 2);
      expect(s.latestOutOfBand, isFalse); // 76 is within 60–100
    });

    test('a band-less metric parses with null bounds and is never out-of-band', () {
      final s = TrendSummary.fromJson({
        'code_code': '29463-7',
        'code_display': 'Body weight',
        'value_unit': 'kg',
        'reading_count': 2,
        'latest_value': 81,
        'normal_low': null,
        'normal_high': null,
        'recent_points': [
          {'occurred_at': '2026-03-07T00:00:00Z', 'value': 84},
          {'occurred_at': '2026-06-05T00:00:00Z', 'value': 81},
        ],
      });
      expect(s.normalLow, isNull);
      expect(s.latestOutOfBand, isFalse);
    });

    test('throws StateError on a malformed row (missing code_code)', () {
      expect(
        () => TrendSummary.fromJson({
          'value_unit': 'beats/min',
          'reading_count': 2,
          'latest_value': 76,
        }),
        throwsA(isA<StateError>()),
      );
    });
  });
}
