import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../onboarding/data/w13_rpc.dart';

/// The symptom navigator (T5) and the public care directory (T4).
/// Everything returns the server's JSON; screens read it with [w13Map]/[w13List].
class FindCareRepository {
  FindCareRepository(this._call);

  final RpcCaller _call;

  /// Red flags, areas, questions and emergency numbers. [locale] is 'en' or 'ur'.
  Future<Map<String, dynamic>> navigatorConfig(String locale) =>
      w13Rpc(_call, 'api_get_symptom_navigator_config', {'p_locale': locale});

  /// `{session_id, gate: 'emergency'|'clear', emergency?: {contacts, instruction}}`
  Future<Map<String, dynamic>> start(String locale, List<String> redFlags, String requestId) =>
      w13Rpc(_call, 'api_start_symptom_navigation', {
        'p_locale': locale,
        'p_red_flags': redFlags,
        'p_request_id': requestId,
      });

  /// `{next_questions: [question id], done}`
  Future<Map<String, dynamic>> answer(String sessionId, Map<String, dynamic> payload) =>
      w13Rpc(_call, 'api_submit_symptom_answers', {
        'p_session_id': sessionId,
        'p_payload': payload,
        'p_request_id': newRequestId(),
      });

  /// `{urgency, specialty_codes: [{code, display, why}], care_setting, reason_plain, disclaimer_key, ...}`
  Future<Map<String, dynamic>> finalize(String sessionId, String requestId) =>
      w13Rpc(_call, 'api_finalize_symptom_navigation', {
        'p_session_id': sessionId,
        'p_request_id': requestId,
      });

  /// `{items: [card], next_cursor}`. [kind]: doctor | dentist | clinic | hospital.
  Future<Map<String, dynamic>> search({
    String? query,
    String? specialtyCode,
    String? city,
    String? kind,
    String? cursor,
  }) =>
      w13Rpc(_call, 'api_public_search_care', {
        'p_query': (query?.trim().isEmpty ?? true) ? null : query!.trim(),
        'p_specialty_code': specialtyCode,
        'p_city': (city?.trim().isEmpty ?? true) ? null : city!.trim(),
        'p_kind': kind,
        'p_mode': null,
        'p_gender': null,
        'p_language': null,
        'p_available_within_days': null,
        'p_cursor': cursor,
        'p_limit': 20,
        'p_client_key': null,
      });

  Future<Map<String, dynamic>> practitioner(String slug) =>
      w13Rpc(_call, 'api_public_get_practitioner', {'p_slug': slug, 'p_client_key': null});

  Future<Map<String, dynamic>> facility(String slug) =>
      w13Rpc(_call, 'api_public_get_facility', {'p_slug': slug, 'p_client_key': null});
}

final findCareRepositoryProvider =
    Provider<FindCareRepository>((ref) => FindCareRepository(ref.watch(w13RpcCallerProvider)));

final practitionerProfileProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, slug) => ref.watch(findCareRepositoryProvider).practitioner(slug),
);

final facilityProfileProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, slug) => ref.watch(findCareRepositoryProvider).facility(slug),
);

/// "Rs 1,500" from `{amount_minor, currency}` (PKR has 2 minor digits), or null.
String? formatFee(Object? fee) {
  final f = w13Map(fee);
  final minor = (f?['amount_minor'] as num?)?.toInt();
  if (f == null || minor == null) return null;
  final major = (minor / 100).round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final currency = f['currency'] as String? ?? 'PKR';
  return currency == 'PKR' ? 'Rs $major' : '$currency $major';
}
