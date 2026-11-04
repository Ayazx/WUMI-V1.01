// ════════════════════════════════════════════════════════════════════════════
// APPOINTMENT WIDGET LAYOUT — text scaling and tap targets (batch misc-3).
// ════════════════════════════════════════════════════════════════════════════
// Two defects that a normal widget test cannot see, because the default test
// surface is 800x600 at scale 1.0 — wider and smaller-typed than any real
// Android phone:
//
//   • `DateStrip` pinned its cross axis at a fixed 76dp while a horizontal
//     ListView passes a TIGHT constraint to every child, so each date square had
//     no room to grow. Measured pre-fix on a 360dp surface: a 4.0px RenderFlex
//     overflow at textScale 1.3 (a stock Pixel "Font size" step) and 16px at
//     1.6 — a WCAG 1.4.4 AA failure. 76/56 are now FLOORS that scale.
//
//   • `BookingForSelector`'s failed-read retry was a ~24dp bare InkWell over
//     caption text with no button semantics — half the project's own 48dp
//     QUAL-01 / WCAG 2.5.5 floor, on the ONLY recovery path from a failed
//     dependent read.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/presentation/widgets/booking_for_selector.dart';
import 'package:wumi_health/features/appointments/presentation/widgets/date_strip.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  void surface(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget host(Widget child, {double scale = 1.0}) => MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en')],
      home: Scaffold(body: child),
    ),
  );

  // Facility-local calendar-date identity tokens, exactly as the screen passes.
  final days = List<DateTime>.generate(
    14,
    (i) => DateTime.utc(2026, 8, 1).add(Duration(days: i)),
  );

  group('DateStrip', () {
    for (final scale in <double>[1.0, 1.15, 1.3, 1.6, 2.0]) {
      testWidgets('does not overflow at textScale $scale', (tester) async {
        surface(tester);
        await tester.pumpWidget(
          host(
            Column(
              children: [
                DateStrip(
                  days: days,
                  selected: days[2],
                  today: days.first,
                  unavailable: {days[4]},
                  onSelected: (_) {},
                ),
              ],
            ),
            scale: scale,
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull, reason: 'scale $scale');
        expect(find.byType(DateStrip), findsOneWidget);
      });
    }

    testWidgets('the square grows with the font size instead of clipping', (
      tester,
    ) async {
      Future<double> squareHeight(double scale) async {
        await tester.pumpWidget(
          host(
            Column(
              children: [
                DateStrip(
                  days: days,
                  selected: days[2],
                  today: days.first,
                  unavailable: const {},
                  onSelected: (_) {},
                ),
              ],
            ),
            scale: scale,
          ),
        );
        await tester.pump();
        return tester.getSize(find.byType(ListView)).height;
      }

      surface(tester);
      final base = await squareHeight(1.0);
      final scaled = await squareHeight(1.6);

      expect(base, 76);
      expect(scaled, greaterThan(base));
    });

    testWidgets('an unavailable day is non-selectable, never a dead tap', (
      tester,
    ) async {
      surface(tester);
      var selected = 0;
      await tester.pumpWidget(
        host(
          Column(
            children: [
              DateStrip(
                days: days,
                selected: days.first,
                today: days.first,
                unavailable: {days[4]},
                onSelected: (_) => selected++,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('5'));
      expect(selected, 0);
    });
  });

  group('BookingForSelector', () {
    testWidgets(
      'the failed-read retry is a >=48dp button with button semantics',
      (tester) async {
        surface(tester);
        var retried = 0;

        await tester.pumpWidget(
          host(
            BookingForSelector(
              subjects: null,
              selected: null,
              failed: true,
              onRetry: () => retried++,
              onSelected: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);

        final retry = find.byType(TextButton);
        expect(retry, findsOneWidget);
        expect(tester.getSize(retry).height, greaterThanOrEqualTo(48.0));

        // The bare InkWell this replaced carried no role at all.
        expect(tester.getSemantics(retry).flagsCollection.isButton, isTrue);

        await tester.tap(retry);
        expect(retried, 1);
      },
    );

    testWidgets('a healthy read shows no retry line at all', (tester) async {
      surface(tester);
      await tester.pumpWidget(
        host(
          BookingForSelector(
            subjects: null,
            selected: null,
            onSelected: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(TextButton), findsNothing);
    });
  });
}
