import 'package:freezed_annotation/freezed_annotation.dart';

part 'vault_item.freezed.dart';

/// The kind of clinical resource a [VaultItem] protects — mirrors the
/// `resource_type` discriminator stored in `public.vault_items` (migration
/// …0055, Plan 10). These are the SAME seven vaultable tables the shared
/// `authz.is_vault_blocked` deny guards:
///
/// - [encounter] — a visit (`public.encounters`).
/// - [diagnosticReport] — a lab report / diagnostic report.
/// - [observation] — a vital / lab observation.
/// - [medicationRequest] — an e-prescription.
/// - [allergy] — an allergy/intolerance.
/// - [condition] — a condition/diagnosis.
/// - [attachment] — a stored report file.
enum VaultResourceType {
  encounter,
  diagnosticReport,
  observation,
  medicationRequest,
  allergy,
  condition,
  attachment,
}

/// One member of the patient's Vault — a curated-in sensitive record, as stored
/// in `public.vault_items` (migration …0055). The membership table carries ONLY
/// `resource_type` + `resource_id` + `added_at` (never a clinical title — the
/// title lives on the source clinical row, behind the same RLS deny), so this
/// model surfaces each item by its type + the date it was added to the Vault —
/// truthful to what the membership row actually knows (ENGINEERING.md §2, no
/// fabricated data).
///
/// READ-ONLY projection: curation happens ONLY through the step-up-gated
/// `api_add_to_vault`/`api_remove_from_vault` RPCs (there is no client write
/// policy on `vault_items`), never by mutating this model.
@freezed
abstract class VaultItem with _$VaultItem {
  const VaultItem._();

  const factory VaultItem({
    /// The `vault_items.id` primary key — a stable list key.
    required String id,

    /// The source resource discriminator (`resource_type`). CLOSED server
    /// vocabulary — an unrecognized non-null value throws in [fromJson]
    /// (contract drift fails loudly, never a mis-typed row).
    required VaultResourceType resourceType,

    /// The protected source row's primary key (`resource_id`) — the argument
    /// `api_remove_from_vault(resource_type, resource_id)` needs.
    required String resourceId,

    /// When this record was added to the Vault (`added_at`). Sorts the list
    /// (most-recently-added first) and captions each row.
    required DateTime addedAt,
  }) = _VaultItem;

  /// Parses ONE `public.vault_items` row (the self-scoped SELECT the unlocked
  /// Vault list reads once a live grant is held).
  ///
  /// Tolerance policy (WR-07, mirrors `TimelineEntry.fromJson`): an
  /// unrecognized NON-NULL `resource_type` throws a [StateError] so a new
  /// server resource type is never silently mis-classified behind the wrong
  /// icon/label.
  factory VaultItem.fromJson(Map<String, dynamic> json) {
    return VaultItem(
      id: json['id'] as String,
      resourceType: _resourceTypeFromWire(json['resource_type'] as String?),
      resourceId: json['resource_id'] as String,
      addedAt: DateTime.parse(json['added_at'] as String),
    );
  }

  static VaultResourceType _resourceTypeFromWire(String? wire) => switch (wire) {
        'encounter' => VaultResourceType.encounter,
        'diagnostic_report' => VaultResourceType.diagnosticReport,
        'observation' => VaultResourceType.observation,
        'medication_request' => VaultResourceType.medicationRequest,
        'allergy' => VaultResourceType.allergy,
        'condition' => VaultResourceType.condition,
        'attachment' => VaultResourceType.attachment,
        _ => throw StateError(
            'Unrecognized vault_items resource_type wire value: "$wire"',
          ),
      };

  /// The wire string for a [VaultResourceType] — used by the repository to pass
  /// `p_resource_type` to `api_add_to_vault`/`api_remove_from_vault` without
  /// duplicating the mapping.
  static String resourceTypeToWire(VaultResourceType type) => switch (type) {
        VaultResourceType.encounter => 'encounter',
        VaultResourceType.diagnosticReport => 'diagnostic_report',
        VaultResourceType.observation => 'observation',
        VaultResourceType.medicationRequest => 'medication_request',
        VaultResourceType.allergy => 'allergy',
        VaultResourceType.condition => 'condition',
        VaultResourceType.attachment => 'attachment',
      };
}

/// The Vault's live unlock state (a client-side view of Plan 10's server grant).
///
/// The Vault is [locked] until a step-up succeeds (biometric or PIN → the
/// `api_vault_unlock` grant), then [unlocked] until [grantExpiresAt] passes or
/// the app closes (the server re-locks it; the client re-shows the gate). This
/// is NEVER the security boundary — the RLS deny in …0055 is (a router overlay
/// is not a data boundary, D3-09); this only drives whether the gate or the
/// list is shown.
enum VaultUnlockPhase { locked, unlocked }

/// Immutable Vault unlock state.
@freezed
abstract class VaultUnlockState with _$VaultUnlockState {
  const VaultUnlockState._();

  const factory VaultUnlockState({
    @Default(VaultUnlockPhase.locked) VaultUnlockPhase phase,

    /// When the current server grant expires (`api_vault_unlock` → `expires_at`).
    /// Null while locked. The list treats a grant whose expiry has passed as
    /// re-locked.
    DateTime? grantExpiresAt,
  }) = _VaultUnlockState;

  /// True iff a live (unexpired) grant is held right now.
  bool get isUnlocked =>
      phase == VaultUnlockPhase.unlocked &&
      grantExpiresAt != null &&
      grantExpiresAt!.isAfter(DateTime.now());
}
