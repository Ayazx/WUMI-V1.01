import '../../../timeline/domain/timeline_entry.dart';

/// The D4-35/36 care thread returned by `public.api_get_care_thread` (migration
/// …0068) — the audited cross-actor projection a clinician opens for a visit. It
/// carries the durable [episode] header (the nameable topic, e.g. "Hypertension
/// management") and the same-topic [items] — follow-up encounters, refills (→ the
/// original prescription), ordered tests, and results — each its own navigable
/// card, ordered DESC (later first) so the founder's spine renders later ↑ above
/// the highlighted current visit and earlier ↓ below.
///
/// Plain immutable classes with defensive `fromJson` (mirrors [ClinicianSummary] /
/// [TreatmentOpen], per the D4-03 decision: a manual-fromJson `@freezed` class
/// trips Freezed 3.2.5's json delegation, so the clinician DTOs stay plain). Each
/// item REUSES the Phase-3 [TimelineEntryType] vocabulary — the timeline is
/// enriched, not forked.
class CareThread {
  const CareThread({
    required this.patientId,
    this.organizationId,
    required this.anchorEncounterId,
    this.episode,
    this.items = const [],
  });

  /// The thread's patient (the id every write-back action needs).
  final String patientId;

  /// The anchor visit's facility (the org a Book-follow-up starts a new visit at).
  final String? organizationId;

  /// The visit the thread is anchored on (the "current" highlighted card).
  final String anchorEncounterId;

  /// The named topic header, when the anchor belongs to an episode — null until a
  /// clinician "Name this episode".
  final CareEpisode? episode;

  /// Every same-topic item, ordered DESC (later first — the RPC's ordering).
  final List<CareThreadItem> items;

  /// True iff nothing is linked to this visit yet — drives the "Nothing linked
  /// yet…" empty state (04-UI-SPEC §11).
  bool get isEmpty => items.isEmpty;

  /// The highlighted current visit (the `is_current` item), or null if the anchor
  /// itself was filtered out (e.g. a purely restricted read).
  CareThreadItem? get currentItem {
    for (final i in items) {
      if (i.isCurrent) return i;
    }
    return null;
  }

  int get _currentIndex => items.indexWhere((i) => i.isCurrent);

  /// The "after ↑" items — later than the current visit (above it in the DESC list).
  /// When there is no current item every item is treated as later (a flat spine).
  List<CareThreadItem> get laterItems {
    final ci = _currentIndex;
    if (ci < 0) return items;
    return items.sublist(0, ci);
  }

  /// The "before ↓" items — earlier than the current visit (below it in the list).
  List<CareThreadItem> get earlierItems {
    final ci = _currentIndex;
    if (ci < 0) return const [];
    return items.sublist(ci + 1);
  }

  factory CareThread.fromJson(Map<String, dynamic> json) {
    final ep = json['episode'];
    return CareThread(
      patientId: (json['patient_id'] as String?) ?? '',
      organizationId: json['organization_id'] as String?,
      anchorEncounterId: (json['anchor_encounter_id'] as String?) ?? '',
      episode: ep is Map
          ? CareEpisode.fromJson(ep.cast<String, dynamic>())
          : null,
      items: _items(json['items']),
    );
  }

  static List<CareThreadItem> _items(dynamic v) => v is! List
      ? const []
      : v
          .map((e) =>
              CareThreadItem.fromJson((e as Map).cast<String, dynamic>()))
          .toList(growable: false);
}

/// One card in the thread — a follow-up/current encounter, a prescription/refill,
/// an ordered test, or a result. [entryType] REUSES the Phase-3 [TimelineEntryType]
/// so the card's icon/label mapping is shared with the timeline.
class CareThreadItem {
  const CareThreadItem({
    required this.entryType,
    required this.resourceId,
    this.encounterId,
    this.occurredAt,
    required this.title,
    this.status,
    this.isCurrent = false,
  });

  /// The kind of record (reused Phase-3 vocabulary). encounter · report ·
  /// prescription · orderRequest.
  final TimelineEntryType entryType;

  /// The source row's id — this card's OWN navigable id (D4-36).
  final String resourceId;

  /// The encounter this item belongs to (for tapping a non-encounter card through
  /// to its visit's own thread). Null when the item has no owning visit.
  final String? encounterId;

  /// When the event occurred (drives the DESC order + the "· 26 Jun" meta line).
  final DateTime? occurredAt;

  /// The already-resolved human title (never a raw code).
  final String title;

  /// The source row's FHIR status (a neutral chip — the resource lifecycle, not a
  /// clinical severity).
  final String? status;

  /// True for the highlighted current visit (the spine's centre).
  final bool isCurrent;

  factory CareThreadItem.fromJson(Map<String, dynamic> json) => CareThreadItem(
        entryType: _typeFromWire(json['entry_type'] as String?),
        resourceId: (json['resource_id'] as String?) ?? '',
        encounterId: json['encounter_id'] as String?,
        occurredAt: json['occurred_at'] is String
            ? DateTime.tryParse(json['occurred_at'] as String)
            : null,
        title: (json['title'] as String?) ?? '',
        status: json['status'] as String?,
        isCurrent: json['is_current'] as bool? ?? false,
      );

  /// Maps the `entry_type` wire value onto the shared [TimelineEntryType] (reuse,
  /// not a fork). An unrecognized value defaults to [encounter] rather than
  /// crashing a whole thread on one odd row.
  static TimelineEntryType _typeFromWire(String? wire) => switch (wire) {
        'encounter' => TimelineEntryType.encounter,
        'medication_request' => TimelineEntryType.prescription,
        'service_request' => TimelineEntryType.orderRequest,
        'diagnostic_report' => TimelineEntryType.report,
        _ => TimelineEntryType.encounter,
      };
}

/// The durable, nameable topic header (FHIR EpisodeOfCare) the anchor belongs to.
class CareEpisode {
  const CareEpisode({
    required this.id,
    this.title,
    this.status,
    this.typeDisplay,
  });

  final String id;
  final String? title;
  final String? status;
  final String? typeDisplay;

  factory CareEpisode.fromJson(Map<String, dynamic> json) => CareEpisode(
        id: (json['id'] as String?) ?? '',
        title: json['title'] as String?,
        status: json['status'] as String?,
        typeDisplay: json['type_display'] as String?,
      );
}
