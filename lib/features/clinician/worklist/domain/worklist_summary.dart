import '../../orders/domain/service_order.dart' show OrderPriority;

/// The full D4-02 worklist projection returned by
/// `public.api_get_clinician_worklist` (migration …0064) — the AUDITED daily
/// worklist a clinician opens (today's patients / my open orders / draft
/// encounters), scoped to their own authored rows at the acting facility.
///
/// Plain immutable classes with defensive `fromJson` (mirrors [ClinicianSummary]
/// / [PatientLookupResult]) — an absent slice is an empty list (never a crash) so a
/// partial projection renders gracefully. Every label is already minimal
/// (name/age/sex + ids) and vault-excluded server-side (T-04-29) — the client never
/// receives full PHI in a count.
class WorklistSummary {
  const WorklistSummary({
    this.actingFacility,
    this.actingFacilityName,
    this.membershipCount = 0,
    this.todayPatients = const [],
    this.openOrders = const [],
    this.draftEncounters = const [],
    this.todayPatientCount = 0,
    this.openOrderCount = 0,
    this.draftCount = 0,
  });

  /// The acting-facility id the worklist was scoped to (D4-04) — null for a
  /// clinician with no facility membership.
  final String? actingFacility;

  /// The acting-facility display name (for the Glass-Sky header chip).
  final String? actingFacilityName;

  /// How many facilities the clinician belongs to — drives whether a lightweight
  /// facility picker is offered (>1 → picker; D4-04, full switcher is Phase 8).
  final int membershipCount;

  final List<WorklistPatient> todayPatients;
  final List<WorklistOrder> openOrders;
  final List<WorklistDraft> draftEncounters;

  /// Server-computed counts (the stat tiles read these — NOT `list.length`, so an
  /// upstream `LIMIT` never understates the real total).
  final int todayPatientCount;
  final int openOrderCount;
  final int draftCount;

  /// True iff more than one facility membership → offer the acting-facility picker.
  bool get hasMultipleFacilities => membershipCount > 1;

  /// The open orders that warrant the "Needs attention" triage strip — urgent or
  /// STAT priority (composition ①). Routine orders stay in the plain list below.
  List<WorklistOrder> get attentionOrders {
    final rows = openOrders
        .where((o) => o.priority == OrderPriority.urgent || o.priority == OrderPriority.stat)
        .toList();
    rows.sort((a, b) {
      if (a.priority != b.priority) return a.priority == OrderPriority.stat ? -1 : 1;
      final at = a.authoredOn;
      final bt = b.authoredOn;
      if (at == null && bt != null) return 1;
      if (at != null && bt == null) return -1;
      final timeOrder = at != null && bt != null ? at.compareTo(bt) : 0;
      return timeOrder == 0 ? a.id.compareTo(b.id) : timeOrder;
    });
    return rows;
  }

  /// True iff the "Needs attention" strip has anything to show — a resume-draft or
  /// an urgent/STAT order (composition ①).
  bool get hasNeedsAttention =>
      draftEncounters.isNotEmpty || attentionOrders.isNotEmpty;

  /// True iff there is nothing at all today (drives the "No patients seen yet
  /// today" empty state — the primary body when the day starts).
  bool get isEmpty =>
      todayPatients.isEmpty && openOrders.isEmpty && draftEncounters.isEmpty;

  factory WorklistSummary.fromJson(Map<String, dynamic> json) {
    final counts = (json['counts'] as Map?)?.cast<String, dynamic>() ?? const {};
    return WorklistSummary(
      actingFacility: json['acting_facility'] as String?,
      actingFacilityName: json['acting_facility_name'] as String?,
      membershipCount: _int(json['membership_count']),
      todayPatients: _list(json['today_patients'], WorklistPatient.fromJson),
      openOrders: _list(json['open_orders'], WorklistOrder.fromJson),
      draftEncounters: _list(json['draft_encounters'], WorklistDraft.fromJson),
      todayPatientCount: _int(counts['today_patients']),
      openOrderCount: _int(counts['open_orders']),
      draftCount: _int(counts['draft_encounters']),
    );
  }

  static List<T> _list<T>(dynamic v, T Function(Map<String, dynamic>) parse) =>
      v is! List
          ? const []
          : v
              .whereType<Map>()
              .map((e) => parse(e.cast<String, dynamic>()))
              .toList(growable: false);
}

/// Shared minimal-label helpers for the dense worklist rows (a patient reference is
/// only ever name/age/sex + ids — never full PHI, T-04-29).
mixin _PatientLabel {
  String? get givenName;
  String? get familyName;
  DateTime? get birthDate;
  String? get gender;

  /// "Given Family", trimmed of any missing part.
  String get displayName => [givenName, familyName]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ')
      .trim();

  /// 1–2 letter initials for the honest avatar tile (never a stock face, D4-09).
  String get initials {
    final g = (givenName ?? '').trim();
    final f = (familyName ?? '').trim();
    final buf = StringBuffer();
    if (g.isNotEmpty) buf.write(g[0].toUpperCase());
    if (f.isNotEmpty) buf.write(f[0].toUpperCase());
    final out = buf.toString();
    return out.isEmpty ? '?' : out;
  }

  /// The single-letter sex marker for the dense row ("M" / "F" / first letter).
  String? get genderShort {
    final s = (gender ?? '').trim();
    if (s.isEmpty) return null;
    return s[0].toUpperCase();
  }

  /// Whole years since [birthDate] (null when unknown) — the dense-row age label.
  int? get ageYears {
    final b = birthDate;
    if (b == null) return null;
    final now = DateTime.now();
    var age = now.year - b.year;
    if (now.month < b.month || (now.month == b.month && now.day < b.day)) {
      age -= 1;
    }
    return age < 0 ? null : age;
  }
}

/// One "Patients seen today" row — a patient the clinician has an ENCOUNTER for
/// in the **clinic-local (Asia/Karachi)** calendar day (DISTINCT by patient;
/// D4-02, boundary moved off the UTC server day by migration …0072).
///
/// It is derived from `public.encounters`, never from `public.appointments`: a
/// clinician with a full appointment book and nothing documented yet has an
/// empty list and a `0` count, which is correct and is why the surface copy says
/// SEEN rather than "today's patients" (07-UAT F10). Tap → the point-of-care
/// record.
class WorklistPatient with _PatientLabel {
  const WorklistPatient({
    required this.id,
    this.appId,
    this.givenName,
    this.familyName,
    this.gender,
    this.birthDate,
    this.lastSeen,
  });

  final String id;
  final String? appId;
  @override
  final String? givenName;
  @override
  final String? familyName;
  @override
  final String? gender;
  @override
  final DateTime? birthDate;

  /// The most recent encounter time today (for the "last seen …" metadata).
  final DateTime? lastSeen;

  factory WorklistPatient.fromJson(Map<String, dynamic> json) => WorklistPatient(
        id: json['id'] as String,
        appId: json['app_id'] as String?,
        givenName: json['given_name'] as String?,
        familyName: json['family_name'] as String?,
        gender: json['gender'] as String?,
        birthDate: _date(json['birth_date']),
        lastSeen: _date(json['last_seen']),
      );
}

/// One "My open orders" row — a still-unfulfilled ServiceRequest on the clinician's
/// own encounter. Carries a minimal patient ref + test + priority chip.
class WorklistOrder {
  const WorklistOrder({
    required this.id,
    required this.encounterId,
    required this.patientId,
    this.patientGivenName,
    this.patientFamilyName,
    this.patientAppId,
    this.codeDisplay,
    this.priority = OrderPriority.routine,
    this.status,
    this.fulfillmentActor,
    this.authoredOn,
  });

  final String id;
  final String encounterId;
  final String patientId;
  final String? patientGivenName;
  final String? patientFamilyName;
  final String? patientAppId;
  final String? codeDisplay;
  final OrderPriority priority;
  final String? status;
  final String? fulfillmentActor;
  final DateTime? authoredOn;

  /// True iff the order is patient-fulfillable (DF-46) — shown as a distinct tag.
  bool get isPatientFulfillable => fulfillmentActor == 'patient';

  /// "Given Family" for the order's patient reference.
  String get patientDisplayName => [patientGivenName, patientFamilyName]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ')
      .trim();

  factory WorklistOrder.fromJson(Map<String, dynamic> json) => WorklistOrder(
        id: json['id'] as String,
        encounterId: json['encounter_id'] as String,
        patientId: json['patient_id'] as String,
        patientGivenName: json['patient_given_name'] as String?,
        patientFamilyName: json['patient_family_name'] as String?,
        patientAppId: json['patient_app_id'] as String?,
        codeDisplay: json['code_display'] as String?,
        priority: _priority(json['priority']),
        status: json['status'] as String?,
        fulfillmentActor: json['fulfillment_actor'] as String?,
        authoredOn: _date(json['authored_on']),
      );
}

/// One "Draft encounters" row — the clinician's in-progress encounter (a resume
/// target). Tap → resume documentation.
class WorklistDraft {
  const WorklistDraft({
    required this.id,
    required this.patientId,
    this.patientGivenName,
    this.patientFamilyName,
    this.patientAppId,
    this.organizationId,
    this.classCode,
    this.classDisplay,
    this.periodStart,
    this.status,
  });

  final String id;
  final String patientId;
  final String? patientGivenName;
  final String? patientFamilyName;
  final String? patientAppId;
  final String? organizationId;
  final String? classCode;
  final String? classDisplay;
  final DateTime? periodStart;
  final String? status;

  /// "Given Family" for the draft's patient reference.
  String get patientDisplayName => [patientGivenName, patientFamilyName]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ')
      .trim();

  factory WorklistDraft.fromJson(Map<String, dynamic> json) => WorklistDraft(
        id: json['id'] as String,
        patientId: json['patient_id'] as String,
        patientGivenName: json['patient_given_name'] as String?,
        patientFamilyName: json['patient_family_name'] as String?,
        patientAppId: json['patient_app_id'] as String?,
        organizationId: json['organization_id'] as String?,
        classCode: json['class_code'] as String?,
        classDisplay: json['class_display'] as String?,
        periodStart: _date(json['period_start']),
        status: json['status'] as String?,
      );
}

// ── Shared defensive parsers ──────────────────────────────────────────────────
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

int _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : 0);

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
