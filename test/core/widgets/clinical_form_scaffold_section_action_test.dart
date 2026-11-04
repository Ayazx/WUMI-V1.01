// ════════════════════════════════════════════════════════════════════════════
// CLINICAL-FORM SCAFFOLD — the section ACTION is bounded, the TITLE never is.
// ════════════════════════════════════════════════════════════════════════════
// `ClinicalFormSection.trailing` used to be a bare, non-flex sibling of the
// Expanded section title inside one Row. A Row measures its non-flex children at
// their FULL intrinsic width first and hands the flex child the remainder, so
// the caller's button was served before the clinical section header — the
// width-starvation shape. At a large text scale the button grows while the title
// column shrinks, and at 2.0x the header Row overflowed outright (measured: 11px
// on the right, 360dp surface).
//
// The scaffold now renders the action on its OWN line beneath the title. These
// tests pin that, because it is a property no LOOSE-constraint widget test can
// see — the pre-existing scaffold suite passes either way.
//
// This file is deliberately separate from `clinical_form_scaffold_test.dart`
// (which owns validation + submit) so the layout contract has its own home.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/clinical_form_scaffold.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  // A real 360x800 phone surface. The binding's 800x600 default is wider than
  // any Android device and hides exactly this class of defect.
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

  // The live call site's real header (lab result entry, "Add analyte").
  const sectionTitle = 'Results · 12 analytes · auto-flagged';

  Widget scaffoldWithAction() => ClinicalFormScaffold(
    submitLabel: 'Finalize',
    onSubmit: () {},
    sections: [
      ClinicalFormSection(
        title: sectionTitle,
        trailing: TextButton.icon(
          onPressed: () {},
          icon: const Icon(Symbols.add, size: 18),
          label: const Text('Add analyte'),
        ),
        children: const [Text('body')],
      ),
    ],
  );

  // 1.3 is a stock Pixel "Font size" step; 2.0 is reachable in Accessibility.
  for (final scale in <double>[1.0, 1.3, 1.5, 2.0]) {
    testWidgets(
      'the section action sits on its own line beneath the title at $scale',
      (tester) async {
        surface(tester);
        await tester.pumpWidget(host(scaffoldWithAction(), scale: scale));
        await tester.pump();

        expect(tester.takeException(), isNull, reason: 'scale $scale');

        // The action's top edge is at or below the title's bottom edge — they no
        // longer share a Row, so the title is never served the button's
        // leftovers. (Pre-fix at 1.0x: action top 66, title bottom 136.)
        final titleBottom = tester.getBottomLeft(find.text(sectionTitle)).dy;
        final actionTop = tester.getTopLeft(find.text('Add analyte')).dy;
        expect(
          actionTop,
          greaterThanOrEqualTo(titleBottom),
          reason: 'scale $scale',
        );

        // And the title gets the FULL content width: the ListView's `md` padding
        // (16) either side of a 360dp surface leaves 328dp.
        expect(
          tester.getSize(find.text(sectionTitle)).width,
          closeTo(328, 1),
          reason: 'scale $scale',
        );
      },
    );
  }

  testWidgets('a section with no action keeps its single-line header', (
    tester,
  ) async {
    surface(tester);
    await tester.pumpWidget(
      host(
        ClinicalFormScaffold(
          submitLabel: 'Finalize',
          onSubmit: () {},
          sections: const [
            ClinicalFormSection(title: 'Reason', children: [Text('r')]),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Reason'), findsOneWidget);
  });
}
