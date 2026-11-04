import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/domain/free_slot.dart';
import 'package:wumi_health/features/appointments/presentation/widgets/slot_taken_recovery_card.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

/// Direct coverage for the D7-13 race-loser recovery card.
///
/// Before the 07-16 close this widget had **zero** direct tests anywhere in the
/// repo, and one of its three shipped bodies — the empty one — was exercised by
/// nothing at all. That body is also where the defect lived: `next_free` is
/// always same-day (`authz.advisory_next_free` derives ONE facility date at
/// `…0117:162`), so "no same-day alternatives" was being rendered as "there are
/// no other open times we can offer right now" even when the horizon held an
/// opening the next morning.
const String kZone = 'Asia/Karachi';

FreeSlot _slot(int day, int hour, int minute) => FreeSlot(
      // 2026-07-27 04:00Z == 09:00 in Asia/Karachi (UTC+5).
      start: DateTime.utc(2026, 7, day, hour - 5, minute),
      end: DateTime.utc(2026, 7, day, hour - 5, minute + 20),
      timezone: kZone,
      slotMinutes: 20,
      taken: false,
    );

Future<void> _pump(
  WidgetTester tester, {
  required List<FreeSlot> alternatives,
  FreeSlot? nextBeyondDay,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SlotTakenRecoveryCard(
          takenSlotStart: DateTime.utc(2026, 7, 27, 4),
          timezone: kZone,
          alternatives: alternatives,
          nextBeyondDay: nextBeyondDay,
          onPick: (_) {},
          onSeeAllTimes: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('SlotTakenRecoveryCard — the three empties of surface 7', () {
    testWidgets('same-day alternatives → the ordinary body, rows offered',
        (tester) async {
      await _pump(tester, alternatives: [_slot(27, 9, 20), _slot(27, 9, 40)]);

      expect(find.text('That time was just taken'), findsOneWidget);
      expect(find.textContaining('Here are the next free times'), findsOneWidget);
      expect(find.text('See all times'), findsOneWidget);
    });

    testWidgets(
        'NO same-day slots but the horizon has one → says the DAY is full and '
        'offers it, never "nothing"', (tester) async {
      await _pump(
        tester,
        alternatives: const <FreeSlot>[],
        nextBeyondDay: _slot(29, 9, 0),
      );

      // The defect this test exists for: the patient must NOT be told there is
      // nothing when there demonstrably is something.
      expect(
        find.textContaining('no other open times'),
        findsNothing,
        reason: 'the horizon holds an opening on the 29th, so the '
            '"nothing left" copy is a false statement here',
      );
      expect(find.textContaining('is now full'), findsOneWidget);
      // …and the opening is offered as a one-tap row, carrying its own day.
      expect(find.textContaining('29 Jul'), findsOneWidget);
    });

    testWidgets('nothing same-day AND nothing in the horizon → the honest '
        '"nothing left" body, and still not a dead end', (tester) async {
      await _pump(tester, alternatives: const <FreeSlot>[]);

      expect(find.textContaining('no other open times'), findsOneWidget);
      expect(find.textContaining('is now full'), findsNothing);
      // The card is never a dead end even with nothing to offer (UI-SPEC
      // surface 7: "Never a dead end, never a snackbar").
      expect(find.text('See all times'), findsOneWidget);
    });

    testWidgets('a reschedule loser is told the ORIGINAL is still booked',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SlotTakenRecoveryCard(
              takenSlotStart: DateTime.utc(2026, 7, 27, 4),
              timezone: kZone,
              alternatives: const <FreeSlot>[],
              originalStillBooked: true,
              onPick: (_) {},
              onSeeAllTimes: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('still booked'), findsOneWidget);
    });
  });
}
