import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The pharmacy prescription-detail projection returned by
/// `public.api_get_pharmacy_prescription_detail` (migration …0101). The RPC has
/// TWO success shapes and this ONE DTO carries both, discriminated by
/// [claimable]/[accepted]:
///
///   * **(i) masked pre-claim** (`claimable:true, accepted:false`) — App-ID ·
///     coarse category · priority · time only. NO drug, NO dosage, NO decrypt.
///     Identical to the caller's own `pharmacy_inbox_feed` row (D6-28), so it
///     discloses nothing new; it exists so a cold-start / deep-link / debug-jump
///     entry with no navigation `extra` still renders the masked card + Accept CTA
///     (T-06-45) instead of a not_authorized dead-end.
///   * **(ii) full post-claim reveal** (`accepted:true`) — the masked fields PLUS
///     the full `medication_code_*`, the PLAIN structured dosage (…0062), the
///     DECRYPTED instructions narrative (🔓), age/sex, and the refill context. This
///     un-masking is server-gated to the ACCEPTED-HOLDING branch ONLY (C1/D6-29),
///     with exactly ONE `authz.audit_log` READ row — so this DTO's revealed fields
///     are only ever populated from a genuine post-accept audited read. The
///     pre-claim inbox surface ([PharmacyScriptRow]) carries none of them.
///
/// Branch (iii) (untargeted, or accepted by ANOTHER pharmacy) never builds this
/// DTO — the RPC raises `not_authorized`, which the repository maps to a typed
/// error the screen renders as its P2 error state.
///
/// Plain-immutable class with a defensive `fromJson` (mirrors [LabOrderDetail] /
/// [PharmacyScriptRow]) — deliberately NOT `@freezed` (the Freezed-3 manual-fromJson
/// delegation trap → `undefined _$XFromJson`, RESEARCH L116).
class PharmacyPrescriptionDetail {
  const PharmacyPrescriptionDetail({
    required this.id,
    this.claimable = false,
    this.accepted = false,
    this.patientAppId,
    this.pharmacyDisplayCategory,
    this.priority = OrderPriority.routine,
    this.status,
    this.authoredOn,
    this.acceptedByOrg,
    this.acceptedAt,
    this.medicationCodeSystem,
    this.medicationCodeCode,
    this.medicationCodeDisplay,
    this.doseQuantity,
    this.doseUnit,
    this.route,
    this.frequency,
    this.durationDays,
    this.dispenseQuantity,
    this.refillsAllowed,
    this.instructions,
    this.patientAge,
    this.patientSex,
  });

  final String id;

  /// The RPC's branch discriminators (…0101): `claimable:true` = the masked
  /// pre-claim payload (a see/claimable caller); `accepted:true` = the full reveal
  /// (an accepted-holding caller). Exactly one is true.
  final bool claimable;
  final bool accepted;

  // ── Masked pre-claim fields (present on BOTH branches, D6-28) ──────────────
  /// The patient's opaque App-ID (the ONLY patient reference pre-claim, D6-28).
  final String? patientAppId;

  /// The COARSE, non-revealing drug class a pharmacy may see pre-claim (e.g.
  /// "Antibiotic" / "Medication", D6-28/D6-47). NEVER a specific drug name.
  final String? pharmacyDisplayCategory;
  final OrderPriority priority;
  final String? status;
  final DateTime? authoredOn;

  // ── Revealed ONLY on the accepted branch (D6-28/D6-29) ─────────────────────
  /// The pharmacy org holding the claim — the caller's own pharmacy; never
  /// surfaced in the UI, kept for completeness.
  final String? acceptedByOrg;
  final DateTime? acceptedAt;
  final String? medicationCodeSystem;
  final String? medicationCodeCode;

  /// The full drug name — revealed ONLY post-claim.
  final String? medicationCodeDisplay;

  /// PLAIN structured dosage (…0062) — revealed post-claim.
  final num? doseQuantity;
  final String? doseUnit;
  final String? route;
  final String? frequency;
  final int? durationDays;
  final num? dispenseQuantity;
  final int? refillsAllowed;

  /// The DECRYPTED dosage-instruction narrative (🔓, D6-29) — present only
  /// post-claim; may be null/empty when the prescriber gave no free-text note.
  final String? instructions;

  /// Patient age in whole years (server-computed from `birth_date`); null if the
  /// patient has no recorded birth date.
  final int? patientAge;

  /// Patient sex / gender; null/empty if unrecorded.
  final String? patientSex;

  /// The full drug label for the post-claim hero — the display, else the raw code,
  /// else a neutral dash (never blank).
  String get drugLabel {
    final display = medicationCodeDisplay?.trim();
    if (display != null && display.isNotEmpty) return display;
    final code = medicationCodeCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return '—';
  }

  /// The coarse-class label for the pre-claim card (D6-28), else a dash.
  String get categoryLabel {
    final category = pharmacyDisplayCategory?.trim();
    return (category == null || category.isEmpty) ? '—' : category;
  }

  /// The App-ID label for a meta row (App-ID only, D6-28), else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  /// The decrypted instructions iff non-empty (a blank/whitespace narrative → null
  /// so the hero shows the honest "no instructions" copy rather than an empty line).
  String? get instructionsOrNull {
    final r = instructions?.trim();
    return (r == null || r.isEmpty) ? null : r;
  }

  factory PharmacyPrescriptionDetail.fromJson(Map<String, dynamic> json) =>
      PharmacyPrescriptionDetail(
        id: json['id'] as String,
        claimable: json['claimable'] == true,
        accepted: json['accepted'] == true,
        patientAppId: json['patient_app_id'] as String?,
        pharmacyDisplayCategory: json['pharmacy_display_category'] as String?,
        priority: _priority(json['priority']),
        status: json['status'] as String?,
        authoredOn: _date(json['authored_on']),
        acceptedByOrg: json['accepted_by_org'] as String?,
        acceptedAt: _date(json['accepted_at']),
        medicationCodeSystem: json['medication_code_system'] as String?,
        medicationCodeCode: json['medication_code_code'] as String?,
        medicationCodeDisplay: json['medication_code_display'] as String?,
        doseQuantity: _num(json['dose_quantity']),
        doseUnit: json['dose_unit'] as String?,
        route: json['route'] as String?,
        frequency: json['frequency'] as String?,
        durationDays: _int(json['duration_days']),
        dispenseQuantity: _num(json['dispense_quantity']),
        refillsAllowed: _int(json['refills_allowed']),
        instructions: json['instructions'] as String?,
        patientAge: _int(json['patient_age']),
        patientSex: json['patient_sex'] as String?,
      );
}

// ── Shared defensive parsers (mirror pharmacy_inbox.dart / lab_order_detail.dart) ─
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

OrderPriority _priority(dynamic v) {
  switch (v as String?) {
    case 'stat':
      return OrderPriority.stat;
    case 'urgent':
      return OrderPriority.urgent;
    default:
      return OrderPriority.routine;
  }
}
