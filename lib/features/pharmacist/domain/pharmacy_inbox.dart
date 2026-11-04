import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The connection state of the realtime inbox socket. Drives the QUIET
/// "Reconnecting…" affordance (UI-SPEC P2) — never an error; the last-good queue
/// stays on screen while the socket rejoins / short-interval polling covers it.
enum PharmacyInboxConnection { live, reconnecting }

/// The realtime pharmacy-inbox projection returned by
/// `public.api_get_pharmacy_inbox` (migration …0100) — the MASKED, pre-claim
/// reconcile read (D6-28, STRICTER than labs D5-31): each row carries App-ID ·
/// COARSE drug category · priority · time · status · accepted-flag and **NO patient
/// name AND NO specific drug name**. The full drug + structured dosage + decrypted
/// instructions reveal only on claim, through the audited-read bracket (…0101) — never
/// here. The mask holds BY CONSTRUCTION: `public.pharmacy_inbox_feed` has no drug/
/// dosage/cipher column (D6-39 / review C2), so this DTO deliberately carries no such
/// field — there is nothing to leak.
///
/// Plain-immutable classes with defensive `fromJson` (mirrors [LabInbox]) —
/// deliberately NOT `@freezed` (Freezed 3 auto-adds json delegation →
/// `undefined _$XFromJson` for manual-fromJson DTOs).
///
/// [scripts] is the full visible set the pharmacy-scoped feed RLS SELECT policy
/// delivered; the screen partitions it into the three lanes ([newScripts] /
/// [inProgress] / [onHold]). [newCount] is the number of realtime arrivals buffered
/// behind the "N new prescriptions" pill while the list is scrolled (D6-26 — never
/// jump the list). [connection] drives the reconnecting affordance.
class PharmacyInbox {
  const PharmacyInbox({
    this.scripts = const [],
    this.newCount = 0,
    this.connection = PharmacyInboxConnection.live,
  });

  /// The signed-out / pre-auth empty inbox (no socket mounted — the auth gate).
  const PharmacyInbox.empty()
      : scripts = const [],
        newCount = 0,
        connection = PharmacyInboxConnection.live;

  final List<PharmacyScriptRow> scripts;
  final int newCount;
  final PharmacyInboxConnection connection;

  /// Unclaimed, still-active prescriptions — the **New** lane (inline Accept).
  List<PharmacyScriptRow> get newScripts =>
      scripts.where((s) => s.isNew).toList(growable: false);

  /// Scripts this pharmacy has accepted and is still working — the **In-progress**
  /// lane (display-only; already claimed).
  List<PharmacyScriptRow> get inProgress =>
      scripts.where((s) => s.isInProgress).toList(growable: false);

  /// Scripts this pharmacy has put on hold (awaiting stock / patient) — the
  /// **On-hold** lane.
  List<PharmacyScriptRow> get onHold =>
      scripts.where((s) => s.isOnHold).toList(growable: false);

  int get newCountLane => newScripts.length;
  int get inProgressCount => inProgress.length;
  int get onHoldCount => onHold.length;

  /// True iff any **New** script is STAT — turns the New stat tile red
  /// (`labCritical`) and drives the pinned "Needs attention" strip.
  bool get hasStatWaiting =>
      newScripts.any((s) => s.priority == OrderPriority.stat);

  /// The New scripts that warrant the pinned triage strip — STAT or urgent. The RPC
  /// already sorts stat→urgent→routine, oldest-first (D6-04), so filtering the
  /// (already-sorted) New list preserves that order.
  List<PharmacyScriptRow> get attentionScripts => newScripts
      .where((s) =>
          s.priority == OrderPriority.stat ||
          s.priority == OrderPriority.urgent)
      .toList(growable: false);

  /// The count shown in the "Needs attention · N urgent" strip header — the number
  /// of STAT/urgent New scripts (matches the rows the strip renders).
  int get attentionCount => attentionScripts.length;

  /// True iff the pinned "Needs attention" strip has anything to show.
  bool get hasNeedsAttention => attentionScripts.isNotEmpty;

  /// True iff none of the three lanes has anything → the "No incoming prescriptions"
  /// empty state (terminal scripts — completed/cancelled/entered-in-error — never
  /// reach the feed, so they are never shown).
  bool get isEmpty =>
      newScripts.isEmpty && inProgress.isEmpty && onHold.isEmpty;

  PharmacyInbox copyWith({
    List<PharmacyScriptRow>? scripts,
    int? newCount,
    PharmacyInboxConnection? connection,
  }) =>
      PharmacyInbox(
        scripts: scripts ?? this.scripts,
        newCount: newCount ?? this.newCount,
        connection: connection ?? this.connection,
      );

  /// Parses the jsonb ARRAY `api_get_pharmacy_inbox` returns (…0100 aggregates a
  /// top-level array). Absent / non-list input → an empty inbox (never a crash), so
  /// a partial projection renders gracefully.
  factory PharmacyInbox.fromRows(dynamic rows) {
    final list = rows is List
        ? rows
            .whereType<Map>()
            .map((e) => PharmacyScriptRow.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false)
        : const <PharmacyScriptRow>[];
    return PharmacyInbox(scripts: list);
  }
}

/// One inbox row — a masked `pharmacy_inbox_feed` projection of a prescription the
/// pharmacy may see. Carries the D6-28 minimal set: App-ID · COARSE category ·
/// priority · time + the claim/status flags. There is deliberately **NO drug-name
/// field and NO patient-name field**: the pre-claim surface is App-ID + a coarse
/// class only; the full drug reveals on the audited detail open (a later plan).
class PharmacyScriptRow {
  const PharmacyScriptRow({
    required this.id,
    this.patientAppId,
    this.pharmacyDisplayCategory,
    this.priority = OrderPriority.routine,
    this.status,
    this.authoredOn,
    this.accepted = false,
  });

  final String id;

  /// The patient's opaque App-ID (the ONLY patient reference pre-claim, D6-28).
  final String? patientAppId;

  /// The COARSE, non-revealing drug class a pharmacy may see pre-claim (e.g.
  /// "Antibiotic" / "Medication", D6-28). NEVER a specific drug name — the feed has
  /// no drug-name column (D6-39).
  final String? pharmacyDisplayCategory;

  final OrderPriority priority;
  final String? status;
  final DateTime? authoredOn;

  /// True once THIS pharmacy has claimed the script (the feed's `accepted` flag is
  /// `accepted_by_org IS NOT NULL`, and the RLS boundary only shows an accepted row
  /// to the pharmacy that claimed it — so `accepted` == "mine").
  final bool accepted;

  /// The coarse-class label for the dense row — the display category, else a neutral
  /// dash (never blank). Deliberately blunt (D6-28); never a drug name.
  String get categoryLabel {
    final category = pharmacyDisplayCategory?.trim();
    return (category == null || category.isEmpty) ? '—' : category;
  }

  /// The App-ID label for the dense row (App-ID only, D6-28), else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  bool get _isActive => status == 'active';

  /// Unclaimed + active → the New lane (inline Accept).
  bool get isNew => !accepted && _isActive;

  /// Claimed by this pharmacy + still active → the In-progress lane.
  bool get isInProgress => accepted && _isActive;

  /// On hold (awaiting stock / patient) → the On-hold lane.
  bool get isOnHold => status == 'on-hold';

  factory PharmacyScriptRow.fromJson(Map<String, dynamic> json) =>
      PharmacyScriptRow(
        id: json['id'] as String,
        patientAppId: json['patient_app_id'] as String?,
        pharmacyDisplayCategory: json['pharmacy_display_category'] as String?,
        priority: _priority(json['priority']),
        status: json['status'] as String?,
        authoredOn: _date(json['authored_on']),
        accepted: json['accepted'] == true,
      );
}

// ── Shared defensive parsers (mirror lab_inbox.dart) ───────────────────────────
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v) : null;

OrderPriority _priority(dynamic v) {
  switch (v as String?) {
    case 'stat':
      return OrderPriority.stat;
    case 'urgent':
      return OrderPriority.urgent;
    default:
      return OrderPriority.routine;
  }
}
