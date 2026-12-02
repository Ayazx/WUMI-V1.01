import 'package:supabase_flutter/supabase_flutter.dart';

import 'family_models.dart';

/// Repository wrapping the 0220 Family & Dependent Proxy Care RPCs:
/// - `api_create_dependent_patient`
/// - `api_grant_family_proxy`
/// - `api_revoke_family_proxy`
/// - `api_list_my_family_care`
class FamilyRepository {
  const FamilyRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Creates a dependent patient profile linked to the signed-in caller via
  /// `api_create_dependent_patient`.
  Future<CreatedDependentResult> createDependentPatient({
    required String givenName,
    required String familyName,
    required DependentGender gender,
    required DateTime birthDate,
    FamilyRelationship relationship = FamilyRelationship.child,
  }) async {
    final raw = await _supabase.rpc(
      'api_create_dependent_patient',
      params: <String, dynamic>{
        'p_given_name': givenName.trim(),
        'p_family_name': familyName.trim(),
        'p_gender': gender.wireValue,
        'p_birth_date': _isoDate(birthDate),
        'p_relationship': relationship.wireValue,
      },
    );
    return CreatedDependentResult.fromJson(_normalizeMap(raw));
  }

  /// Grants an existing active Wumi user proxy access to the caller's own
  /// patient chart via `api_grant_family_proxy`.
  Future<GrantedProxyResult> grantFamilyProxy({
    required String proxyEmail,
    FamilyRelationship relationship = FamilyRelationship.caregiver,
    bool canManageConsents = false,
  }) async {
    final raw = await _supabase.rpc(
      'api_grant_family_proxy',
      params: <String, dynamic>{
        'p_proxy_email': proxyEmail.trim().toLowerCase(),
        'p_relationship': relationship.wireValue,
        'p_can_manage_consents': canManageConsents,
      },
    );
    return GrantedProxyResult.fromJson(_normalizeMap(raw));
  }

  /// Revokes a family proxy link via `api_revoke_family_proxy`.
  Future<RevokedProxyResult> revokeFamilyProxy(String relationshipId) async {
    final raw = await _supabase.rpc(
      'api_revoke_family_proxy',
      params: <String, dynamic>{
        'p_relationship_id': relationshipId.trim(),
      },
    );
    return RevokedProxyResult.fromJson(_normalizeMap(raw));
  }

  /// Lists the signed-in user's managed dependents and trusted caregivers via
  /// `api_list_my_family_care`.
  Future<FamilyCareSummary> listMyFamilyCare() async {
    final raw = await _supabase.rpc('api_list_my_family_care');
    return FamilyCareSummary.fromJson(_normalizeMap(raw));
  }

  static String _isoDate(DateTime dt) {
    final yyyy = dt.year.toString().padLeft(4, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    return '$yyyy-$mm-$dd';
  }

  static Map<String, dynamic> _normalizeMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }
}
