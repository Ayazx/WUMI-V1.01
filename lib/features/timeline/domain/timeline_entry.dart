import 'package:freezed_annotation/freezed_annotation.dart';

part 'timeline_entry.freezed.dart';

/// The kind of clinical record a [TimelineEntry] projects — mirrors the
/// `entry_type` discriminator emitted by `public.api_get_my_timeline` (migration
/// …0048), which UNION-ALLs the four clinician-authored source tables plus the
/// masked-placeholder Vault rows (…0055 seam):
///
/// - [encounter] — a visit (`public.encounters`).
/// - [report] — a diagnostic report / lab result (`public.diagnostic_reports`).
/// - [prescription] — an e-prescription (`public.medication_requests`).
/// - [vital] — a vital / lab observation (`public.observations`).
/// - [selfReported] — a patient-authored entry (asserter='patient'). No timeline
///   source table emits this today (they are clinician-authored — Plan 02
///   emits `is_self_authored=false`); it is the clean Phase-4 seam the RPC's
///   common column set already carries, and the value the UI filters/badges on.
/// - [orderRequest] — a provider-placed **patient-fulfillable** ServiceRequest
///   (`fulfillment_actor='patient'`, DF-46 / Plan 04-05 …0061): the patient is
///   asked to get this test done and add the result. It surfaces as an ACTIONABLE
///   row (an "action needed" badge); the fulfil-via-upload write-storage is Plan 07.
/// - [medicationDispense] — a pharmacy fulfilment (`public.medication_dispenses`,
///   D6-21 / Plan 06-08 …0108): the patient actually collected the drug. Includes
///   PARTIAL fills, which leave the parent prescription `active` (D6-12) and are
///   therefore invisible on the [prescription] row alone. Not a vaultable resource
///   in its own right — it inherits its parent prescription's masking server-side.
///
/// ⚠ This vocabulary is CLOSED and its arm MUST land in the SAME wave as the
/// server branch that emits it. [medicationDispense] exists here because …0108
/// (this same plan) started emitting `medication_dispense`: without it,
/// [_entryTypeFromWire] throws and the patient's WHOLE record page crashes on any
/// dispensed med (review finding M2 — an ORDERING bug, fixed by co-locating emit
/// and consumer, never by weakening the throw).
enum TimelineEntryType {
  encounter,
  report,
  prescription,
  vital,
  selfReported,
  orderRequest,
  medicationDispense,
}

/// The three user-selectable timeline layouts (D3-04/05, UI-SPEC §2). The choice
/// is persisted via `WumiPrefs.kTimelineLayout` (default [groupedByVisit]):
///
/// - [unifiedReverseChron] — one flat reverse-chronological list.
/// - [groupedByVisit] — **DEFAULT** — entries grouped under their visit/day card.
/// - [sectionedByType] — grouped into per-type sections (visits / reports / …).
enum TimelineLayout { unifiedReverseChron, groupedByVisit, sectionedByType }

/// A single row of the patient's medical timeline, as returned by ONE element of
/// the `public.api_get_my_timeline` jsonb array (Plan 02 …0048). Narratives
/// arrive PLAINTEXT (the RPC decrypts server-side via `authz.decrypt_phi`; the
/// key never leaves the Vault — T-03-09). This is a READ-ONLY projection over
/// the consent-scoped core record (PAT-01) — never a writable model.
@freezed
abstract class TimelineEntry with _$TimelineEntry {
  const TimelineEntry._();

  const factory TimelineEntry({
    /// The source discriminator (`entry_type`). CLOSED server vocabulary —
    /// an unrecognized non-null value throws in [fromJson] (contract-drift
    /// fails loudly, never a silently mis-typed row).
    required TimelineEntryType entryType,

    /// The source row's primary key (`resource_id`) — used as a stable list key
    /// and, later, to open the per-type detail / curate into the Vault.
    required String resourceId,

    /// When the clinical event occurred (`occurred_at`). Nullable defensively:
    /// a source row with a null timestamp sorts last (the RPC uses
    /// `NULLS LAST`) rather than crashing the projection.
    DateTime? occurredAt,

    /// The already-resolved, human title (`title`) — e.g. the diagnosis display,
    /// the medication name, the observation code display. Never a raw code.
    required String title,

    /// The server-decrypted free-text narrative (`narrative`), plaintext. Null
    /// when the source row carried no note. Shown only in the detail sheet.
    String? narrative,

    /// The owning facility/organization (`facility_id`) — drives the visit-card
    /// header and the facility filter. Null for a facility-less entry.
    String? facilityId,

    /// The source row's FHIR resource status (`status`) — e.g. an encounter's
    /// `finished`, a report's `final`, a prescription's `active`. This is the
    /// RESOURCE lifecycle status, NOT a lab-result clinical status (normal /
    /// abnormal / critical), so it renders as a NEUTRAL status chip here; the
    /// D3-33 clinical-status hues are owned by the trends surface (Plan 03-05).
    String? status,

    /// The server's clinical provisional flag, independent of display status.
    @Default(false) bool isProvisional,

    /// True iff the patient authored this row (asserter='patient'). Every
    /// timeline source table emits FALSE today (Plan 02 — the four source
    /// tables are clinician-authored); the flag is the Phase-4 seam and the
    /// discriminator the "Added by you · self-reported" badge renders on.
    @Default(false) bool isSelfAuthored,

    /// True iff this row is a Vault-masked placeholder (`is_vaulted`). `…0055`
    /// (Plan 03-10) emits `is_vaulted=true` for a locked row while no live grant
    /// is held (the shared 7-table deny + masked-placeholder branch); absent →
    /// FALSE (not vaulted). The UI renders a masked "Protected record" row (never
    /// silently hidden — D3-07) whose tap opens the inline Vault step-up sheet and,
    /// on unlock, resolves the row to its real content in place (founder 2026-07-09).
    @Default(false) bool isVaulted,

    /// True iff the record is genuinely a MEMBER of the Vault (`is_vault_member`,
    /// …0073) — orthogonal to [isVaulted] (masking). A vaulted row reads
    /// member=TRUE whether it is currently masked (locked) OR resolved in place
    /// (a live grant flips `is_vaulted`→false but membership is unchanged). The
    /// detail sheet chooses "Remove from Vault"/reveal vs "Add to Vault"/hide on
    /// THIS flag, never on the masking flag (DF-64 — founder 2026-07-10).
    @Default(false) bool isVaultMember,
  }) = _TimelineEntry;

  /// Parses ONE element of the `api_get_my_timeline` jsonb array.
  ///
  /// Tolerance policy (WR-07, mirrors `ConsentGrant.fromJson`): a legitimately
  /// ABSENT (null) field gets a safe default, but an unrecognized NON-NULL
  /// value in the CLOSED `entry_type` vocabulary throws a [StateError] — a new
  /// server entry_type must not be silently mis-classified behind the wrong
  /// icon/label; it fails loudly so the contract drift is caught. `status` and
  /// `facility_id` stay tolerant (free-form / forward-compatible).
  factory TimelineEntry.fromJson(Map<String, dynamic> json) {
    final type = _entryTypeFromWire(json['entry_type'] as String?);
    final status = json['status'] as String?;
    // Older rows predate the flag. Mirror the records RPC's report/observation
    // status rules only for those rows. Current server flags take precedence.
    final provisional = json['is_provisional'] as bool? ?? switch (type) {
      TimelineEntryType.report =>
        const {'registered', 'partial', 'preliminary'}.contains(status),
      TimelineEntryType.vital =>
        const {'registered', 'preliminary'}.contains(status),
      _ => false,
    };
    return TimelineEntry(
      entryType: type,
      resourceId: json['resource_id'] as String,
      occurredAt: json['occurred_at'] != null
          ? DateTime.parse(json['occurred_at'] as String)
          : null,
      title: (json['title'] as String?) ?? '',
      narrative: json['narrative'] as String?,
      facilityId: json['facility_id'] as String?,
      status: status,
      isProvisional: provisional,
      isSelfAuthored: json['is_self_authored'] as bool? ?? false,
      isVaulted: json['is_vaulted'] as bool? ?? false,
      isVaultMember: json['is_vault_member'] as bool? ?? false,
    );
  }

  static TimelineEntryType _entryTypeFromWire(String? wire) => switch (wire) {
        'encounter' => TimelineEntryType.encounter,
        'diagnostic_report' => TimelineEntryType.report,
        'medication_request' => TimelineEntryType.prescription,
        'observation' => TimelineEntryType.vital,
        'self_reported' => TimelineEntryType.selfReported,
        'service_request' => TimelineEntryType.orderRequest,
        // …0108 (D6-21), landed in the SAME wave as this arm — see the enum doc.
        'medication_dispense' => TimelineEntryType.medicationDispense,
        // A legitimately absent discriminator is not a valid timeline row, but
        // defaulting is safer than crashing a whole page load on one bad row;
        // an UNRECOGNIZED non-null value is real contract drift → fail loudly.
        null => TimelineEntryType.encounter,
        _ => throw StateError(
            'Unrecognized api_get_my_timeline entry_type wire value: "$wire"',
          ),
      };

  /// The wire string ↔ [TimelineEntryType] map, exposed so the repository can
  /// build the `p_types` filter array without duplicating the mapping.
  static String entryTypeToWire(TimelineEntryType type) => switch (type) {
        TimelineEntryType.encounter => 'encounter',
        TimelineEntryType.report => 'diagnostic_report',
        TimelineEntryType.prescription => 'medication_request',
        TimelineEntryType.vital => 'observation',
        TimelineEntryType.selfReported => 'self_reported',
        TimelineEntryType.orderRequest => 'service_request',
        TimelineEntryType.medicationDispense => 'medication_dispense',
      };
}
