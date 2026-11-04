import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/presentation/widgets/overbook_reason_sheet.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 07-14 — the D7-05 force-overbook capture (UI-SPEC surface 12).
//
// These are the behaviours the founder scrutinised hardest at the design gate,
// so they are asserted rather than asserted-in-a-doc-comment:
//
//  1. Confirm is GATED until a coded reason is chosen.
//  2. Tapping the gated Confirm SHOWS THE INLINE REASON — never a silent no-op.
//     A disabled `FilledButton` swallows the gesture entirely, which reads as a
//     broken button; the Phase-6 gated-CTA pattern is what this row protects.
//  3. The note is OPTIONAL (the D6-44 precedent: a mandatory free-text box is
//     slower, unsearchable, and gets filled with a full stop).
//  4. TWO copy variants with the PILL MATCHING THE CASE — my first mockup
//     conflated "already booked" with "outside open times" and the founder
//     approved splitting them.
//  5. The Confirm is `primary`, NEVER `errorRed`: overbooking is AUTHORISED, not
//     destructive, and styling it as damage would be a lie about what happens.
//  6. The CODED TOKEN — not the localized label — is what reaches
//     `p_overbook_reason` and therefore the audit log, so a reason recorded in
//     English today is still findable after the app ships in Urdu.

void main() {
  Widget host({
    required OverbookCase overbookCase,
    required void Function(OverbookDecision?) onResult,
  }) =>
      MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  final decision = await showOverbookReasonSheet(
                    context: context,
                    overbookCase: overbookCase,
                    whenLine: '9:00–9:30 AM',
                  );
                  onResult(decision);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold).first))!;

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Scrolls the target into view, THEN taps it.
  ///
  /// Not test sugar — a real finding it protects against a false green: the
  /// sheet's content (advisory card + six coded options + the note field + both
  /// buttons) is TALLER than the 800x600 default test viewport, so a plain
  /// `tap()` silently misses and every assertion after it reads as a behaviour
  /// failure. The sheet is `isScrollControlled` + `SingleChildScrollView`, so a
  /// real user scrolls; the test has to as well.
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('the Confirm is gated on a CODED reason', () {
    testWidgets('it starts disabled', (tester) async {
      OverbookDecision? result;
      await tester.pumpWidget(
        host(
          overbookCase: OverbookCase.slotOccupied,
          onResult: (d) => result = d,
        ),
      );
      await openSheet(tester);

      final l10n = l10nOf(tester);
      final confirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, l10n.overbookConfirmCta),
      );
      expect(confirm.onPressed, isNull);
      expect(result, isNull);
    });

    testWidgets(
        'tapping it while gated SHOWS THE REASON and still books nothing',
        (tester) async {
      OverbookDecision? result;
      await tester.pumpWidget(
        host(
          overbookCase: OverbookCase.slotOccupied,
          onResult: (d) => result = d,
        ),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      // The reason is ABSENT before the tap — otherwise this row would pass
      // against a sheet that simply always shows it.
      expect(find.text(l10n.overbookGateReason), findsNothing);

      await tapVisible(tester, find.text(l10n.overbookConfirmCta));

      // Present after the tap: the gate ANSWERS the gesture.
      expect(find.text(l10n.overbookGateReason), findsOneWidget);
      // …and nothing was booked, so "answers the tap" did not become
      // "accepts the tap".
      expect(result, isNull);
      expect(find.text(l10n.overbookConfirmCta), findsOneWidget);
    });

    testWidgets('choosing a reason ENABLES it and clears the gate line',
        (tester) async {
      await tester.pumpWidget(
        host(overbookCase: OverbookCase.slotOccupied, onResult: (_) {}),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      await tapVisible(tester, find.text(l10n.overbookConfirmCta));
      expect(find.text(l10n.overbookGateReason), findsOneWidget);

      await tapVisible(tester, find.text(l10n.overbookReasonEmergency));

      final confirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, l10n.overbookConfirmCta),
      );
      expect(confirm.onPressed, isNotNull);
      expect(find.text(l10n.overbookGateReason), findsNothing);
    });
  });

  group('what reaches the server', () {
    testWidgets('the CODED TOKEN, with no note typed', (tester) async {
      OverbookDecision? result;
      await tester.pumpWidget(
        host(
          overbookCase: OverbookCase.slotOccupied,
          onResult: (d) => result = d,
        ),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      await tapVisible(tester, find.text(l10n.overbookReasonTravelledFar));
      await tapVisible(tester, find.text(l10n.overbookConfirmCta));

      expect(result, isNotNull);
      expect(result!.reason, OverbookReason.travelledFar);
      // The stable token, NOT "Patient travelled from far". A localized label in
      // the audit column would stop being searchable the day a second locale
      // ships.
      expect(result!.wireValue, 'travelled_far');
      // The note is OPTIONAL and confirming without one is the normal case.
      expect(result!.note, isNull);
    });

    testWidgets('the token FIRST, then the optional note', (tester) async {
      OverbookDecision? result;
      await tester.pumpWidget(
        host(
          overbookCase: OverbookCase.outsideOpenTimes,
          onResult: (d) => result = d,
        ),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      await tapVisible(tester, find.text(l10n.overbookReasonOther));
      await tester.ensureVisible(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  consultant on call  ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(l10n.overbookConfirmCta));

      expect(result!.note, 'consultant on call');
      // Token first and always present, so the column stays queryable
      // (`… LIKE 'other%'`) whatever free text follows.
      expect(result!.wireValue, 'other: consultant on call');
    });

    testWidgets('whitespace-only note is dropped, not stored', (tester) async {
      OverbookDecision? result;
      await tester.pumpWidget(
        host(
          overbookCase: OverbookCase.slotOccupied,
          onResult: (d) => result = d,
        ),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      await tapVisible(tester, find.text(l10n.overbookReasonEmergency));
      await tester.ensureVisible(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(l10n.overbookConfirmCta));

      expect(result!.note, isNull);
      expect(result!.wireValue, 'emergency');
    });
  });

  group('the TWO copy variants, each with its own pill', () {
    testWidgets('an occupied slot says "already booked"', (tester) async {
      await tester.pumpWidget(
        host(overbookCase: OverbookCase.slotOccupied, onResult: (_) {}),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      expect(find.text(l10n.overbookOccupiedTitle), findsOneWidget);
      expect(find.text(l10n.overbookOccupiedPill), findsOneWidget);
      // The OTHER variant must be absent — otherwise the split is cosmetic.
      expect(find.text(l10n.overbookClosedTitle), findsNothing);
      expect(find.text(l10n.overbookClosedPill), findsNothing);
    });

    testWidgets('a closed day says "outside open times"', (tester) async {
      await tester.pumpWidget(
        host(overbookCase: OverbookCase.outsideOpenTimes, onResult: (_) {}),
      );
      await openSheet(tester);
      final l10n = l10nOf(tester);

      expect(find.text(l10n.overbookClosedTitle), findsOneWidget);
      expect(find.text(l10n.overbookClosedPill), findsOneWidget);
      expect(find.text(l10n.overbookOccupiedTitle), findsNothing);
      expect(find.text(l10n.overbookOccupiedPill), findsNothing);
    });

    testWidgets('both say the reason is recorded in the audit log',
        (tester) async {
      for (final overbookCase in OverbookCase.values) {
        await tester.pumpWidget(
          host(overbookCase: overbookCase, onResult: (_) {}),
        );
        await openSheet(tester);
        final l10n = l10nOf(tester);
        expect(
          find.text(l10n.overbookAuditNote),
          findsOneWidget,
          reason: 'an action that is written down should say so — $overbookCase',
        );
        await tapVisible(tester, find.text(l10n.overbookDismiss));
      }
    });
  });

  testWidgets(
      'the Confirm is a plain primary FilledButton — NOT an errorRed one',
      (tester) async {
    await tester.pumpWidget(
      host(overbookCase: OverbookCase.slotOccupied, onResult: (_) {}),
    );
    await openSheet(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.overbookReasonEmergency));
    await tester.pumpAndSettle();

    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, l10n.overbookConfirmCta),
    );
    // No `backgroundColor` override at all: it takes the theme's own primary.
    // A destructive restyle would have to set one, so this row goes RED the
    // moment somebody paints it red — which is exactly the change the UI-SPEC
    // forbids ("overbooking is authorised, not destructive").
    final background =
        confirm.style?.backgroundColor?.resolve(const <WidgetState>{});
    expect(background, isNull);
  });

  testWidgets('all six coded options render, and each is a ≥48dp target',
      (tester) async {
    await tester.pumpWidget(
      host(overbookCase: OverbookCase.slotOccupied, onResult: (_) {}),
    );
    await openSheet(tester);
    final l10n = l10nOf(tester);

    final labels = <String>[
      l10n.overbookReasonEmergency,
      l10n.overbookReasonTravelledFar,
      l10n.overbookReasonDoctorApproved,
      l10n.overbookReasonSameDayFollowUp,
      l10n.overbookReasonClinicRequested,
      l10n.overbookReasonOther,
    ];
    // Six distinct options — the curated list, not a typed box.
    expect(labels.toSet(), hasLength(6));

    for (final label in labels) {
      expect(find.text(label), findsOneWidget, reason: 'missing option: $label');
      // QUAL-01: EVERY option, not just the first one anybody looked at.
      final size = tester.getSize(find.ancestor(
        of: find.text(label),
        matching: find.byType(InkWell),
      ));
      expect(size.height, greaterThanOrEqualTo(48.0), reason: label);
    }
  });
}
