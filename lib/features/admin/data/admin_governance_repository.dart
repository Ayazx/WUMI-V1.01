import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';

/// Outcomes enforced by migration 0210 (`break_glass_reviews.outcome`).
enum BreakGlassReviewOutcome {
  justified('justified', 'Justified'),
  unjustified('unjustified', 'Unjustified'),
  needsFollowUp('needs_follow_up', 'Needs follow-up');

  const BreakGlassReviewOutcome(this.wire, this.label);

  final String wire;
  final String label;
}

class AdminGovernanceException implements Exception {
  const AdminGovernanceException(this.message);

  final String message;

  @override
  String toString() => 'AdminGovernanceException: $message';
}

class BreakGlassReviewInfo {
  const BreakGlassReviewInfo({
    required this.outcome,
    this.reviewerName,
    this.reviewedAt,
    this.note,
  });

  final String outcome;
  final String? reviewerName;
  final DateTime? reviewedAt;
  final String? note;

  factory BreakGlassReviewInfo.fromJson(Map<String, dynamic> json) =>
      BreakGlassReviewInfo(
        outcome: (json['outcome'] as String?) ?? '',
        reviewerName: json['reviewer_name'] as String?,
        reviewedAt: json['reviewed_at'] is String
            ? DateTime.tryParse(json['reviewed_at'] as String)
            : null,
        note: json['note'] as String?,
      );
}

class BreakGlassEventItem {
  const BreakGlassEventItem({
    required this.grantId,
    required this.patientAppId,
    required this.actorName,
    required this.reasonCode,
    required this.reason,
    this.startedAt,
    this.expiresAt,
    this.isLive = false,
    this.review,
  });

  final String grantId;
  final String patientAppId;
  final String actorName;
  final String reasonCode;
  final String reason;
  final DateTime? startedAt;
  final DateTime? expiresAt;
  final bool isLive;
  final BreakGlassReviewInfo? review;

  bool get isPendingReview => review == null;

  factory BreakGlassEventItem.fromJson(Map<String, dynamic> json) {
    final rawReview = json['review'];
    return BreakGlassEventItem(
      grantId: (json['grant_id'] as String?) ?? '',
      patientAppId: (json['patient_app_id'] as String?) ?? '',
      actorName: (json['actor_name'] as String?) ?? 'Staff member',
      reasonCode: (json['reason_code'] as String?) ?? 'emergency_treatment',
      reason: (json['reason'] as String?) ?? '',
      startedAt: json['started_at'] is String
          ? DateTime.tryParse(json['started_at'] as String)
          : null,
      expiresAt: json['expires_at'] is String
          ? DateTime.tryParse(json['expires_at'] as String)
          : null,
      isLive: json['is_live'] == true,
      review: rawReview is Map
          ? BreakGlassReviewInfo.fromJson(
              rawReview.map((k, v) => MapEntry(k.toString(), v)),
            )
          : null,
    );
  }
}

class BreakGlassEventsPage {
  const BreakGlassEventsPage({
    required this.facilityId,
    required this.total,
    required this.pendingReview,
    required this.events,
  });

  final String facilityId;
  final int total;
  final int pendingReview;
  final List<BreakGlassEventItem> events;

  factory BreakGlassEventsPage.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];
    final events = rawEvents is List
        ? rawEvents
            .whereType<Map>()
            .map(
              (m) => BreakGlassEventItem.fromJson(
                m.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList(growable: false)
        : const <BreakGlassEventItem>[];
    return BreakGlassEventsPage(
      facilityId: (json['facility_id'] as String?) ?? '',
      total: (json['total'] as num?)?.toInt() ?? events.length,
      pendingReview: (json['pending_review'] as num?)?.toInt() ?? 0,
      events: events,
    );
  }
}

class SettlementBatchItem {
  const SettlementBatchItem({
    required this.id,
    required this.periodKind,
    required this.periodStart,
    required this.periodEnd,
    required this.currency,
    required this.paymentCount,
    required this.grossCollected,
    required this.platformFee,
    required this.netPayable,
    required this.status,
  });

  final String id;
  final String periodKind;
  final String periodStart;
  final String periodEnd;
  final String currency;
  final int paymentCount;
  final double grossCollected;
  final double platformFee;
  final double netPayable;
  final String status;

  factory SettlementBatchItem.fromJson(Map<String, dynamic> json) =>
      SettlementBatchItem(
        id: (json['id'] as String?) ?? '',
        periodKind: (json['period_kind'] as String?) ?? 'daily',
        periodStart: (json['period_start'] as String?) ?? '',
        periodEnd: (json['period_end'] as String?) ?? '',
        currency: (json['currency'] as String?) ?? 'PKR',
        paymentCount: (json['payment_count'] as num?)?.toInt() ?? 0,
        grossCollected: (json['gross_collected'] as num?)?.toDouble() ?? 0,
        platformFee: (json['platform_fee'] as num?)?.toDouble() ?? 0,
        netPayable: (json['net_payable'] as num?)?.toDouble() ?? 0,
        status: (json['status'] as String?) ?? 'reconciled',
      );
}

class SettlementBatchesPage {
  const SettlementBatchesPage({
    required this.organizationId,
    required this.batches,
  });

  final String organizationId;
  final List<SettlementBatchItem> batches;

  factory SettlementBatchesPage.fromJson(Map<String, dynamic> json) {
    final rawBatches = json['batches'];
    final batches = rawBatches is List
        ? rawBatches
            .whereType<Map>()
            .map(
              (m) => SettlementBatchItem.fromJson(
                m.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList(growable: false)
        : const <SettlementBatchItem>[];
    return SettlementBatchesPage(
      organizationId: (json['organization_id'] as String?) ?? '',
      batches: batches,
    );
  }
}

/// Repository for admin governance & settlement RPCs (migrations 0210 & 0213):
/// - `api_list_break_glass_events`
/// - `api_review_break_glass`
/// - `api_list_settlement_batches`
class AdminGovernanceRepository {
  const AdminGovernanceRepository(this._supabase);

  final SupabaseClient _supabase;

  Future<BreakGlassEventsPage> listBreakGlassEvents({
    required String facilityId,
    int days = 30,
    String errorMessage = 'Could not load break-glass events.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_list_break_glass_events',
        params: {
          'p_facility_id': facilityId,
          'p_days': days,
        },
      );
      return BreakGlassEventsPage.fromJson(_asMap(raw));
    } on PostgrestException {
      throw AdminGovernanceException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AdminGovernanceException(errorMessage);
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> reviewBreakGlass({
    required String grantId,
    required String facilityId,
    required BreakGlassReviewOutcome outcome,
    required String note,
    String errorMessage = 'Could not record break-glass review.',
  }) async {
    final trimmed = note.trim();
    if (trimmed.length < 10) {
      throw const AdminGovernanceException(
        'Review note must be at least 10 characters.',
      );
    }
    try {
      final raw = await _supabase.rpc(
        'api_review_break_glass',
        params: {
          'p_grant_id': grantId,
          'p_facility_id': facilityId,
          'p_outcome': outcome.wire,
          'p_note': trimmed,
        },
      );
      return _asMap(raw);
    } on PostgrestException {
      throw AdminGovernanceException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AdminGovernanceException(errorMessage);
      }
      rethrow;
    }
  }

  Future<SettlementBatchesPage> listSettlementBatches({
    required String organizationId,
    int limit = 30,
    String errorMessage = 'Could not load settlement batches.',
  }) async {
    try {
      final raw = await _supabase.rpc(
        'api_list_settlement_batches',
        params: {
          'p_organization_id': organizationId,
          'p_limit': limit,
        },
      );
      return SettlementBatchesPage.fromJson(_asMap(raw));
    } on PostgrestException {
      throw AdminGovernanceException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AdminGovernanceException(errorMessage);
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
    return const <String, dynamic>{};
  }
}

final adminGovernanceRepositoryProvider =
    Provider<AdminGovernanceRepository>((ref) {
  return AdminGovernanceRepository(ref.watch(supabaseClientProvider));
});

final adminBreakGlassEventsProvider = FutureProvider.autoDispose
    .family<BreakGlassEventsPage, String>((ref, facilityId) async {
  return ref
      .watch(adminGovernanceRepositoryProvider)
      .listBreakGlassEvents(facilityId: facilityId);
});

final adminSettlementBatchesProvider = FutureProvider.autoDispose
    .family<SettlementBatchesPage, String>((ref, organizationId) async {
  return ref
      .watch(adminGovernanceRepositoryProvider)
      .listSettlementBatches(organizationId: organizationId);
});
