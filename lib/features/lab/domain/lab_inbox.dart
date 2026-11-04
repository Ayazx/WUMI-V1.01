import '../../clinician/orders/domain/service_order.dart' show OrderPriority;

/// The connection state of the realtime inbox socket. Drives the QUIET
/// "Reconnecting…" affordance (UI-SPEC P2) — never an error; the last-good queue
/// stays on screen while the socket rejoins / short-interval polling covers it.
enum LabInboxConnection { live, reconnecting }

/// The realtime lab-order inbox projection returned by `public.api_get_lab_inbox`
/// (migration …0076) — a MINIMAL, **name-free** reconcile read (D5-31): each row
/// carries App-ID · test (LOINC) · priority · time · status · accepted-flag and
/// **NO patient name, NO decrypted reason** (the audited decrypt of the clinical
/// reason + age/sex happens on order-detail open, Plan 05-03, never here).
///
/// Plain-immutable classes with defensive `fromJson` (mirrors [WorklistSummary])
/// — deliberately NOT `@freezed` (Freezed 3 auto-adds json delegation →
/// `undefined _$XFromJson` for manual-fromJson DTOs, RESEARCH L116).
///
/// [orders] is the full visible set the lab-scoped RLS SELECT policy delivered;
/// the screen partitions it into the three D5-04 lanes ([available] /
/// [inProgress] / [onHold]). [newCount] is the number of realtime arrivals
/// buffered behind the "N new orders" pill while the list is scrolled (D5-30 —
/// never jump the list). [connection] drives the reconnecting affordance.
class LabInbox {
  const LabInbox({
    this.orders = const [],
    this.newCount = 0,
    this.connection = LabInboxConnection.live,
  });

  /// The signed-out / pre-auth empty inbox (no socket mounted — §1d gate).
  const LabInbox.empty()
      : orders = const [],
        newCount = 0,
        connection = LabInboxConnection.live;

  final List<LabOrderRow> orders;
  final int newCount;
  final LabInboxConnection connection;

  /// Unclaimed, still-active orders — the **Available** lane (inline Accept).
  List<LabOrderRow> get available =>
      orders.where((o) => o.isAvailable).toList(growable: false);

  /// Orders this lab has accepted and is still working — the **In-progress** lane
  /// (display-only; already claimed).
  List<LabOrderRow> get inProgress =>
      orders.where((o) => o.isInProgress).toList(growable: false);

  /// Orders this lab has put on hold (awaiting re-collection) — the **On-hold**
  /// lane.
  List<LabOrderRow> get onHold =>
      orders.where((o) => o.isOnHold).toList(growable: false);

  int get availableCount => available.length;
  int get inProgressCount => inProgress.length;
  int get onHoldCount => onHold.length;

  /// True iff any **Available** order is STAT — turns the Available stat tile red
  /// (`labCritical`) and drives the pinned "Needs attention · N STAT" strip.
  bool get hasStatWaiting =>
      available.any((o) => o.priority == OrderPriority.stat);

  /// The number of STAT orders waiting in the Available lane (the strip's count).
  int get statWaitingCount =>
      available.where((o) => o.priority == OrderPriority.stat).length;

  /// The Available orders that warrant the pinned triage strip — STAT or urgent.
  /// The RPC already sorts stat→urgent→routine, oldest-first (D5-04), so filtering
  /// the (already-sorted) available list preserves that order.
  List<LabOrderRow> get attentionOrders => available
      .where((o) =>
          o.priority == OrderPriority.stat ||
          o.priority == OrderPriority.urgent)
      .toList(growable: false);

  /// True iff the pinned "Needs attention" strip has anything to show.
  bool get hasNeedsAttention => attentionOrders.isNotEmpty;

  /// True iff none of the three lanes has anything → the "No incoming orders"
  /// empty state (terminal orders — completed/revoked/entered-in-error — are never
  /// shown in the inbox).
  bool get isEmpty => available.isEmpty && inProgress.isEmpty && onHold.isEmpty;

  LabInbox copyWith({
    List<LabOrderRow>? orders,
    int? newCount,
    LabInboxConnection? connection,
  }) =>
      LabInbox(
        orders: orders ?? this.orders,
        newCount: newCount ?? this.newCount,
        connection: connection ?? this.connection,
      );

  /// Parses the bare jsonb ARRAY `api_get_lab_inbox` returns (…0076 projects a
  /// top-level array, not an object). Absent / non-list input → an empty inbox
  /// (never a crash), so a partial projection renders gracefully.
  factory LabInbox.fromRows(dynamic rows) {
    final list = rows is List
        ? rows
            .whereType<Map>()
            .map((e) => LabOrderRow.fromJson(e.cast<String, dynamic>()))
            .toList(growable: false)
        : const <LabOrderRow>[];
    return LabInbox(orders: list);
  }
}

/// One inbox row — a `service_requests` order the lab may see. Carries a
/// **minimal, name-free** reference (App-ID · test · priority · time + the
/// claim/status flags, D5-31). There is deliberately **NO patient-name field**:
/// the pre-claim surface is App-ID only; the decrypt happens on detail open.
class LabOrderRow {
  const LabOrderRow({
    required this.id,
    this.patientAppId,
    this.codeSystem,
    this.codeCode,
    this.codeDisplay,
    this.priority = OrderPriority.routine,
    this.status,
    this.authoredOn,
    this.accepted = false,
  });

  final String id;

  /// The patient's opaque App-ID (the ONLY patient reference pre-claim, D5-31).
  final String? patientAppId;
  final String? codeSystem;
  final String? codeCode;
  final String? codeDisplay;
  final OrderPriority priority;
  final String? status;
  final DateTime? authoredOn;

  /// True once any lab has stamped `accepted_by` (the row carries only the flag,
  /// never the accepting user/org — the inbox never needs it).
  final bool accepted;

  /// The test label for the dense row — the LOINC display, else the raw code,
  /// else a neutral dash (never blank).
  String get testLabel {
    final display = codeDisplay?.trim();
    if (display != null && display.isNotEmpty) return display;
    final code = codeCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return '—';
  }

  /// The App-ID label for the dense row (App-ID only, D5-31), else a dash.
  String get appIdLabel {
    final appId = patientAppId?.trim();
    return (appId == null || appId.isEmpty) ? '—' : appId;
  }

  bool get _isActive => status == 'active';

  /// Unclaimed + active → the Available lane (inline Accept).
  bool get isAvailable => !accepted && _isActive;

  /// Claimed by this lab + still active → the In-progress lane.
  bool get isInProgress => accepted && _isActive;

  /// On hold (awaiting re-collection) → the On-hold lane.
  bool get isOnHold => status == 'on-hold';

  /// Terminal (completed / rejected / entered-in-error) → never shown in a lane.
  bool get isTerminal =>
      status == 'completed' ||
      status == 'revoked' ||
      status == 'entered-in-error';

  factory LabOrderRow.fromJson(Map<String, dynamic> json) => LabOrderRow(
        id: json['id'] as String,
        patientAppId: json['patient_app_id'] as String?,
        codeSystem: json['code_system'] as String?,
        codeCode: json['code_code'] as String?,
        codeDisplay: json['code_display'] as String?,
        priority: _priority(json['priority']),
        status: json['status'] as String?,
        authoredOn: _date(json['authored_on']),
        accepted: json['accepted'] == true,
      );
}

// ── Shared defensive parsers (mirror worklist_summary.dart) ────────────────────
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
