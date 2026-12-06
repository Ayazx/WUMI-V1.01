/// Strongly typed models & repository for Rehabilitation Care Plans
/// backed by migration `20261206000247_rehabilitation_care_plans.sql`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

enum RehabEventKind {
  baseline('baseline', 'Baseline'),
  progress('progress', 'Progress'),
  discharge('discharge', 'Discharge');

  const RehabEventKind(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static RehabEventKind fromWire(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'baseline' => RehabEventKind.baseline,
      'discharge' => RehabEventKind.discharge,
      _ => RehabEventKind.progress,
    };
  }
}

class RehabJournalEntry {
  const RehabJournalEntry({
    required this.sequence,
    required this.encounterId,
    required this.kind,
    required this.recordedAt,
    required this.content,
  });

  final int sequence;
  final String encounterId;
  final RehabEventKind kind;
  final DateTime recordedAt;
  final Map<String, dynamic> content;

  factory RehabJournalEntry.fromJson(Map<String, dynamic> json) {
    final cRaw = json['content'];
    return RehabJournalEntry(
      sequence: (json['sequence'] as num?)?.toInt() ?? 0,
      encounterId: json['encounter_id']?.toString() ?? '',
      kind: RehabEventKind.fromWire(json['kind']),
      recordedAt: DateTime.tryParse(json['recorded_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      content: cRaw is Map ? Map<String, dynamic>.from(cRaw) : <String, dynamic>{},
    );
  }
}

class RehabilitationPlan {
  const RehabilitationPlan({
    required this.id,
    required this.title,
    required this.status,
    required this.targetMetric,
    required this.targetValue,
    this.currentValue,
    required this.careInstructions,
    required this.version,
    this.nextReviewDate,
    this.journal = const <RehabJournalEntry>[],
  });

  final String id;
  final String title;
  final String status;
  final String targetMetric;
  final String targetValue;
  final String? currentValue;
  final String careInstructions;
  final int version;
  final String? nextReviewDate;
  final List<RehabJournalEntry> journal;

  bool get isActive => status == 'active';

  factory RehabilitationPlan.fromJson(Map<String, dynamic> json) {
    final jRaw = json['journal'] as List<dynamic>? ?? const <dynamic>[];
    return RehabilitationPlan(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      status: json['status']?.toString() ?? 'active',
      targetMetric: json['target_metric']?.toString() ?? '',
      targetValue: json['target_value']?.toString() ?? '',
      currentValue: json['current_value']?.toString(),
      careInstructions: json['care_instructions']?.toString() ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      nextReviewDate: json['next_review_date']?.toString(),
      journal: jRaw
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => RehabJournalEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class RehabilitationWorkspace {
  const RehabilitationWorkspace({
    required this.editable,
    required this.plans,
  });

  final bool editable;
  final List<RehabilitationPlan> plans;

  factory RehabilitationWorkspace.fromJson(Map<String, dynamic> json) {
    final rawPlans = json['plans'] as List<dynamic>? ?? const <dynamic>[];
    return RehabilitationWorkspace(
      editable: json['editable'] == true,
      plans: rawPlans
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => RehabilitationPlan.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class RehabilitationRepository {
  const RehabilitationRepository(this._supabase);
  final SupabaseClient _supabase;

  Future<RehabilitationWorkspace> getWorkspace({
    required String facilityId,
    required String encounterId,
  }) async {
    final raw = await _supabase.rpc(
      'api_get_rehabilitation_workspace',
      params: <String, dynamic>{
        'p_facility_id': facilityId.trim(),
        'p_encounter_id': encounterId.trim(),
      },
    );
    if (raw is Map) {
      return RehabilitationWorkspace.fromJson(Map<String, dynamic>.from(raw));
    }
    return const RehabilitationWorkspace(editable: false, plans: <RehabilitationPlan>[]);
  }

  Future<String> createPlan({
    required String facilityId,
    required String encounterId,
    required String requestId,
    required String title,
    required String baseline,
    required String metric,
    required String target,
    required String instructions,
    required DateTime reviewDate,
  }) async {
    final isoDate =
        '${reviewDate.year.toString().padLeft(4, '0')}-${reviewDate.month.toString().padLeft(2, '0')}-${reviewDate.day.toString().padLeft(2, '0')}';
    final raw = await _supabase.rpc(
      'api_create_rehabilitation_plan',
      params: <String, dynamic>{
        'p_facility_id': facilityId.trim(),
        'p_encounter_id': encounterId.trim(),
        'p_request_id': requestId.trim(),
        'p_title': title.trim(),
        'p_baseline': baseline.trim(),
        'p_metric': metric.trim(),
        'p_target': target.trim(),
        'p_instructions': instructions.trim(),
        'p_review_date': isoDate,
      },
    );
    if (raw is Map) return raw['plan_id']?.toString() ?? '';
    return '';
  }

  Future<int> recordUpdate({
    required String facilityId,
    required String encounterId,
    required String planId,
    required String requestId,
    required int version,
    required String kind,
    required String note,
    required String current,
    DateTime? reviewDate,
    String? disposition,
    String? instructions,
  }) async {
    final isoDate = reviewDate == null
        ? null
        : '${reviewDate.year.toString().padLeft(4, '0')}-${reviewDate.month.toString().padLeft(2, '0')}-${reviewDate.day.toString().padLeft(2, '0')}';
    final raw = await _supabase.rpc(
      'api_record_rehabilitation_update',
      params: <String, dynamic>{
        'p_facility_id': facilityId.trim(),
        'p_encounter_id': encounterId.trim(),
        'p_plan_id': planId.trim(),
        'p_request_id': requestId.trim(),
        'p_version': version,
        'p_kind': kind,
        'p_note': note.trim(),
        'p_current': current.trim(),
        'p_review_date': isoDate,
        'p_disposition': disposition,
        'p_instructions': instructions?.trim(),
      },
    );
    if (raw is Map) return (raw['version'] as num?)?.toInt() ?? version;
    return version;
  }
}
