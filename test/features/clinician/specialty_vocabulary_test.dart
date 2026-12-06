import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/encounter/domain/specialty_vocabulary.dart';

void main() {
  group('Specialty Clinical Vocabulary & Qualifier Preservation (A06, CL09)', () {
    test('never suggests on < 2 non-qualifier chars or trailing whitespace', () {
      expect(
        suggestSpecialtyPhrases(
          input: 'f',
          specialty: ClinicalSpecialty.generalPractice,
          fieldKey: ClinicalFieldKey.chiefComplaint,
        ),
        isEmpty,
      );
      expect(
        suggestSpecialtyPhrases(
          input: 'denies c',
          specialty: ClinicalSpecialty.generalPractice,
          fieldKey: ClinicalFieldKey.chiefComplaint,
        ),
        isEmpty,
      );
      expect(
        suggestSpecialtyPhrases(
          input: 'Fever ',
          specialty: ClinicalSpecialty.generalPractice,
          fieldKey: ClinicalFieldKey.chiefComplaint,
        ),
        isEmpty,
      );
    });

    test('preserves denied and laterality qualifiers verbatim', () {
      final denied = suggestSpecialtyPhrases(
        input: 'denies chest pai',
        specialty: ClinicalSpecialty.generalPractice,
        fieldKey: ClinicalFieldKey.chiefComplaint,
      );
      expect(denied, isNotEmpty);
      expect(denied.first.completion, 'denies chest pain');

      final laterality = suggestSpecialtyPhrases(
        input: 'left base, no whe',
        specialty: ClinicalSpecialty.generalPractice,
        fieldKey: ClinicalFieldKey.examFindings,
      );
      expect(laterality.first.completion, 'left base, no wheeze');

      final bilateral = suggestSpecialtyPhrases(
        input: 'bilateral crep',
        specialty: ClinicalSpecialty.generalPractice,
        fieldKey: ClinicalFieldKey.examFindings,
      );
      expect(bilateral.first.completion, 'bilateral crepitations');

      final extracted = extractLeadingQualifiers('without bilateral whe');
      expect(extracted.qualifiers, 'without bilateral ');
      expect(extracted.remainder, 'whe');
    });

    test('scopes packs by specialty and prioritizes facility overrides', () {
      final peds = suggestSpecialtyPhrases(
        input: 'ORS',
        specialty: ClinicalSpecialty.pediatrics,
        fieldKey: ClinicalFieldKey.advice,
      );
      expect(peds, isNotEmpty);
      expect(peds.first.phrase, contains('ORS'));

      final dental = suggestSpecialtyPhrases(
        input: 'bleeding',
        specialty: ClinicalSpecialty.dental,
        fieldKey: ClinicalFieldKey.returnPrecautions,
      );
      expect(dental, isNotEmpty);
      expect(dental.first.phrase, contains('bleeding'));

      final obgyn = suggestSpecialtyPhrases(
        input: 'fetal',
        specialty: ClinicalSpecialty.obgyn,
        fieldKey: ClinicalFieldKey.returnPrecautions,
      );
      expect(obgyn, isNotEmpty);

      final overridden = suggestSpecialtyPhrases(
        input: 'fev',
        specialty: ClinicalSpecialty.generalPractice,
        fieldKey: ClinicalFieldKey.chiefComplaint,
        customEntries: const <VocabularyEntry>[
          VocabularyEntry(
            specialty: ClinicalSpecialty.generalPractice,
            fieldKey: ClinicalFieldKey.chiefComplaint,
            phrase: 'Fever — clinic dengue pathway',
            facilityOverride: true,
          ),
        ],
      );
      expect(overridden.first.facilityOverride, isTrue);
      expect(overridden.first.phrase, 'Fever — clinic dengue pathway');
    });
  });
}
