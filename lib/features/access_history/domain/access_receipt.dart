import 'package:freezed_annotation/freezed_annotation.dart';

part 'access_receipt.freezed.dart';

/// The friendly, closed-vocabulary event kind of one access-history receipt —
/// mirrors the `event_type` string the `api_get_my_access_history` RPC (…0054)
/// derives from `(table_name, action)`: `viewed | added | updated | removed |
/// break-glass | consent change`.
///
/// A closed vocabulary: [fromWire] THROWS a [StateError] on an unrecognized
/// NON-NULL value (a real server/client contract drift must fail loudly, not be
/// silently mis-rendered — the WR-07 policy shared by `ConsentGrant`/
/// `TimelineEntry`). There is no legitimate-absent default: the RPC always emits
/// one of the six, so an absent `event_type` is itself a contract violation.
enum AccessEventType {
  viewed,
  added,
  updated,
  removed,
  breakGlass,
  consentChange;

  /// Parses the wire `event_type` token. Throws [StateError] on any value
  /// outside the closed vocabulary (including null — the RPC always emits one).
  static AccessEventType fromWire(String? wire) => switch (wire) {
        'viewed' => AccessEventType.viewed,
        'added' => AccessEventType.added,
        'updated' => AccessEventType.updated,
        'removed' => AccessEventType.removed,
        'break-glass' => AccessEventType.breakGlass,
        'consent change' => AccessEventType.consentChange,
        _ => throw StateError(
            'Unrecognized access_history event_type wire value: "$wire"',
          ),
      };
}

/// The active category filter on the access-history list (UI-SPEC §8 filter
/// chips "All / Views / Changes / Emergency"). Maps to the RPC's `p_type`
/// argument: [all] → null, [views] → 'views', [changes] → 'changes',
/// [emergency] → 'emergency'.
enum AccessFilter {
  all,
  views,
  changes,
  emergency;

  /// The `p_type` wire value for this filter (null for [all] = no filter).
  String? get wire => switch (this) {
        AccessFilter.all => null,
        AccessFilter.views => 'views',
        AccessFilter.changes => 'changes',
        AccessFilter.emergency => 'emergency',
      };
}

/// One access-history receipt, as returned by `public.api_get_my_access_history`
/// (…0054) — a single "who accessed / changed MY record, and when" entry
/// (CONSENT-04, D3-21/22/23/24). Carries the ENRICHED actor label ([actorName] +
/// [actorRole] + [facilityName] — NAME/ROLE/FACILITY only, never contact/PHI),
/// the friendly [eventType], and the [isBreakGlass] flag that drives the D3-24
/// HIGH-visibility banner. All of `actor_name`/`actor_role`/`facility_name` may
/// be null (a system/unknown actor, or an actor with no facility membership) —
/// the UI renders a neutral fallback rather than a raw id.
@freezed
abstract class AccessReceipt with _$AccessReceipt {
  const AccessReceipt._();

  const factory AccessReceipt({
    required DateTime ts,

    /// The accessor's display name ONLY (never contact info/PHI). Null when the
    /// actor could not be resolved (a system action or a missing profile).
    String? actorName,

    /// The accessor's role at access time (e.g. `doctor`, `nurse`) — from the
    /// audit row's server-captured `actor_role`. Null when unavailable (e.g. a
    /// break-glass grant row carries no role column).
    String? actorRole,

    /// The accessor's facility NAME only (never its contact/address). Null when
    /// the actor has no facility membership (e.g. the patient's own writes).
    String? facilityName,
    required AccessEventType eventType,

    /// The affected table (`encounters`, `consents`, `break_glass_grants`, …) —
    /// used only to pick a neutral resource label; never shown as a raw id.
    String? tableName,

    /// True iff this is an emergency / break-glass access — drives the D3-24
    /// HIGH-visibility CRITICAL banner chip (icon + label, never colour-only).
    @Default(false) bool isBreakGlass,
  }) = _AccessReceipt;

  /// Parses ONE element of the `api_get_my_access_history` jsonb array (…0054).
  ///
  /// Tolerance policy (WR-07): [eventType] is a CLOSED vocabulary → an
  /// unrecognized/absent `event_type` throws [StateError] (a contract drift
  /// fails loudly). The enrichment fields (`actor_name`/`actor_role`/
  /// `facility_name`) are legitimately-nullable labels → null-tolerant.
  /// `ts` is required (every audit row has a timestamp); a missing/invalid `ts`
  /// is a malformed row and surfaces as a parse error.
  factory AccessReceipt.fromJson(Map<String, dynamic> json) {
    return AccessReceipt(
      ts: DateTime.parse(json['ts'] as String),
      actorName: json['actor_name'] as String?,
      actorRole: json['actor_role'] as String?,
      facilityName: json['facility_name'] as String?,
      eventType: AccessEventType.fromWire(json['event_type'] as String?),
      tableName: json['table_name'] as String?,
      isBreakGlass: json['is_break_glass'] as bool? ?? false,
    );
  }
}
