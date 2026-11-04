// ════════════════════════════════════════════════════════════════════════════
// Phase-4 · CLINICAL-FORM SCAFFOLD widget gate (D4-31) — GREENED BY PLAN 04-04.
// ════════════════════════════════════════════════════════════════════════════
// The thin shared clinical-form scaffold + validators (native Material
// TextFormField + Form + GlobalKey — NOT flutter_form_builder, D4-31) that the
// repeated encounter/order/prescribe forms reuse. Extracted this plan from the
// complete_missing_info_form native-Form pattern and graduated to lib/core/widgets/.
//
// Proves:
//   • a required clinical field blocks submit + shows its validation message,
//   • the scaffold renders its sectioned layout (titleMedium section headers),
//   • a valid form submits and calls onSubmit exactly once.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/clinical_form_scaffold.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: Scaffold(body: child),
      );

  testWidgets(
    'a required clinical field blocks submit and shows its validation message',
    (tester) async {
      var submitted = false;
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(host(ClinicalFormScaffold(
        submitLabel: 'Finalize',
        onSubmit: () => submitted = true,
        sections: [
          ClinicalFormSection(
            title: 'Reason',
            children: [
              TextFormField(
                controller: controller,
                validator:
                    ClinicalFormScaffold.requiredValidator('Reason is required'),
              ),
            ],
          ),
        ],
      )));

      await tester.tap(find.text('Finalize'));
      await tester.pumpAndSettle();

      expect(submitted, isFalse);
      expect(find.text('Reason is required'), findsOneWidget);
    },
  );

  testWidgets(
    'the scaffold renders its sectioned layout (reason / note / assessment)',
    (tester) async {
      await tester.pumpWidget(host(ClinicalFormScaffold(
        submitLabel: 'Finalize',
        onSubmit: () {},
        sections: const [
          ClinicalFormSection(title: 'Reason', children: [Text('r')]),
          ClinicalFormSection(title: 'Note', children: [Text('n')]),
          ClinicalFormSection(title: 'Assessment & plan', children: [Text('a')]),
        ],
      )));

      expect(find.text('Reason'), findsOneWidget);
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Assessment & plan'), findsOneWidget);
    },
  );

  testWidgets(
    'a valid form submits and calls the provided onSubmit callback',
    (tester) async {
      var submitted = 0;
      final controller = TextEditingController(text: 'Follow-up');
      addTearDown(controller.dispose);

      await tester.pumpWidget(host(ClinicalFormScaffold(
        submitLabel: 'Finalize',
        onSubmit: () => submitted++,
        sections: [
          ClinicalFormSection(
            title: 'Reason',
            children: [
              TextFormField(
                controller: controller,
                validator: ClinicalFormScaffold.requiredValidator('Required'),
              ),
            ],
          ),
        ],
      )));

      await tester.tap(find.text('Finalize'));
      await tester.pumpAndSettle();

      expect(submitted, 1);
    },
  );
}
