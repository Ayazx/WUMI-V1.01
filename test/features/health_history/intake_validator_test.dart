import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/health_history/domain/intake_validator.dart';

/// The 33 fixtures Track 2 ran through BOTH the web validator and the SQL
/// `authz.intake_validate()` (33/33 identical, wave13-track2/VERIFICATION.md).
/// The Flutter copy must give the same first problem for each.
const String _fixtures = r'''[["allergies", {"answers": {"status": "has_items"}, "items": [{"category": "medication", "display": "Penicillin", "reaction": "rash", "severity": "moderate"}]}, "ok"], ["allergies", {"answers": {"status": "has_items"}, "items": [{"category": "food"}]}, ["uncoded_entry_requires_description", "items[0].display"]], ["allergies", {"answers": {"status": "has_items"}, "items": [{"category": "medication", "code_system": "urn:wumi:allergen", "code_code": "X1"}]}, ["invalid_section_payload", "items[0].display"]], ["allergies", {"answers": {"status": "has_items"}, "items": [{"category": "medication", "display": "x", "code_code": "X1"}]}, ["invalid_section_payload", "items[0].code_code"]], ["allergies", {"answers": {"status": "none_known"}, "items": [{"category": "food", "display": "Peanut"}]}, ["invalid_section_payload", "answers.status"]], ["allergies", {"answers": {"status": "unknown", "foo": 1}}, ["invalid_section_payload", "answers.foo"]], ["allergies", {"answers": {}}, ["invalid_section_payload", "answers.status"]], ["bogus", {"answers": {}}, ["invalid_section", "$"]], ["medications", {"answers": {"status": "prefer_not_to_say"}}, "ok"], ["medications", {"answers": {"status": "has_items"}, "items": [{"display": "Metformin 500", "frequency": "twice_daily", "started_year": 2019, "adherence": "most_doses"}]}, "ok"], ["lifestyle", {"answers": {}, "items": [{"item_key": "smokeless_tobacco", "answer": "current", "products": ["naswar", "gutka_mainpuri"], "frequency": "daily"}, {"item_key": "alcohol", "answer": "prefer_not_to_say"}]}, "ok"], ["lifestyle", {"answers": {}, "items": [{"item_key": "shisha", "answer": "never"}, {"item_key": "shisha", "answer": "current"}]}, ["invalid_section_payload", "items[1].item_key"]], ["lifestyle", {"answers": {}, "items": [{"item_key": "alcohol", "answer": "current", "products": ["naswar"]}]}, ["invalid_section_payload", "items[0].products"]], ["womens_health", {"answers": {"applicable": "yes"}, "items": [{"item_key": "pregnancy_status", "status": "unknown", "value_code": "pregnant"}]}, ["invalid_section_payload", "items[0].status"]], ["womens_health", {"answers": {"applicable": "no"}, "items": [{"item_key": "menopause", "status": "prefer_not_to_say"}]}, ["invalid_section_payload", "answers.applicable"]], ["womens_health", {"answers": {"applicable": "yes"}, "items": [{"item_key": "lmp", "status": "answered", "value_date": "2020-01-01"}]}, ["invalid_section_payload", "items[0].value_date"]], ["vaccinations", {"answers": {"status": "has_items"}, "items": [{"vaccine_key": "tetanus", "date_precision": "day"}]}, ["invalid_section_payload", "items[0].date_precision"]], ["vaccinations", {"answers": {"status": "has_items", "hbv_doses": "3_or_more"}, "items": [{"vaccine_key": "hepatitis_b", "date_precision": "year", "year": 2015}, {"vaccine_key": "covid_19", "date_precision": "unknown"}]}, "ok"], ["vaccinations", {"answers": {"status": "has_items"}, "items": [{"vaccine_key": "other", "date_precision": "unknown"}]}, ["uncoded_entry_requires_description", "items[0].display"]], ["vaccinations", {"answers": {"status": "has_items"}, "items": [{"vaccine_key": "tetanus", "date_precision": "day", "administered_on": "2099-01-01"}]}, ["invalid_section_payload", "items[0].administered_on"]], ["conditions", {"answers": {"status": "has_items"}, "items": [{"condition_key": "diabetes", "display": "Diabetes", "treatment_completed": "yes"}]}, ["invalid_section_payload", "items[0].treatment_completed"]], ["conditions", {"answers": {"status": "unknown", "hepatitis_exposures": ["none", "none"]}}, ["invalid_section_payload", "answers.hepatitis_exposures"]], ["conditions", {"answers": {"status": "has_items", "tb_household_contact_2y": "unknown"}, "items": [{"condition_key": "tuberculosis", "display": "TB", "clinical_status": "resolved", "treatment_completed": "yes"}]}, "ok"], ["emergency_contact", {"answers": {"none": true, "name": "Ali Raza"}}, ["invalid_section_payload", "answers.none"]], ["emergency_contact", {"answers": {"name": "Ali Raza"}}, ["invalid_section_payload", "answers.phone"]], ["emergency_contact", {"answers": {"name": "Ali Raza", "phone": "+92 300 1234567", "relation": "sibling"}}, "ok"], ["about_you", {"answers": {}, "extra": 1}, ["invalid_section_payload", "extra"]], ["care_preferences", {"answers": {}, "items": []}, ["invalid_section_payload", "items"]], ["procedures", {"answers": {"status": "has_items"}, "items": [{"id": "d2620000-0000-4000-8000-000000000001", "display": "Appendix removed"}, {"id": "d2620000-0000-4000-8000-000000000001", "display": "Again"}]}, ["invalid_section_payload", "items[1].id"]], ["procedures", {"answers": {"status": "has_items"}, "items": [{"display": "Appendix removed", "year": 1800}]}, ["invalid_section_payload", "items[0].year"]], ["about_you", {"answers": {"preferred_name": "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}}, ["invalid_section_payload", "answers.preferred_name"]], ["family_history", {"answers": {"status": "has_items", "parents_related": "first_cousin"}, "items": [{"relationship": "mother", "condition_key": "diabetes", "display": "Diabetes", "onset_age": 45}]}, "ok"], ["documents", {"answers": {"uploaded_later": true}, "complete": true}, "ok"]]''';

void main() {
  final fixtures = jsonDecode(_fixtures) as List;
  // A fixed "today" keeps the year/date fixtures stable.
  final today = DateTime(2026, 12, 7);

  test('fixture set is the full Track 2 parity set', () {
    expect(fixtures, hasLength(33));
  });

  for (var i = 0; i < fixtures.length; i++) {
    final f = fixtures[i] as List;
    final section = f[0] as String;
    final payload = Map<String, dynamic>.from(f[1] as Map);
    final expected = f[2];
    test('fixture $i: $section → $expected', () {
      final problem = validateIntakeSection(section, payload, today: today);
      if (expected == 'ok') {
        expect(problem, isNull);
      } else {
        final e = expected as List;
        expect(problem, IntakeProblem(e[0] as String, e[1] as String));
      }
    });
  }

  test('a real calendar date is required (no 31 February)', () {
    final problem = validateIntakeSection('vaccinations', {
      'answers': {'status': 'has_items'},
      'items': [
        {'vaccine_key': 'tetanus', 'date_precision': 'day', 'administered_on': '2020-02-31'},
      ],
    }, today: today);
    expect(problem, const IntakeProblem('invalid_section_payload', 'items[0].administered_on'));
  });
}
