/// Specialty Clinical Autocompletion Engine & Local Vocabulary Packs (A06, CL09).
///
/// Mirrors `wumi-platform/apps/hospital-web/src/lib/clinical-autocomplete.ts`:
/// - Never suggests on < 2 non-qualifier characters or trailing whitespace.
/// - Preserves denied qualifiers ("denies ...", "no ...", "without ...") and
///   laterality ("left", "right", "bilateral", "midline") verbatim.
/// - Explicit clinician acceptance only; never auto-inserts unreviewed text.
library;

const String kClinicalVocabularyVersion = '2026.12';

enum ClinicalSpecialty {
  generalPractice('general_practice'),
  pediatrics('pediatrics'),
  dental('dental'),
  obgyn('obgyn'),
  internalMedicine('internal_medicine');

  const ClinicalSpecialty(this.rpcValue);
  final String rpcValue;
}

enum ClinicalFieldKey {
  chiefComplaint('chiefComplaint'),
  examFindings('examFindings'),
  advice('advice'),
  returnPrecautions('returnPrecautions'),
  followUp('followUp');

  const ClinicalFieldKey(this.rpcValue);
  final String rpcValue;
}

class VocabularyEntry {
  const VocabularyEntry({
    required this.specialty,
    required this.fieldKey,
    required this.phrase,
    this.codeSystem,
    this.codeValue,
    this.vocabularyVersion = kClinicalVocabularyVersion,
    this.facilityOverride = false,
  });

  final ClinicalSpecialty specialty;
  final ClinicalFieldKey fieldKey;
  final String phrase;
  final String? codeSystem;
  final String? codeValue;
  final String vocabularyVersion;
  final bool facilityOverride;
}

class VocabularySuggestion {
  const VocabularySuggestion({
    required this.phrase,
    required this.completion,
    required this.specialty,
    required this.fieldKey,
    this.codeSystem,
    this.codeValue,
    required this.vocabularyVersion,
    required this.facilityOverride,
  });

  final String phrase;
  final String completion;
  final ClinicalSpecialty specialty;
  final ClinicalFieldKey fieldKey;
  final String? codeSystem;
  final String? codeValue;
  final String vocabularyVersion;
  final bool facilityOverride;
}

const List<VocabularyEntry> kCuratedVocabularyPack = <VocabularyEntry>[
  // General Practice
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'Fever with body aches for 3 days',
    codeSystem: 'SNOMED-CT',
    codeValue: '386661006',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'Suspected dengue fever with retro-orbital pain',
    codeSystem: 'ICD-10',
    codeValue: 'A97.0',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'chest pain',
    codeSystem: 'SNOMED-CT',
    codeValue: '29857009',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'fever',
    codeSystem: 'SNOMED-CT',
    codeValue: '386661006',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.examFindings,
    phrase: 'Chest clear to auscultation bilaterally, no wheeze or crepitations',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'GP-EX-01',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.examFindings,
    phrase: 'wheeze',
    codeSystem: 'SNOMED-CT',
    codeValue: '56018004',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.examFindings,
    phrase: 'crepitations',
    codeSystem: 'SNOMED-CT',
    codeValue: '48409008',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.advice,
    phrase:
        'Maintain oral hydration with ORS and clear fluids; avoid NSAIDs/aspirin until dengue excluded',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'GP-ADV-01',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.returnPrecautions,
    phrase:
        'Return immediately for persistent vomiting, severe abdominal pain, mucosal bleeding, or lethargy',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'GP-RP-01',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.generalPractice,
    fieldKey: ClinicalFieldKey.followUp,
    phrase: 'Review in 48 hours with repeat CBC and platelet count',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'GP-FU-01',
  ),

  // Pediatrics
  VocabularyEntry(
    specialty: ClinicalSpecialty.pediatrics,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'Acute watery diarrhea with mild dehydration',
    codeSystem: 'ICD-10',
    codeValue: 'A09',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.pediatrics,
    fieldKey: ClinicalFieldKey.advice,
    phrase:
        'Give weight-based low-osmolarity ORS after each loose stool and continue breastfeeding/feeding',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'PED-ADV-01',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.pediatrics,
    fieldKey: ClinicalFieldKey.returnPrecautions,
    phrase:
        'Return urgently if unable to drink, sunken eyes, no wet diaper > 6 hours, fast breathing, or seizures',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'PED-RP-01',
  ),

  // Dental
  VocabularyEntry(
    specialty: ClinicalSpecialty.dental,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'Localized toothache aggravated by cold and sweet stimuli',
    codeSystem: 'ICD-10',
    codeValue: 'K02.9',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.dental,
    fieldKey: ClinicalFieldKey.advice,
    phrase:
        'Bite gently on sterile gauze for 30 minutes; soft cool diet for 24 hours; avoid straws and smoking',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'DEN-ADV-01',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.dental,
    fieldKey: ClinicalFieldKey.returnPrecautions,
    phrase:
        'Return promptly for uncontrolled bleeding, worsening facial swelling, trismus, fever, or throbbing pain after day 2',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'DEN-RP-01',
  ),

  // OB/GYN
  VocabularyEntry(
    specialty: ClinicalSpecialty.obgyn,
    fieldKey: ClinicalFieldKey.chiefComplaint,
    phrase: 'Routine antenatal checkup and fetal movement review',
    codeSystem: 'ICD-10',
    codeValue: 'Z34.9',
  ),
  VocabularyEntry(
    specialty: ClinicalSpecialty.obgyn,
    fieldKey: ClinicalFieldKey.returnPrecautions,
    phrase:
        'Go to labor triage immediately for vaginal bleeding, fluid leak, reduced fetal movements, severe headache, or visual changes',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'OB-RP-01',
  ),

  // Internal Medicine
  VocabularyEntry(
    specialty: ClinicalSpecialty.internalMedicine,
    fieldKey: ClinicalFieldKey.followUp,
    phrase: 'Review in 2 weeks with serum creatinine, electrolytes, and weight chart',
    codeSystem: 'WUMI-LOCAL',
    codeValue: 'IM-FU-01',
  ),
];

final RegExp _leadingQualifierRe = RegExp(
  r'^((?:(?:denies|denied|no|without|negative\s+for|absent|left|right|bilateral|midline|unilateral)\s+)+)(.*)$',
  caseSensitive: false,
);

final RegExp _trailingWhitespaceRe = RegExp(r'\s$');
final RegExp _leadingSpaceRe = RegExp(r'^(\s*)(.*)$');

({String qualifiers, String remainder}) extractLeadingQualifiers(String clause) {
  final match = _leadingQualifierRe.firstMatch(clause);
  if (match == null) {
    return (qualifiers: '', remainder: clause);
  }
  return (
    qualifiers: match.group(1) ?? '',
    remainder: match.group(2) ?? '',
  );
}

List<VocabularySuggestion> suggestSpecialtyPhrases({
  required String input,
  required ClinicalSpecialty specialty,
  required ClinicalFieldKey fieldKey,
  List<VocabularyEntry> customEntries = const <VocabularyEntry>[],
  int maxResults = 12,
}) {
  if (input.isEmpty || _trailingWhitespaceRe.hasMatch(input)) {
    return const <VocabularySuggestion>[];
  }

  final lastComma = input.lastIndexOf(',');
  final lastSemi = input.lastIndexOf(';');
  final lastNewline = input.lastIndexOf('\n');
  final lastBoundary = <int>[lastComma, lastSemi, lastNewline]
      .reduce((a, b) => a > b ? a : b);

  final beforeClause =
      lastBoundary >= 0 ? input.substring(0, lastBoundary + 1) : '';
  final rawClause =
      lastBoundary >= 0 ? input.substring(lastBoundary + 1) : input;
  final spaceMatch = _leadingSpaceRe.firstMatch(rawClause);
  final leadingSpace = spaceMatch?.group(1) ?? '';
  final trimmedClause = spaceMatch?.group(2) ?? '';

  final extracted = extractLeadingQualifiers(trimmedClause);
  final query = extracted.remainder.trim().toLowerCase();

  // Clinical safety rule: never suggest on < 2 non-qualifier characters.
  if (query.length < 2) {
    return const <VocabularySuggestion>[];
  }

  final pool = <VocabularyEntry>[...customEntries, ...kCuratedVocabularyPack]
      .where((e) => e.specialty == specialty && e.fieldKey == fieldKey);

  final seen = <String>{};
  final matches = <({VocabularyEntry entry, bool exactPrefix})>[];
  for (final entry in pool) {
    final normalized = entry.phrase.toLowerCase();
    if (seen.contains(normalized) || normalized == query) continue;
    if (!normalized.contains(query)) continue;
    seen.add(normalized);
    matches.add((entry: entry, exactPrefix: normalized.startsWith(query)));
  }

  matches.sort((a, b) {
    if (a.exactPrefix != b.exactPrefix) return a.exactPrefix ? -1 : 1;
    if (a.entry.facilityOverride != b.entry.facilityOverride) {
      return a.entry.facilityOverride ? -1 : 1;
    }
    return a.entry.phrase.compareTo(b.entry.phrase);
  });

  final limit = maxResults.clamp(1, 12);
  return matches
      .take(limit)
      .map(
        (m) => VocabularySuggestion(
          phrase: m.entry.phrase,
          completion:
              '$beforeClause$leadingSpace${extracted.qualifiers}${m.entry.phrase}',
          specialty: m.entry.specialty,
          fieldKey: m.entry.fieldKey,
          codeSystem: m.entry.codeSystem,
          codeValue: m.entry.codeValue,
          vocabularyVersion: m.entry.vocabularyVersion,
          facilityOverride: m.entry.facilityOverride,
        ),
      )
      .toList(growable: false);
}
