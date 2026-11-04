import 'package:freezed_annotation/freezed_annotation.dart';

part 'coded_item.freezed.dart';

/// One coded catalog row as returned by ONE element of the `public.api_search_codes`
/// jsonb array (migration …0051) — a `{system, code, display}` triple from
/// `public.codes` (the LOINC / ICD-10 / `urn:wumi:allergen` / `urn:wumi:clinical-fact`
/// catalogs). This is the "search, not free-type" primitive (D3-14/15): the patient
/// PICKS one of these instead of typing a raw code; the composite `(system, code)` FK
/// on the clinical tables then validates it at INSERT.
///
/// A [CodedItem] with an empty [code] represents the "other / not listed" free-note
/// fallback the medical-info screen offers when a real substance/condition is not in
/// the curated catalog (no fabricated SNOMED — DF-43); see [CodedItem.freeNote].
@freezed
abstract class CodedItem with _$CodedItem {
  const CodedItem._();

  const factory CodedItem({
    /// The FHIR CodeSystem URI (`system`) — e.g. `urn:wumi:allergen`,
    /// `http://hl7.org/fhir/sid/icd-10`, `urn:wumi:clinical-fact`.
    required String system,

    /// The code within [system] (`code`). Empty ONLY for the [freeNote] fallback.
    required String code,

    /// The human-readable display (`display`) shown in the search results list.
    required String display,
  }) = _CodedItem;

  /// True iff this is the "other / not listed" free-note fallback (an empty
  /// [code]) rather than a real catalog pick.
  bool get isFreeNote => code.isEmpty;

  /// Parses ONE element of the `api_search_codes` jsonb array. The three fields
  /// are non-null server-side (`public.codes` columns are all NOT NULL); a
  /// missing field defaults to empty rather than crashing a whole result list.
  factory CodedItem.fromJson(Map<String, dynamic> json) {
    return CodedItem(
      system: (json['system'] as String?) ?? '',
      code: (json['code'] as String?) ?? '',
      display: (json['display'] as String?) ?? '',
    );
  }
}
