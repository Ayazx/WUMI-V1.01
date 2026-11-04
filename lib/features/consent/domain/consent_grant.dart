import 'package:freezed_annotation/freezed_annotation.dart';

part 'consent_grant.freezed.dart';

/// Who/what a consent grant targets — mirrors `consents.grantee_type` (migration
/// …0024): `provider | facility`.
enum ConsentGranteeType { provider, facility }

/// What the grant covers — mirrors `consents.scope`: `whole | category`. A
/// `category` grant is further scoped by [ConsentGrant.category] (D2-12).
enum ConsentScope { whole, category }

/// The FHIR-ish resource-type slice a `category`-scoped grant covers — mirrors
/// `consents.category` CHECK: `labs | prescriptions | encounters | imaging`.
enum ConsentCategory { labs, prescriptions, encounters, imaging }

/// The grant's lifecycle state — mirrors `consents.status` (FHIR Consent.status
/// subset actually used by the A3 UI): `active | pending | revoked`. The server
/// stores the full FHIR-status vocabulary (`draft/proposed/active/rejected/
/// inactive/entered-in-error`, migration …0024); [ConsentStatus.fromWire] folds
/// that onto the three UI-facing buckets the Locked Composition groups by
/// (Pending requests / Active / Revoked & expired, 02-UI-SPEC §A3).
enum ConsentStatus { active, pending, revoked }

/// A single grant/request row, as returned by `public.api_list_my_consents`
/// (Plan 06 Task 1) — the patient's own consent list (CONSENT-01/02 UI surface,
/// A3). Carries a MINIMAL [granteeLabel] (display name only — never the
/// grantee's contact/PHI, Review M review adjudication) alongside the
/// scope/category/status/expiry the Locked Composition renders as chips + a
/// color+icon+text status pill.
@freezed
abstract class ConsentGrant with _$ConsentGrant {
  const ConsentGrant._();

  const factory ConsentGrant({
    required String id,
    required ConsentGranteeType granteeType,

    /// The grantee's display name ONLY (provider display_name or facility
    /// name) — never contact info/PHI. Null if the underlying profile/facility
    /// row could not be resolved (defensive; the UI shows a neutral fallback).
    String? granteeLabel,
    required ConsentScope scope,
    ConsentCategory? category,
    required ConsentStatus status,
    DateTime? expiresAt,

    /// True iff this row is a provider-INITIATED pending request (FHIR
    /// status='proposed') awaiting the patient's Approve/Deny (D2-13) — as
    /// opposed to a patient-initiated grant that happens to be pending.
    @Default(false) bool isProviderRequest,
    DateTime? createdAt,
  }) = _ConsentGrant;

  /// Whether [expiresAt] has already lapsed (used to fold an unexpired-active
  /// grant whose expiry has passed into the "Revoked & expired" section even
  /// though the server-side `status` column has not yet been flipped — the
  /// UI-SPEC groups by EFFECTIVE state, not raw DB status).
  bool get isExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// The UI-SPEC §A3 section this row belongs to: Active grants past their
  /// expiry fold into "Revoked & expired" alongside genuinely revoked rows.
  ConsentStatus get effectiveStatus {
    if (status == ConsentStatus.active && isExpired) {
      return ConsentStatus.revoked;
    }
    return status;
  }

  /// Parses ONE element of the `api_list_my_consents` jsonb array (Task 1).
  ///
  /// Tolerance policy (WR-07, 02-REVIEW.md): a field that is legitimately
  /// ABSENT (null) gets a safe default, but an unrecognized NON-NULL wire
  /// value in a closed server vocabulary (`grantee_type`, `scope` — both
  /// CHECK-constrained two-value columns, migration …0024) throws a
  /// [StateError] — silently mis-classifying a facility grant as a provider
  /// grant (or a category scope as whole) would mask a real server/client
  /// contract drift behind a wrong icon/label instead of failing loudly
  /// (mirrors `PatientRepository._typeFromWire`'s established pattern).
  /// `status` deliberately FOLDS the full FHIR vocabulary onto three UI
  /// buckets (unknown → revoked is fail-safe: the most restrictive display
  /// bucket), and `category` stays tolerant (null) because new clinical
  /// categories are a plausible forward-compatible server addition an older
  /// client should render without its chip rather than crash on.
  factory ConsentGrant.fromJson(Map<String, dynamic> json) {
    return ConsentGrant(
      id: json['id'] as String,
      granteeType: _granteeTypeFromWire(json['grantee_type'] as String?),
      granteeLabel: json['grantee_label'] as String?,
      scope: _scopeFromWire(json['scope'] as String?),
      category: _categoryFromWire(json['category'] as String?),
      status: _statusFromWire(json['status'] as String?),
      expiresAt: json['expires_at'] != null
          ? DateTime.parse(json['expires_at'] as String)
          : null,
      isProviderRequest: json['is_provider_request'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
    );
  }

  static ConsentGranteeType _granteeTypeFromWire(String? wire) =>
      switch (wire) {
        'provider' => ConsentGranteeType.provider,
        'facility' => ConsentGranteeType.facility,
        // Legitimately absent → the historical default (WR-07).
        null => ConsentGranteeType.provider,
        _ => throw StateError(
            'Unrecognized consents.grantee_type wire value: "$wire"',
          ),
      };

  static ConsentScope _scopeFromWire(String? wire) => switch (wire) {
        'whole' => ConsentScope.whole,
        'category' => ConsentScope.category,
        // Legitimately absent → the historical default (WR-07).
        null => ConsentScope.whole,
        _ => throw StateError(
            'Unrecognized consents.scope wire value: "$wire"',
          ),
      };

  static ConsentCategory? _categoryFromWire(String? wire) => switch (wire) {
        'labs' => ConsentCategory.labs,
        'prescriptions' => ConsentCategory.prescriptions,
        'encounters' => ConsentCategory.encounters,
        'imaging' => ConsentCategory.imaging,
        _ => null,
      };

  /// Folds the server's full FHIR Consent.status vocabulary onto the three
  /// UI-facing buckets the A3 Locked Composition groups by. `proposed`/`draft`
  /// → pending (awaiting a decision); `active` → active; everything else
  /// (`rejected`/`inactive`/`entered-in-error`) → revoked.
  static ConsentStatus _statusFromWire(String? wire) => switch (wire) {
        'active' => ConsentStatus.active,
        'proposed' || 'draft' => ConsentStatus.pending,
        _ => ConsentStatus.revoked,
      };
}
