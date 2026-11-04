/// One dispense ROW on a claimed script — an element of the `dispenses` array that
/// `public.api_get_dispense_draft` (…0106) already returns. This is the substrate the
/// D6-17 **"Correct a dispense"** affordance acts on: a correction
/// (`api_mark_dispense_entered_in_error`) needs a `dispense_id`, and this row is the
/// ONLY place the pharmacist client surfaces one (the aggregate fill counts carry no
/// id). The array is org-scoped by the draft RPC's holding-org gate — a non-holding
/// pharmacy is refused the whole read (dispense_test 61), so these ids never cross
/// pharmacies.
///
/// A SOFT-corrected dispense is RETURNED here flagged by [status] `entered-in-error`,
/// never hidden (D6-17 keeps the record + its audit trail); the UI renders it in the
/// corrected state (UI-SPEC §3 — slate + strikethrough + "Corrected") rather than
/// letting the row silently vanish.
///
/// Plain-immutable class with a defensive `fromJson` (mirrors [DispenseFillState] /
/// [PharmacyPrescriptionDetail] — deliberately NOT `@freezed`, the Freezed-3
/// manual-fromJson delegation trap).
class DispenseFill {
  const DispenseFill({
    required this.id,
    required this.status,
    this.quantityValue,
    this.quantityUnit,
    this.fillNumber,
    this.handedOverAt,
    this.dispensedBrandText,
    this.dispensedCodeDisplay,
  });

  /// The `medication_dispenses.id` — passed to `api_mark_dispense_entered_in_error`.
  final String id;

  /// `completed` (a live dispense) | `entered-in-error` (a soft-corrected dispense,
  /// D6-17). Those are the only two shapes ever written to a dispense row.
  final String status;

  final num? quantityValue;
  final String? quantityUnit;
  final int? fillNumber;

  /// When the drug was physically handed over (the fill's date).
  final DateTime? handedOverAt;

  /// The actually-dispensed product if substituted (D6-14 — honest free-text brand).
  final String? dispensedBrandText;
  final String? dispensedCodeDisplay;

  /// A live, correctable dispense — the "Correct a dispense" affordance shows ONLY here.
  bool get isCompleted => status == 'completed';

  /// A soft-corrected dispense — renders the entered-in-error state (UI-SPEC §3).
  bool get isCorrected => status == 'entered-in-error';

  factory DispenseFill.fromJson(Map<String, dynamic> json) => DispenseFill(
        id: json['id'] as String,
        status: json['status'] as String? ?? 'completed',
        quantityValue: _num(json['quantity_value']),
        quantityUnit: json['quantity_unit'] as String?,
        fillNumber: _int(json['fill_number']),
        handedOverAt: _date(json['handed_over_at']),
        dispensedBrandText: json['dispensed_brand_text'] as String?,
        dispensedCodeDisplay: json['dispensed_code_display'] as String?,
      );

  /// Parses the `dispenses` jsonb array from `api_get_dispense_draft` into typed rows,
  /// skipping any malformed element (defensive — the draft is safety-adjacent).
  static List<DispenseFill> listFromJson(dynamic raw) => raw is List
      ? raw
          .whereType<Map<String, dynamic>>()
          .map(DispenseFill.fromJson)
          .toList(growable: false)
      : const [];
}

DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

int? _int(dynamic v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };

num? _num(dynamic v) => switch (v) {
      final num n => n,
      final String s => num.tryParse(s),
      _ => null,
    };
