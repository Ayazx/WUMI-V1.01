import 'package:supabase_flutter/supabase_flutter.dart';

import 'care_message_models.dart';

/// Repository wrapping the 0218 care messaging RPCs:
/// - `api_send_care_message`
/// - `api_list_care_messages`
/// - `api_mark_care_messages_read`
class CareMessageRepository {
  const CareMessageRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Sends a care message via `api_send_care_message` and returns the created
  /// message UUID.
  Future<String> sendMessage({
    required String patientId,
    required String facilityId,
    required String body,
    CareMessageCategory category = CareMessageCategory.general,
    String? replyToId,
  }) async {
    final trimmedReply = replyToId?.trim();
    final raw = await _supabase.rpc(
      'api_send_care_message',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id': facilityId.trim(),
        'p_body': body.trim(),
        'p_category': category.wireValue,
        'p_reply_to_id': (trimmedReply != null && trimmedReply.isNotEmpty)
            ? trimmedReply
            : null,
      },
    );
    return raw?.toString() ?? '';
  }

  /// Lists chronological care messages via `api_list_care_messages`.
  ///
  /// When [patientId] is `null`, the RPC resolves the caller's own patient row.
  Future<List<CareMessage>> listMessages({
    String? patientId,
    String? facilityId,
    int limit = 50,
  }) async {
    final trimmedPatient = patientId?.trim();
    final trimmedFacility = facilityId?.trim();
    final clampedLimit = limit.clamp(1, 200);

    final raw = await _supabase.rpc(
      'api_list_care_messages',
      params: <String, dynamic>{
        'p_patient_id': (trimmedPatient != null && trimmedPatient.isNotEmpty)
            ? trimmedPatient
            : null,
        'p_facility_id': (trimmedFacility != null && trimmedFacility.isNotEmpty)
            ? trimmedFacility
            : null,
        'p_limit': clampedLimit,
      },
    );
    return _parseList(raw);
  }

  /// Marks unread counterpart messages in a patient-facility thread as read
  /// via `api_mark_care_messages_read` and returns the updated row count.
  Future<int> markMessagesRead({
    required String patientId,
    required String facilityId,
  }) async {
    final raw = await _supabase.rpc(
      'api_mark_care_messages_read',
      params: <String, dynamic>{
        'p_patient_id': patientId.trim(),
        'p_facility_id': facilityId.trim(),
      },
    );
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? 0;
  }

  static List<CareMessage> _parseList(Object? raw) {
    if (raw is! List) return const <CareMessage>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((row) => CareMessage.fromJson(_normalizeMap(row)))
        .where((m) => m.id.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, dynamic> _normalizeMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }
}
