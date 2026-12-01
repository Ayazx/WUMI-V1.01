import 'package:flutter/material.dart' show DateTimeRange;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/timeline_entry.dart';

/// A non-localized fallback used ONLY when a failure escapes the initial page
/// load (whose message is rendered by the screen's `.when(error:)`); every
/// user-initiated call passes the localized string.
const String _fallbackMessage = 'Could not load your timeline.';

/// A typed failure for the medical-timeline read (PAT-01). Carries a user-safe,
/// already-localized message; mirrors [ConsentException]'s shape
/// (`lib/features/consent/data/consent_repository.dart`).
class TimelineException implements Exception {
  const TimelineException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'TimelineException: $message';
}

/// Typed event row returned by `api_get_patient_longitudinal_timeline` (0214).
class LongitudinalTimelineEvent {
  const LongitudinalTimelineEvent({
    required this.id,
    required this.eventType,
    required this.category,
    required this.title,
    this.status,
    this.occurredAt,
    this.facilityId,
    this.facilityName,
    this.isProvisional = false,
    this.isVaulted = false,
    this.details = const <String, dynamic>{},
  });

  final String id;
  final String eventType;
  final String category;
  final String title;
  final String? status;
  final DateTime? occurredAt;
  final String? facilityId;
  final String? facilityName;
  final bool isProvisional;
  final bool isVaulted;
  final Map<String, dynamic> details;

  /// True when a lab event carries critical (`LL`/`HH`/escalated) results.
  bool get isCriticalLab {
    if (details['has_critical'] == true || details['is_critical'] == true) {
      return true;
    }
    final interp = details['interpretation']?.toString();
    return interp == 'LL' || interp == 'HH';
  }

  /// True when a lab event carries abnormal (`L`/`H`/`A`) results.
  bool get hasAbnormalLab => details['has_abnormal'] == true;

  factory LongitudinalTimelineEvent.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    final details = rawDetails is Map
        ? rawDetails.map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};
    return LongitudinalTimelineEvent(
      id: (json['id'] as String?) ?? '',
      eventType: (json['event_type'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      status: json['status'] as String?,
      occurredAt: json['occurred_at'] is String
          ? DateTime.tryParse(json['occurred_at'] as String)
          : null,
      facilityId: json['facility_id'] as String?,
      facilityName: json['facility_name'] as String?,
      isProvisional: json['is_provisional'] == true,
      isVaulted: json['is_vaulted'] == true,
      details: details,
    );
  }
}

/// Paginated response from `api_get_patient_longitudinal_timeline` (0214).
class LongitudinalTimelinePage {
  const LongitudinalTimelinePage({
    required this.patientId,
    required this.total,
    required this.limit,
    required this.offset,
    required this.events,
  });

  final String patientId;
  final int total;
  final int limit;
  final int offset;
  final List<LongitudinalTimelineEvent> events;

  factory LongitudinalTimelinePage.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];
    final events = rawEvents is List
        ? rawEvents
            .whereType<Map>()
            .map(
              (m) => LongitudinalTimelineEvent.fromJson(
                m.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList(growable: false)
        : const <LongitudinalTimelineEvent>[];
    return LongitudinalTimelinePage(
      patientId: (json['patient_id'] as String?) ?? '',
      total: (json['total'] as num?)?.toInt() ?? events.length,
      limit: (json['limit'] as num?)?.toInt() ?? 100,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      events: events,
    );
  }
}

/// Thin wrapper over `public.api_get_my_timeline` (migration …0048) — the ONLY
/// plaintext timeline read path (T-03-09: the RPC decrypts narratives
/// server-side; a direct `encounters.select()` would return ciphertext under
/// caller RLS). NO business logic, NO Riverpod — mirrors [ConsentRepository]'s
/// shape.
class TimelineRepository {
  TimelineRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's own reverse-chronological medical timeline, optionally
  /// filtered by [types] / [range] / [facilityId], paginated by [limit]/[offset].
  ///
  /// [errorMessage] is the already-localized string wrapped into the thrown
  /// [TimelineException] on any failure — a server rejection (`PostgrestException`)
  /// or a connectivity-level failure (the shared `looksOffline` boundary, WR-03).
  /// It is OPTIONAL: the initial page load is surfaced through the notifier's
  /// [AsyncValue] and rendered with the localized string by the screen's
  /// `.when(error:)`, so `build()` need not thread a message through; the
  /// user-initiated filter re-query passes the localized string explicitly.
  /// Non-network unknowns still rethrow.
  Future<List<TimelineEntry>> loadTimeline({
    String? errorMessage,
    List<TimelineEntryType>? types,
    DateTimeRange? range,
    String? facilityId,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_my_timeline', params: {
        'p_types': (types == null || types.isEmpty)
            ? null
            : types.map(TimelineEntry.entryTypeToWire).toList(growable: false),
        'p_from': range?.start.toIso8601String(),
        'p_to': range?.end.toIso8601String(),
        'p_facility_id': facilityId,
        'p_limit': limit,
        'p_offset': offset,
      }) as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(TimelineEntry.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw TimelineException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      // WR-03 — the shared connectivity-failure boundary (`looksOffline`):
      // a bare ClientException/SocketException (NOT a PostgrestException) must
      // not escape the repository uncaught (ENGINEERING.md §2 principle 8).
      if (looksOffline(e)) {
        throw TimelineException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Loads the unified longitudinal timeline with category filtering and
  /// critical lab badges via `api_get_patient_longitudinal_timeline` (0214).
  Future<LongitudinalTimelinePage> loadLongitudinalTimeline({
    required String patientId,
    String? organizationId,
    List<String>? categories,
    int limit = 100,
    int offset = 0,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_get_patient_longitudinal_timeline',
        params: {
          'p_patient_id': patientId,
          'p_organization_id': organizationId,
          'p_categories':
              (categories == null || categories.isEmpty) ? null : categories,
          'p_limit': limit,
          'p_offset': offset,
        },
      );
      final map = result is Map
          ? result.map((k, v) => MapEntry(k.toString(), v))
          : const <String, dynamic>{};
      return LongitudinalTimelinePage.fromJson(map);
    } on PostgrestException {
      throw TimelineException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw TimelineException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
