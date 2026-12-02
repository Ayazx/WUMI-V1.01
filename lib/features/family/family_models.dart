/// Strongly typed, null-safe models for Family & Dependent Profiles and Proxy
/// Care Delegation backed by migration
/// `20261202000220_family_dependents_and_proxy_care.sql`.
library;

/// Allowed family/caregiver relationship types in `public.patient_relationships`.
enum FamilyRelationship {
  child('child', 'Child'),
  parent('parent', 'Parent'),
  spouse('spouse', 'Spouse'),
  sibling('sibling', 'Sibling'),
  guardian('guardian', 'Guardian'),
  caregiver('caregiver', 'Caregiver');

  const FamilyRelationship(this.wireValue, this.label);

  /// Wire value expected by `0220` RPCs.
  final String wireValue;

  /// Human-readable label for chips and form selectors.
  final String label;

  static FamilyRelationship fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'child' => FamilyRelationship.child,
      'parent' => FamilyRelationship.parent,
      'spouse' => FamilyRelationship.spouse,
      'sibling' => FamilyRelationship.sibling,
      'guardian' => FamilyRelationship.guardian,
      _ => FamilyRelationship.caregiver,
    };
  }
}

/// Allowed gender values for dependent patient creation (`public.patients`).
enum DependentGender {
  female('female', 'Female'),
  male('male', 'Male'),
  other('other', 'Other'),
  unknown('unknown', 'Prefer not to say');

  const DependentGender(this.wireValue, this.label);

  /// Wire value expected by `api_create_dependent_patient`.
  final String wireValue;

  /// Human-readable label.
  final String label;

  static DependentGender fromWire(Object? raw) {
    final normalized = raw?.toString().trim().toLowerCase();
    return switch (normalized) {
      'female' => DependentGender.female,
      'male' => DependentGender.male,
      'other' => DependentGender.other,
      _ => DependentGender.unknown,
    };
  }
}

/// Dependent patient chart managed by the signed-in user as an active proxy.
class FamilyDependent {
  const FamilyDependent({
    required this.relationshipId,
    required this.patientId,
    this.appId,
    this.fullName,
    this.givenName,
    this.familyName,
    required this.gender,
    this.birthDate,
    required this.relationship,
    this.canManageConsents = false,
    this.status = 'active',
    this.createdAt,
  });

  final String relationshipId;
  final String patientId;
  final String? appId;
  final String? fullName;
  final String? givenName;
  final String? familyName;
  final DependentGender gender;
  final DateTime? birthDate;
  final FamilyRelationship relationship;
  final bool canManageConsents;
  final String status;
  final DateTime? createdAt;

  bool get isActive => status.toLowerCase() == 'active';

  /// Best available display name for the dependent.
  String get displayName {
    final full = fullName?.trim();
    if (full != null && full.isNotEmpty) return full;
    final parts = <String>[
      if (givenName != null && givenName!.trim().isNotEmpty) givenName!.trim(),
      if (familyName != null && familyName!.trim().isNotEmpty)
        familyName!.trim(),
    ];
    if (parts.isNotEmpty) return parts.join(' ');
    return 'Family dependent';
  }

  factory FamilyDependent.fromJson(Map<String, dynamic> json) {
    return FamilyDependent(
      relationshipId: _string(json['relationship_id']),
      patientId: _string(json['patient_id']),
      appId: _nullableString(json['app_id']),
      fullName: _nullableString(json['full_name']),
      givenName: _nullableString(json['given_name']),
      familyName: _nullableString(json['family_name']),
      gender: DependentGender.fromWire(json['gender']),
      birthDate: _dateTime(json['birth_date']),
      relationship: FamilyRelationship.fromWire(json['relationship']),
      canManageConsents: _bool(json['can_manage_consents']),
      status: _nullableString(json['status']) ?? 'active',
      createdAt: _dateTime(json['created_at']),
    );
  }
}

/// Trusted caregiver granted active proxy access to the caller's own chart.
class FamilyCaregiver {
  const FamilyCaregiver({
    required this.relationshipId,
    required this.proxyUserId,
    this.caregiverName,
    required this.relationship,
    this.canManageConsents = false,
    this.status = 'active',
    this.createdAt,
  });

  final String relationshipId;
  final String proxyUserId;
  final String? caregiverName;
  final FamilyRelationship relationship;
  final bool canManageConsents;
  final String status;
  final DateTime? createdAt;

  bool get isActive => status.toLowerCase() == 'active';

  /// Display name fallback when `caregiver_name` is absent.
  String get displayName {
    final trimmed = caregiverName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Trusted ${relationship.label.toLowerCase()}';
  }

  factory FamilyCaregiver.fromJson(Map<String, dynamic> json) {
    return FamilyCaregiver(
      relationshipId: _string(json['relationship_id']),
      proxyUserId: _string(json['proxy_user_id']),
      caregiverName: _nullableString(json['caregiver_name']),
      relationship: FamilyRelationship.fromWire(json['relationship']),
      canManageConsents: _bool(json['can_manage_consents']),
      status: _nullableString(json['status']) ?? 'active',
      createdAt: _dateTime(json['created_at']),
    );
  }
}

/// Combined response returned by `api_list_my_family_care`.
class FamilyCareSummary {
  const FamilyCareSummary({
    this.dependents = const <FamilyDependent>[],
    this.caregivers = const <FamilyCaregiver>[],
  });

  final List<FamilyDependent> dependents;
  final List<FamilyCaregiver> caregivers;

  bool get isEmpty => dependents.isEmpty && caregivers.isEmpty;

  int get totalCount => dependents.length + caregivers.length;

  factory FamilyCareSummary.fromJson(Map<String, dynamic> json) {
    final rawDeps = json['dependents'];
    final rawCaregivers = json['caregivers'];

    final deps = rawDeps is List
        ? rawDeps
            .whereType<Map<dynamic, dynamic>>()
            .map((e) => FamilyDependent.fromJson(_normalizeMap(e)))
            .where((d) => d.relationshipId.isNotEmpty)
            .toList(growable: false)
        : const <FamilyDependent>[];

    final cgs = rawCaregivers is List
        ? rawCaregivers
            .whereType<Map<dynamic, dynamic>>()
            .map((e) => FamilyCaregiver.fromJson(_normalizeMap(e)))
            .where((c) => c.relationshipId.isNotEmpty)
            .toList(growable: false)
        : const <FamilyCaregiver>[];

    return FamilyCareSummary(dependents: deps, caregivers: cgs);
  }
}

/// Return payload of `api_create_dependent_patient`.
class CreatedDependentResult {
  const CreatedDependentResult({
    required this.patientId,
    required this.relationshipId,
    this.appId,
    required this.givenName,
    required this.familyName,
    required this.gender,
    this.birthDate,
    required this.relationship,
    this.status = 'active',
  });

  final String patientId;
  final String relationshipId;
  final String? appId;
  final String givenName;
  final String familyName;
  final DependentGender gender;
  final DateTime? birthDate;
  final FamilyRelationship relationship;
  final String status;

  factory CreatedDependentResult.fromJson(Map<String, dynamic> json) {
    return CreatedDependentResult(
      patientId: _string(json['patient_id']),
      relationshipId: _string(json['relationship_id']),
      appId: _nullableString(json['app_id']),
      givenName: _string(json['given_name']),
      familyName: _string(json['family_name']),
      gender: DependentGender.fromWire(json['gender']),
      birthDate: _dateTime(json['birth_date']),
      relationship: FamilyRelationship.fromWire(json['relationship']),
      status: _nullableString(json['status']) ?? 'active',
    );
  }
}

/// Return payload of `api_grant_family_proxy`.
class GrantedProxyResult {
  const GrantedProxyResult({
    required this.relationshipId,
    required this.patientId,
    required this.proxyUserId,
    required this.relationship,
    required this.canManageConsents,
    this.status = 'active',
  });

  final String relationshipId;
  final String patientId;
  final String proxyUserId;
  final FamilyRelationship relationship;
  final bool canManageConsents;
  final String status;

  factory GrantedProxyResult.fromJson(Map<String, dynamic> json) {
    return GrantedProxyResult(
      relationshipId: _string(json['relationship_id']),
      patientId: _string(json['patient_id']),
      proxyUserId: _string(json['proxy_user_id']),
      relationship: FamilyRelationship.fromWire(json['relationship']),
      canManageConsents: _bool(json['can_manage_consents']),
      status: _nullableString(json['status']) ?? 'active',
    );
  }
}

/// Return payload of `api_revoke_family_proxy`.
class RevokedProxyResult {
  const RevokedProxyResult({
    required this.relationshipId,
    required this.status,
    this.revokedAt,
  });

  final String relationshipId;
  final String status;
  final DateTime? revokedAt;

  factory RevokedProxyResult.fromJson(Map<String, dynamic> json) {
    return RevokedProxyResult(
      relationshipId: _string(json['relationship_id']),
      status: _nullableString(json['status']) ?? 'inactive',
      revokedAt: _dateTime(json['revoked_at']),
    );
  }
}

/// Payload emitted by `AddDependentSheet` when creating a new dependent.
class CreateDependentPayload {
  const CreateDependentPayload({
    required this.givenName,
    required this.familyName,
    required this.gender,
    required this.birthDate,
    this.relationship = FamilyRelationship.child,
  });

  final String givenName;
  final String familyName;
  final DependentGender gender;
  final DateTime birthDate;
  final FamilyRelationship relationship;
}

Map<String, dynamic> _normalizeMap(Map<dynamic, dynamic> raw) {
  if (raw is Map<String, dynamic>) return raw;
  return raw.map((k, v) => MapEntry(k.toString(), v));
}

String _string(Object? raw, {String fallback = ''}) {
  if (raw is String) return raw;
  return raw?.toString() ?? fallback;
}

String? _nullableString(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

bool _bool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) return raw.trim().toLowerCase() == 'true';
  return false;
}

DateTime? _dateTime(Object? raw) {
  if (raw is DateTime) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}
