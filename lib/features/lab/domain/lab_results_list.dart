import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The Results-tab status filter (LAB-03, D5-27). Maps the UI chips onto the
/// `api_get_lab_results` GROUP keys (…0088): [all] → no filter, [draft] →
/// registered/partial, [preliminary] → preliminary, [finalized] →
/// final/amended/corrected/appended. `Draft` is surfaced first (drafts are the
/// resumable work); `finalized` avoids the `final` keyword clash.
enum LabResultsFilter { all, draft, preliminary, finalized }

extension LabResultsFilterQuery on LabResultsFilter {
  /// The `p_status_filter` value the RPC expects (null = all statuses).
  String? get statusFilter => switch (this) {
        LabResultsFilter.all => null,
        LabResultsFilter.draft => 'draft',
        LabResultsFilter.preliminary => 'preliminary',
        LabResultsFilter.finalized => 'final',
      };
}

/// The display group a report's raw FHIR status collapses into for the Results
/// tab. diagnostic_reports.status is the full FHIR vocabulary
/// (registered|partial|preliminary|final|amended|… — …0032), but the tab shows
/// three buckets mapped to the §2.6 clinical-status tokens:
///   [draft] → `pending` (slate) · [preliminary] → `labAbnormal` (amber) ·
///   [finalized] → `labNormal` (green).
enum LabReportStatusGroup { draft, preliminary, finalized }

/// The "My results" list returned by `public.api_get_lab_results` (…0088) — every
/// diagnostic_report this lab HOLDS (accepted_by_org ∈ its memberships), App-ID
/// only (D5-31, never a patient name). Plain-immutable with a defensive `fromRows`
/// (mirrors [LabInbox] / [WorklistSummary]) — deliberately NOT `@freezed`
/// (Freezed 3 json-delegation trap for manual-fromJson DTOs, RESEARCH L116).
class LabResultsList {
  const LabResultsList({this.reports = const []});

  const LabResultsList.empty() : reports = const [];

  final List<LabReportRow> reports;

  bool get isEmpty => reports.isEmpty;

  /// A CLIENT-side search over the already-loaded page (this is bounded "my work",
  /// so instant in-memory filtering beats a per-keystroke refetch; the server-side
  /// `p_search` remains available + pgTAP-verified for large sets). Matches App-ID
  /// / test label / the two display date formats, case-insensitively.
  List<LabReportRow> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return reports;
    return reports
        .where((r) => r.matches(q))
        .toList(growable: false);
  }

  /// Parses the bare jsonb ARRAY `api_get_lab_results` returns. Absent / non-list
  /// input → an empty list (never a crash), so a partial projection renders
  /// gracefully.
  factory LabResultsList.fromRows(dynamic rows) {
    final list = rows is List
        ? rows
            .whereType<Map>()
            .map((e) => LabReportRow.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false)
        : const <LabReportRow>[];
    return LabResultsList(reports: list);
  }
}

/// One Results-tab row — a `diagnostic_reports` report this lab holds. Carries a
/// **minimal, name-free** reference (App-ID · test · report status · date), plus
/// the [serviceRequestId] the "Resume ›" affordance needs to reopen the draft
/// grid (which is keyed by ORDER id, not report id).
class LabReportRow {
  const LabReportRow({
    required this.id,
    this.serviceRequestId,
    this.patientAppId,
    this.status,
    this.codeSystem,
    this.codeCode,
    this.codeDisplay,
    this.priority = OrderPriority.routine,
    this.issuedAt,
    this.updatedAt,
  });

  final String id;

  /// The order this report belongs to — the "Resume ›" target (grid is keyed by
  /// order id). Null only for a malformed row.
  final String? serviceRequestId;

  /// The patient's opaque App-ID (the ONLY patient reference, D5-31).
  final String? patientAppId;

  /// The raw FHIR report status (registered/partial/preliminary/final/amended/…).
  final String? status;
  final String? codeSystem;
  final String? codeCode;
  final String? codeDisplay;
  final OrderPriority priority;

  /// When the report was published (final); null for an unpublished draft.
  final DateTime? issuedAt;

  /// Last edit — the fallback date/sort key for a draft (never published).
  final DateTime? updatedAt;

  /// The test label — LOINC display, else the raw code, else a neutral dash.
  String get testLabel {
    final display = codeDisplay?.trim();
    if (display != null && display.isNotEmpty) return display;
    final code = codeCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return '—';
  }

  /// The App-ID label (App-ID only, D5-31), else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  /// The best date to show / sort by — issued (published) else last-updated.
  DateTime? get effectiveDate => issuedAt ?? updatedAt;

  /// The display bucket for the status chip + filter (see [LabReportStatusGroup]).
  LabReportStatusGroup get statusGroup {
    switch (status) {
      case 'preliminary':
        return LabReportStatusGroup.preliminary;
      case 'final':
      case 'amended':
      case 'corrected':
      case 'appended':
        return LabReportStatusGroup.finalized;
      // 'registered' / 'partial' / anything else (cancelled/entered-in-error/
      // unknown are edge, never surfaced by a normal publish) → treated as draft.
      default:
        return LabReportStatusGroup.draft;
    }
  }

  /// Only a DRAFT report is resumable — a published report has no "Resume ›"
  /// (corrections happen inside the report, D5-18).
  bool get isDraft => statusGroup == LabReportStatusGroup.draft;

  /// CLIENT-side search predicate (lower-cased query). Matches App-ID, test label,
  /// or either display date format (`2026-07-13` / `13 Jul 2026`).
  bool matches(String lowerQuery) {
    if (appIdLabel.toLowerCase().contains(lowerQuery)) return true;
    if (testLabel.toLowerCase().contains(lowerQuery)) return true;
    final d = effectiveDate;
    if (d != null) {
      final iso = '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      if (iso.contains(lowerQuery)) return true;
    }
    return false;
  }

  factory LabReportRow.fromJson(Map<String, dynamic> json) => LabReportRow(
        id: json['id'] as String,
        serviceRequestId: json['service_request_id'] as String?,
        patientAppId: json['patient_app_id'] as String?,
        status: json['status'] as String?,
        codeSystem: json['code_system'] as String?,
        codeCode: json['code_code'] as String?,
        codeDisplay: json['code_display'] as String?,
        priority: _priority(json['priority']),
        issuedAt: _date(json['issued_at']),
        updatedAt: _date(json['updated_at']),
      );
}

// ── Shared defensive parsers (mirror lab_inbox.dart / worklist_summary.dart) ────
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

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
