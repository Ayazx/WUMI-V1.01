/// A literal text suggestion limited to the final, partially typed word.
/// Text before the word is untouched, including any contextual qualifiers.
class ClinicalCompletion {
  const ClinicalCompletion(this.start, this.label);

  final int start;
  final String label;
}

const symptomVocabulary = [
  'breath',
  'cough',
  'diarrhea',
  'dizziness',
  'fatigue',
  'fever',
  'headache',
  'nausea',
  'pain',
  'palpitations',
  'rash',
  'swelling',
  'vomiting',
  'wheeze',
];

const examinationVocabulary = [
  'auscultation',
  'capillary',
  'edema',
  'erythema',
  'murmur',
  'palpation',
  'percussion',
  'respiratory',
  'swelling',
  'tenderness',
  'wheeze',
];

List<ClinicalCompletion> clinicalCompletions(
  String text,
  int cursor,
  List<String> vocabulary,
) {
  if (cursor < 0 || cursor > text.length) return const [];
  if (cursor < text.length && RegExp(r'[a-zA-Z]').hasMatch(text[cursor])) {
    return const [];
  }
  final match = RegExp(r'[a-zA-Z]{2,}$').firstMatch(text.substring(0, cursor));
  if (match == null) return const [];
  final prefix = match.group(0)!.toLowerCase();
  return [
    for (final term in vocabulary)
      if (term != prefix && term.startsWith(prefix))
        ClinicalCompletion(match.start, term),
  ];
}
