import 'package:flutter/widgets.dart';

import 'intake_label_tables.dart';

/// Plain-language labels for intake schema keys, in the app's language
/// (English or Urdu; Urdu pending native-speaker and clinical review).
/// Anything missing falls back to a readable form of the key.
class IntakeLabels {
  const IntakeLabels(this.urdu);

  factory IntakeLabels.of(BuildContext context) =>
      IntakeLabels(Localizations.localeOf(context).languageCode == 'ur');

  final bool urdu;

  String _pick(Map<String, String> en, Map<String, String> ur, String key) =>
      (urdu ? ur[key] : null) ?? en[key] ?? humanizeIntakeKey(key);

  String sectionTitle(String key) => _pick(kIntakeSectionTitleEn, kIntakeSectionTitleUr, key);
  String sectionHelp(String key) => _pick(kIntakeSectionHelpEn, kIntakeSectionHelpUr, key);
  String status(String key) => _pick(kIntakeStatusEn, kIntakeStatusUr, key);
  String field(String key) => _pick(kIntakeFieldEn, kIntakeFieldUr, key);

  /// [field] disambiguates the one clash: physical-activity level `active`
  /// ("Very active") versus a condition's `active` ("Yes, still").
  String value(String value, {String? field}) =>
      _pick(kIntakeValueEn, kIntakeValueUr, field == 'level' && value == 'active' ? 'active_level' : value);
}

/// English label for a value, stored as `display` when the patient picks a
/// listed condition (clinicians read the record in English).
String intakeValueEn(String value) => kIntakeValueEn[value] ?? humanizeIntakeKey(value);

String humanizeIntakeKey(String key) {
  final s = key.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
