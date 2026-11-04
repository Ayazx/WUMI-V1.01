import 'appointment_time_format.dart';

/// One bookable window from `public.api_get_available_slots` (`…0115`).
///
/// ## The list is ADVISORY — that is a contract, not a caveat
///
/// `…0115`'s own header says it in as many words: nothing is reserved, and
/// between this read and the patient's tap another patient may take the slot.
/// The AUTHORITY is the `…0114` partial EXCLUDE constraint, surfaced by
/// `api_book_appointment`'s typed `slot_taken` result. So the free-times list
/// must never be treated as a reservation, the UI says so out loud once and
/// quietly ("Times can be taken by someone else while you're choosing"), and the
/// loser gets a first-class recovery card rather than an error.
///
/// ## Why it carries the INSTANT and the ZONE, not the wall time
///
/// The RPC returns both — `start` / `end` (instants) and `start_local` /
/// `end_local` (`HH:mm` strings in the facility's zone). Only the instants are
/// parsed here, and every rendered time goes back through
/// [AppointmentTimeFormat] with [timezone]. Two independent sources of one
/// displayed value is how a drift bug hides (the same call 07-11 made about the
/// GENERATED wall-time columns), and the wall-time string could not express the
/// cross-zone suffix a travelling patient needs.
class FreeSlot {
  const FreeSlot({
    required this.start,
    required this.end,
    required this.timezone,
    required this.slotMinutes,
    required this.taken,
    this.source,
  });

  /// The window's start INSTANT (UTC).
  final DateTime start;

  /// The window's end INSTANT (UTC).
  final DateTime end;

  /// The FACILITY's IANA zone — the zone this slot renders in, always.
  final String timezone;

  final int slotMinutes;

  /// True when a live appointment already occupies this window. Advisory: the
  /// EXCLUDE constraint is what actually decides (LBF-6 / D7-13).
  final bool taken;

  /// `'template'` or `'override'` — which rule produced this window. Carried so
  /// the day-closed empty can say whether an override closed the day, and never
  /// rendered raw.
  final String? source;

  bool get isFree => !taken;

  /// Which part-of-day header this slot groups under (UI-SPEC surface 4).
  ///
  /// Decided on the hour AS READ IN THE FACILITY'S ZONE — the same clock the
  /// chip's label shows. Deciding it on the UTC hour would file a 09:00 PKT slot
  /// under "Evening" for a Pakistani clinic.
  SlotPartOfDay get partOfDay {
    final hour = AppointmentTimeFormat.inZone(start, timezone).hour;
    if (hour < 12) return SlotPartOfDay.morning;
    if (hour < 17) return SlotPartOfDay.afternoon;
    return SlotPartOfDay.evening;
  }

  /// The facility-zone calendar day this slot belongs to — the date-strip key.
  DateTime get dayKey => AppointmentTimeFormat.dayKey(start, timezone);

  /// True when this window overlaps [otherStart]–[otherEnd] (half-open `[)`,
  /// exactly like the server's `tstzrange(start, end, '[)')`).
  ///
  /// Half-open matters: a 09:00–09:30 appointment does NOT overlap a 09:30–10:00
  /// slot, and a closed-interval test here would warn about a back-to-back pair
  /// the server is perfectly happy to book.
  bool overlaps(DateTime otherStart, DateTime otherEnd) =>
      start.toUtc().isBefore(otherEnd.toUtc()) &&
      otherStart.toUtc().isBefore(end.toUtc());

  factory FreeSlot.fromJson(Map<String, dynamic> json) {
    final start = _instant(json['start']);
    final end = _instant(json['end']);
    if (start == null || end == null) {
      throw const FormatException('a free slot must carry both start and end');
    }
    final zone = (json['timezone'] as String?)?.trim();
    return FreeSlot(
      start: start,
      end: end,
      timezone: zone == null || zone.isEmpty
          ? AppointmentTimeFormat.fallbackZone
          : zone,
      // The RPC always sets slot_minutes; the derived fallback keeps a malformed
      // payload from becoming a zero-length booking request the server would then
      // refuse as bad_duration for a reason the patient cannot act on.
      slotMinutes: json['slot_minutes'] is int
          ? json['slot_minutes'] as int
          : end.difference(start).inMinutes,
      taken: json['taken'] == true,
      source: (json['source'] as String?)?.trim(),
    );
  }

  static List<FreeSlot> listFrom(Object? payload) {
    if (payload is! List) return const [];
    return payload
        .whereType<Map>()
        .map((row) => FreeSlot.fromJson(row.cast<String, dynamic>()))
        .toList(growable: false);
  }
}

/// Parses a `timestamptz` into an INSTANT.
///
/// PostgREST emits an offset-bearing ISO string, so `DateTime.parse` already
/// yields the right moment; `.toUtc()` only normalises the representation so
/// every comparison downstream is instant-vs-instant. Same helper shape as
/// `appointment.dart`'s, kept local so neither file has to export a private.
DateTime? _instant(dynamic v) {
  if (v is! String) return null;
  return DateTime.tryParse(v)?.toUtc();
}

/// Morning · Afternoon · Evening — the UI-SPEC surface-4 grouping.
enum SlotPartOfDay { morning, afternoon, evening }

/// One facility-local day's worth of slots, as the time step reads it.
///
/// The distinction between "no windows at all" and "every window taken" is the
/// whole reason this is a class rather than a bare list: they are two DIFFERENT
/// empty states with two different next steps (UI-SPEC surface 4 requires three
/// distinct empties, M-007), and a caller holding only `slots.where(isFree)`
/// cannot tell them apart.
class DaySlots {
  const DaySlots({
    required this.day,
    required this.slots,
    this.closedByOverride = false,
    this.closedReason,
  });

  /// `DateTime.utc(y, m, d)` in the FACILITY's zone — an identity token, never
  /// formatted directly.
  final DateTime day;

  final List<FreeSlot> slots;

  /// DF-113. This day is shut by a `closed` OVERRIDE, as opposed to merely
  /// having no template (a weekend).
  ///
  /// [isClosed] cannot tell those apart — both are zero windows — and the slots
  /// RPC cannot say either, which is the whole reason `api_get_closed_days`
  /// exists. Defaults false, so a caller that does not supply it degrades to the
  /// pre-DF-113 wording rather than claiming an override that may not be there.
  final bool closedByOverride;

  /// The staff-recorded reason for that closure ("Eid holiday"), when one was
  /// entered. Null both when no reason was recorded AND when the day is not
  /// closed by an override — the copy that uses it must not distinguish those.
  final String? closedReason;

  List<FreeSlot> get free =>
      slots.where((s) => s.isFree).toList(growable: false);

  /// The clinic publishes NO hours this day (a `closed` override, a weekend, or
  /// no template covers it).
  bool get isClosed => slots.isEmpty;

  /// Hours are published but every window is occupied.
  bool get isFull => slots.isNotEmpty && free.isEmpty;

  bool get hasFree => free.isNotEmpty;

  List<FreeSlot> freeIn(SlotPartOfDay part) =>
      free.where((s) => s.partOfDay == part).toList(growable: false);
}
