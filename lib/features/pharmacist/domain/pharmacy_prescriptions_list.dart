/// The Prescriptions-tab (my-work) domain (RX-04, D6-24; UI-SPEC §4 / approved
/// composition `phase6-04-prescriptions-tab.html`). Parses the bare jsonb array
/// `public.api_get_pharmacy_prescriptions` (…0106) returns — every script THIS
/// pharmacy has CLAIMED, laned into pending / partially_filled / dispensed /
/// declined. The drug name is present (legitimately — these are claimed scripts;
/// the audited reveal already fired at detail-open, D6-28/29), unlike the masked
/// pre-claim inbox.
///
/// Plain-immutable with a defensive `fromRows` (mirrors [LabResultsList] — the
/// Freezed-3 manual-fromJson delegation trap; RESEARCH L116). NO business logic
/// beyond parse + a client-side search over the loaded page.
library;

/// The four Prescriptions-tab filter chips (D6-24). Each maps 1:1 onto an
/// `api_get_pharmacy_prescriptions` lane key (…0106), which are a TOTAL PARTITION
/// of the 8-value status vocabulary — so no script this pharmacy holds is ever
/// invisible. There is deliberately **no "All" chip** (the composition surfaces the
/// four lanes only); [pending] is surfaced first — the actionable work.
enum PharmacyPrescriptionsFilter { pending, partiallyFilled, dispensed, declined }

extension PharmacyPrescriptionsFilterQuery on PharmacyPrescriptionsFilter {
  /// The `p_filter` lane value the RPC expects (never null — the four chips ARE the
  /// filter, so a lane is always sent).
  String get lane => switch (this) {
        PharmacyPrescriptionsFilter.pending => 'pending',
        PharmacyPrescriptionsFilter.partiallyFilled => 'partially_filled',
        PharmacyPrescriptionsFilter.dispensed => 'dispensed',
        PharmacyPrescriptionsFilter.declined => 'declined',
      };
}

/// The status chip a my-work row shows — mapped to the §2.6 clinical-status tokens.
/// Derived from the RPC lane AND the raw `medication_requests.status`: a
/// `pending`-lane script that is on-hold shows [onHold] (amber) rather than the
/// neutral [pending] (slate), so the pharmacist sees WHY it is not yet dispensable
/// (the lane collapses on-hold into pending — …0106 — but the row is honest).
enum PharmacyPrescriptionStatusGroup {
  pending,
  onHold,
  partiallyFilled,
  dispensed,
  declined,
}

/// The "My prescriptions" list — every claimed script this pharmacy holds, laned +
/// searchable. Absent / non-list input → empty (never a crash), so a partial
/// projection renders gracefully.
class PharmacyPrescriptionsList {
  const PharmacyPrescriptionsList({this.rows = const []});

  const PharmacyPrescriptionsList.empty() : rows = const [];

  final List<PharmacyPrescriptionRow> rows;

  bool get isEmpty => rows.isEmpty;

  /// A CLIENT-side search over the already-loaded page (bounded "my work", so
  /// instant in-memory filtering beats a per-keystroke refetch; the server-side
  /// `p_search` remains available + pgTAP-verified). Matches App-ID / drug label /
  /// the ISO display date, case-insensitively.
  List<PharmacyPrescriptionRow> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return rows;
    return rows.where((r) => r.matches(q)).toList(growable: false);
  }

  factory PharmacyPrescriptionsList.fromRows(dynamic rows) {
    final list = rows is List
        ? rows
            .whereType<Map>()
            .map((e) => PharmacyPrescriptionRow.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false)
        : const <PharmacyPrescriptionRow>[];
    return PharmacyPrescriptionsList(rows: list);
  }
}

/// One Prescriptions-tab row — a claimed `medication_requests` script + its dispense
/// rollup. Carries the drug label (revealed post-claim), the patient App-ID (the only
/// patient reference), the fill state the "Resume ›" / "Dispensed n×" affordances
/// render on, and the raw status the chip disambiguates.
class PharmacyPrescriptionRow {
  const PharmacyPrescriptionRow({
    required this.id,
    this.patientAppId,
    this.lane = 'pending',
    this.status,
    this.codeCode,
    this.codeDisplay,
    this.authoredOn,
    this.acceptedAt,
    this.dispenseQuantity,
    this.dispenseUnit,
    this.dispensedSoFar = 0,
    this.dispenseCount = 0,
  });

  /// The `medication_requests` id — the "Resume ›" target (the dispense screen is
  /// keyed by the script id).
  final String id;

  /// The patient's opaque App-ID (the ONLY patient reference).
  final String? patientAppId;

  /// The RPC lane: `pending` | `partially_filled` | `dispensed` | `declined`.
  final String lane;

  /// The raw `medication_requests.status` (active / on-hold / completed / …) — used
  /// only to disambiguate an on-hold row inside the pending lane.
  final String? status;
  final String? codeCode;
  final String? codeDisplay;
  final DateTime? authoredOn;
  final DateTime? acceptedAt;

  /// The per-fill authorised quantity (N); NULL for an open-ended repeat script.
  final num? dispenseQuantity;
  final String? dispenseUnit;

  /// The quantity dispensed within the current fill episode (the "8 of 14" numerator).
  final num dispensedSoFar;

  /// The number of completed dispenses (the "Dispensed n×" counter — D6-16).
  final int dispenseCount;

  /// The drug label — display, else the raw code, else a neutral dash. Present here
  /// because these are CLAIMED scripts (the D6-28 mask applies pre-claim only).
  String get drugLabel {
    final display = codeDisplay?.trim();
    if (display != null && display.isNotEmpty) return display;
    final code = codeCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return '—';
  }

  /// The App-ID label, else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  /// An open-ended repeat script (no fixed per-fill quantity) — its progress is the
  /// dispense COUNTER, not a balance (D6-16).
  bool get isOpenEnded => dispenseQuantity == null;

  /// The best date to show / sort by — claimed (accepted) else authored.
  DateTime? get effectiveDate => acceptedAt ?? authoredOn;

  /// The status chip bucket (see [PharmacyPrescriptionStatusGroup]).
  PharmacyPrescriptionStatusGroup get statusGroup {
    switch (lane) {
      case 'dispensed':
        return PharmacyPrescriptionStatusGroup.dispensed;
      case 'declined':
        return PharmacyPrescriptionStatusGroup.declined;
      case 'partially_filled':
        return PharmacyPrescriptionStatusGroup.partiallyFilled;
      default: // pending
        return status == 'on-hold'
            ? PharmacyPrescriptionStatusGroup.onHold
            : PharmacyPrescriptionStatusGroup.pending;
    }
  }

  /// Only a PARTIALLY-FILLED row resumes back into the dispense screen where it was
  /// left (D6-12). A dispensed / declined / pending row has no "Resume ›" (corrections
  /// happen inside the dispense record, D6-17; a first fill starts from the detail).
  bool get isResumable => lane == 'partially_filled';

  /// CLIENT-side search predicate (lower-cased query). Matches App-ID, drug label, or
  /// the ISO display date.
  bool matches(String lowerQuery) {
    if (appIdLabel.toLowerCase().contains(lowerQuery)) return true;
    if (drugLabel.toLowerCase().contains(lowerQuery)) return true;
    final d = effectiveDate;
    if (d != null) {
      final iso = '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      if (iso.contains(lowerQuery)) return true;
    }
    return false;
  }

  factory PharmacyPrescriptionRow.fromJson(Map<String, dynamic> json) =>
      PharmacyPrescriptionRow(
        id: json['id'] as String,
        patientAppId: json['patient_app_id'] as String?,
        lane: (json['lane'] as String?) ?? 'pending',
        status: json['status'] as String?,
        codeCode: json['medication_code_code'] as String?,
        codeDisplay: json['medication_code_display'] as String?,
        authoredOn: _date(json['authored_on']),
        acceptedAt: _date(json['accepted_at']),
        dispenseQuantity: _num(json['dispense_quantity']),
        dispenseUnit: json['dispense_unit'] as String?,
        dispensedSoFar: _num(json['dispensed_so_far']) ?? 0,
        dispenseCount: _int(json['dispense_count']),
      );
}

// ── Shared defensive parsers (mirror lab_results_list.dart) ─────────────────────
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

num? _num(dynamic v) => switch (v) {
      final num n => n,
      final String s => num.tryParse(s),
      _ => null,
    };

int _int(dynamic v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? 0,
      _ => 0,
    };
