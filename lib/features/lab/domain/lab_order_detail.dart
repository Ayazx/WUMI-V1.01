import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The AUDITED order-detail projection returned by `public.api_get_lab_order_detail`
/// (migration …0078) — the **post-claim reveal** a lab sees once it has ACCEPTED an
/// order: the order's own fields PLUS the **decrypted** clinical reason (🔓) and
/// minimal demographics (age/sex, D5-33). The decrypt is server-gated to the
/// ACCEPTED branch only (C1/D5-32), so this DTO is only ever built from a successful
/// (post-accept) audited read — the pre-claim inbox surface ([LabOrderRow]) carries
/// none of it.
///
/// Plain-immutable class with a defensive `fromJson` (mirrors [LabOrderRow] /
/// `WorklistSummary`) — deliberately NOT `@freezed` (the Freezed-3 manual-fromJson
/// delegation trap → `undefined _$XFromJson`, RESEARCH L116).
class LabOrderDetail {
  const LabOrderDetail({
    required this.id,
    this.patientAppId,
    this.codeSystem,
    this.codeCode,
    this.codeDisplay,
    this.priority = OrderPriority.routine,
    this.status,
    this.authoredOn,
    this.acceptedByOrg,
    this.reason,
    this.patientAge,
    this.patientSex,
  });

  final String id;

  /// The patient's opaque App-ID (also the ONLY patient reference pre-claim, D5-31).
  final String? patientAppId;
  final String? codeSystem;
  final String? codeCode;
  final String? codeDisplay;
  final OrderPriority priority;
  final String? status;
  final DateTime? authoredOn;

  /// The lab org holding the order — the caller's own lab (the decrypt gate is
  /// accepted-by-my-lab only), never surfaced in the UI; kept for completeness.
  final String? acceptedByOrg;

  /// The DECRYPTED clinical reason (🔓, D5-32) — present only post-accept; may be
  /// null/empty when the ordering clinician gave no reason.
  final String? reason;

  /// Patient age in whole years (server-computed from `birth_date`, D5-33); null if
  /// the patient has no recorded birth date.
  final int? patientAge;

  /// Patient sex / gender (D5-33); null/empty if unrecorded.
  final String? patientSex;

  /// The test label for the hero — the LOINC display, else the raw code, else a
  /// neutral dash (never blank).
  String get testLabel {
    final display = codeDisplay?.trim();
    if (display != null && display.isNotEmpty) return display;
    final code = codeCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return '—';
  }

  /// The App-ID label for a meta row (App-ID only, D5-31), else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  /// The decrypted reason iff non-empty (a blank/whitespace reason → null so the
  /// hero shows the honest "no reason provided" copy rather than an empty line).
  String? get reasonOrNull {
    final r = reason?.trim();
    return (r == null || r.isEmpty) ? null : r;
  }

  factory LabOrderDetail.fromJson(Map<String, dynamic> json) => LabOrderDetail(
        id: json['id'] as String,
        patientAppId: json['patient_app_id'] as String?,
        codeSystem: json['code_system'] as String?,
        codeCode: json['code_code'] as String?,
        codeDisplay: json['code_display'] as String?,
        priority: _priority(json['priority']),
        status: json['status'] as String?,
        authoredOn: _date(json['authored_on']),
        acceptedByOrg: json['accepted_by_org'] as String?,
        reason: json['reason'] as String?,
        patientAge: _int(json['patient_age']),
        patientSex: json['patient_sex'] as String?,
      );
}

// ── Shared defensive parsers (mirror lab_inbox.dart / worklist_summary.dart) ────
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

int? _int(dynamic v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s),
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
