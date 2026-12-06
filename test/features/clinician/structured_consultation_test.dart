import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/encounter/domain/clinical_completion.dart';
import 'package:wumi_health/features/clinician/encounter/domain/consultation_document.dart';
import 'package:wumi_health/features/clinician/encounter/domain/encounter_draft.dart';
import 'package:wumi_health/features/clinician/encounter/presentation/widgets/consultation_fields.dart';

void main() {
  test('structured and legacy encrypted draft payloads safely round trip', () {
    final note = const ConsultationDocument()
        .withField(
          'negativeSymptoms',
          'Symptoms explicitly denied',
          'Chest pain',
        )
        .withField('examScope', 'Examination scope', 'Not examined')
        .withField(
          'externalField',
          'Documentation from another client',
          'Retained',
        );
    final draft = EncounterDraft(
      patientId: 'patient',
      organizationId: 'facility',
      consultation: note,
      submissionKey: 'client-request',
    );
    final restored = EncounterDraft.fromJson(draft.toJson());
    expect(restored.submissionKey, 'client-request');
    expect(restored.consultation?.toJson(), note.toJson());
    expect(
      restored.consultation
          ?.withField('examScope', 'Examination scope', '')
          .toJson(),
      note.withField('examScope', 'Examination scope', '').toJson(),
    );
    expect(
      restored.consultation
          ?.withTemplate(ConsultationTemplate.telehealth)
          .valueOf('externalField'),
      'Retained',
    );
    expect(
      EncounterDraft.fromJson({
        'patient_id': 'patient',
        'organization_id': 'facility',
        'note': 'Legacy',
      }).note,
      'Legacy',
    );
  });

  test('completion replaces the typed prefix without losing a qualifier', () {
    const negated = 'No chest pa';
    final pain = clinicalCompletions(
      negated,
      negated.length,
      symptomVocabulary,
    ).singleWhere((term) => term.label == 'pain');
    expect(
      negated.replaceRange(pain.start, negated.length, pain.label),
      'No chest pain',
    );

    const laterality = 'Left-sided tender';
    final tender = clinicalCompletions(
      laterality,
      laterality.length,
      examinationVocabulary,
    ).single;
    expect(
      laterality.replaceRange(tender.start, laterality.length, tender.label),
      'Left-sided tenderness',
    );
  });

  test(
    'a completed word and a cursor inside a typed word do not offer a replacement',
    () {
      expect(clinicalCompletions('cough', 5, symptomVocabulary), isEmpty);
      expect(clinicalCompletions('cough', 2, symptomVocabulary), isEmpty);
    },
  );
  testWidgets(
    'a suggestion only changes the note after selection and can be undone',
    (tester) async {
      var document = const ConsultationDocument();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) => ConsultationFields(
                  document: document,
                  editable: true,
                  onChanged: (next) => setState(() => document = next),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      final field = find.widgetWithText(
        TextFormField,
        'Symptoms explicitly denied',
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, 'No chest pa');
      await tester.pump();
      expect(document.valueOf('negativeSymptoms'), 'No chest pa');
      final suggestion = find.text('Complete as pain');
      await tester.ensureVisible(suggestion);
      await tester.tap(suggestion);
      await tester.pump();
      expect(document.valueOf('negativeSymptoms'), 'No chest pain');
      final undo = find.text('Undo completion');
      await tester.ensureVisible(undo);
      await tester.tap(undo);
      await tester.pump();
      expect(document.valueOf('negativeSymptoms'), 'No chest pa');
      expect(document.valueOf('examScope'), isNull);
    },
  );
}
