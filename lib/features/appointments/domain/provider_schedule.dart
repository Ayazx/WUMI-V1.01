/// The provider-side schedule models (UI-SPEC surfaces 10 · 11 · 15).
///
/// Widget-free on purpose — every rule below (which rows land on the timeline,
/// how contiguous free windows collapse, what each stat tile counts, which of
/// the four empties a day is in) is unit-testable without a widget tree or a
/// Riverpod container, exactly as `PatientAppointmentsView` is for the patient
/// rails.
library;

import 'appointment.dart';
import 'appointment_status.dart';
import 'appointment_time_format.dart';
import 'free_slot.dart';

/// The realtime socket state of the TODAY view.
///
/// Mirrors `PharmacyInboxConnection` (`lib/features/pharmacist/domain/
/// pharmacy_inbox.dart:6`) one-for-one, because the notifier is a clone of the
/// FIXED pharmacy inbox and the two must stay legible as the same shape.
/// Drives the QUIET "Reconnecting…" affordance — never an error; the last-good
/// day stays on screen while the socket rejoins and the 12s poll covers it.
enum AppointmentTodayConnection { live, reconnecting }

/// WHOSE schedule is being read, and WHERE.
///
/// `api_get_provider_schedule` (`…0116:291`) requires BOTH ids and refuses a
/// NULL organization outright, so this pair is the precondition for every read
/// on these surfaces. It is resolved once (see `scheduleTargetProvider`) rather
/// than threaded through every widget.
class ScheduleTarget {
  const ScheduleTarget({
    required this.practitionerId,
    required this.organizationId,
    this.facilityName,
  });

  final String practitionerId;
  final String organizationId;

  /// The facility's display name for the header label. Null when the
  /// `facilities` read returned nothing — the header then omits the label
  /// rather than showing a blank chip.
  final String? facilityName;

  @override
  bool operator ==(Object other) =>
      other is ScheduleTarget &&
      other.practitionerId == practitionerId &&
      other.organizationId == organizationId &&
      other.facilityName == facilityName;

  @override
  int get hashCode => Object.hash(practitionerId, organizationId, facilityName);
}

/// One entry on the provider's day timeline.
///
/// A sealed pair rather than one class with nullable halves: a free window has
/// no patient, no status and no id, and encoding that as "an appointment where
/// everything is null" is how a row ends up rendering an empty status chip.
sealed class ScheduleEntry {
  const ScheduleEntry();

  /// The entry's start INSTANT (UTC). Never rendered raw — always resolved
  /// through the facility's IANA zone first.
  DateTime get start;

  DateTime get end;
}

/// A real appointment row.
class ScheduleAppointmentEntry extends ScheduleEntry {
  const ScheduleAppointmentEntry(this.appointment);

  final Appointment appointment;

  @override
  DateTime get start => appointment.startTime!;

  @override
  DateTime get end => appointment.endTime ?? appointment.startTime!;
}

/// A CONTIGUOUS run of free windows, collapsed to ONE row.
///
/// The founder-approved composition (07-DESIGN-GATE surface 3) collapses
/// adjacent free slots into a single dim row — "9:20 – 10:00 AM free" — so a
/// quiet morning reads as one line instead of eight identical ones.
class ScheduleFreeEntry extends ScheduleEntry {
  const ScheduleFreeEntry({
    required this.start,
    required this.end,
    required this.slotCount,
  });

  @override
  final DateTime start;

  @override
  final DateTime end;

  /// How many bookable windows this run collapses. Kept so the row can be
  /// counted honestly by the "Free" tile without re-deriving it.
  final int slotCount;
}

/// ONE facility-local day of a practitioner's schedule.
///
/// [appointments] is `api_get_provider_schedule`'s projection for the day;
/// [slots] is `api_get_available_slots`' ADVISORY free/busy grid for the same
/// day. They are two different reads with two different failure modes, which is
/// why [slotsLoaded] exists: a failed slot read must degrade to "we cannot show
/// the free windows" rather than blanking the appointments the provider can
/// still act on.
class ProviderScheduleDay {
  const ProviderScheduleDay({
    required this.day,
    required this.timezone,
    required this.appointments,
    required this.slots,
    required this.fetchedAt,
    this.slotsLoaded = true,
    this.connection = AppointmentTodayConnection.live,
    this.changeCount = 0,
  });

  /// `DateTime.utc(y, m, d)` in the FACILITY's zone — an identity token, never
  /// formatted directly (contract § 3 rule 3). Render it with
  /// [AppointmentTimeFormat.dayHeader] from an instant.
  final DateTime day;

  /// The FACILITY's IANA zone, as the schedule RPC reported it. Every time on
  /// this day renders through it — never the device's, never the row's own.
  final String timezone;

  final List<Appointment> appointments;

  /// The advisory free/busy grid. Empty means the day publishes NO hours (a
  /// weekend, a `closed` override, or no template covers it) — the three cases
  /// are genuinely indistinguishable **from this payload**.
  ///
  /// They are no longer indistinguishable to the SCREEN: the closed case is
  /// supplied separately from `api_get_availability_editor` (`…0124`), the only
  /// shipped read that discloses the override row itself, and passed into
  /// [emptyState]. This field's own blindness is unchanged; what changed is
  /// that it is no longer the only source.
  final List<FreeSlot> slots;

  /// Whether [slots] is a real answer. False when the free-window read failed;
  /// the day then renders its appointments and says the free windows are
  /// unavailable, instead of silently claiming a full day.
  final bool slotsLoaded;

  /// When the last SUCCESSFUL reconcile landed (UTC). Drives the honest
  /// "Last updated 9:41 AM" line when it is older than 2× the heartbeat.
  final DateTime fetchedAt;

  final AppointmentTodayConnection connection;

  /// Realtime changes buffered while the list is scrolled (the "N schedule
  /// changes" pill). Always 0 on a static (non-today) day.
  final int changeCount;

  ProviderScheduleDay copyWith({
    List<Appointment>? appointments,
    List<FreeSlot>? slots,
    bool? slotsLoaded,
    DateTime? fetchedAt,
    AppointmentTodayConnection? connection,
    int? changeCount,
  }) =>
      ProviderScheduleDay(
        day: day,
        timezone: timezone,
        appointments: appointments ?? this.appointments,
        slots: slots ?? this.slots,
        slotsLoaded: slotsLoaded ?? this.slotsLoaded,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        connection: connection ?? this.connection,
        changeCount: changeCount ?? this.changeCount,
      );

  /// The rows that appear on the timeline, soonest first.
  ///
  /// `cancelled` is EXCLUDED and everything else is kept. A cancelled window is
  /// genuinely back in the pool (`…0114`'s partial EXCLUDE covers only
  /// `booked`/`arrived`/`fulfilled`), so it belongs in the free run, not as a
  /// row. A `noshow` row STAYS: the provider needs to see that the patient did
  /// not come — it is the day's record, not a slot offer.
  List<Appointment> get timelineAppointments {
    final rows = appointments
        .where((a) =>
            a.startTime != null && a.status != AppointmentStatus.cancelled)
        .toList()
      ..sort((a, b) => a.startTime!.compareTo(b.startTime!));
    return List.unmodifiable(rows);
  }

  /// Patients who are HERE and waiting — the pinned strip (surface 10).
  List<Appointment> get arrivedWaiting => List.unmodifiable(
        timelineAppointments
            .where((a) => a.status == AppointmentStatus.arrived),
      );

  int get bookedCount =>
      appointments.where((a) => a.status == AppointmentStatus.booked).length;

  int get arrivedCount => arrivedWaiting.length;

  /// The free windows, contiguous runs collapsed to one entry each.
  ///
  /// A slot that overlaps a timeline row is NOT free, whatever the server's
  /// advisory `taken` flag said: `…0115`'s anti-join deliberately ignores
  /// `is_overbook` rows and `noshow` rows, so without this filter an overbooked
  /// 12:00 would render as a row AND as a free window at the same time — two
  /// contradictory statements about one slot on one screen.
  List<ScheduleFreeEntry> get freeWindows {
    if (!slotsLoaded) return const [];
    final rows = timelineAppointments;
    final free = slots
        .where((s) => s.isFree)
        .where((s) => !rows.any((a) =>
            s.overlaps(a.startTime!, a.endTime ?? a.startTime!)))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final merged = <ScheduleFreeEntry>[];
    for (final slot in free) {
      final last = merged.isEmpty ? null : merged.last;
      // Contiguous == the previous run ends exactly where this one starts.
      // `!isBefore` rather than `==` so an overlapping pair (which the grid
      // should never produce, but a custom override could) still merges rather
      // than rendering two rows that claim the same minutes.
      if (last != null && !slot.start.toUtc().isAfter(last.end.toUtc())) {
        merged[merged.length - 1] = ScheduleFreeEntry(
          start: last.start,
          end: slot.end.toUtc().isAfter(last.end.toUtc()) ? slot.end : last.end,
          slotCount: last.slotCount + 1,
        );
      } else {
        merged.add(
          ScheduleFreeEntry(start: slot.start, end: slot.end, slotCount: 1),
        );
      }
    }
    return List.unmodifiable(merged);
  }

  /// What the "Free" tile counts: bookable WINDOWS still open on this day, not
  /// collapsed rows. Zero when the free read failed (and the tile says so).
  int get freeSlotCount =>
      freeWindows.fold<int>(0, (sum, w) => sum + w.slotCount);

  /// The timeline: appointment rows and collapsed free runs, interleaved by
  /// start instant.
  List<ScheduleEntry> get entries {
    final all = <ScheduleEntry>[
      for (final a in timelineAppointments) ScheduleAppointmentEntry(a),
      ...freeWindows,
    ]..sort((a, b) => a.start.toUtc().compareTo(b.start.toUtc()));
    return List.unmodifiable(all);
  }

  /// True when this day's published hours came from an availability OVERRIDE —
  /// the "Hours changed" chip (D7-01b).
  ///
  /// ⚠ Scope: only from THIS payload. `…0115` returns the windows it resolved,
  /// each tagged `template` or `override`, and a day CLOSED by an override
  /// resolves to no windows at all — so closure is invisible *here*. It is no
  /// longer invisible to the SCREEN: the closed case is supplied separately
  /// from the availability-editor read and passed to [emptyState]. This getter
  /// stays "a window I received came from an override", i.e. a CHANGED day.
  bool get hasOverride => slots.any((s) => s.source == 'override');

  /// Hours are published for this day.
  bool get hasPublishedHours => slots.isNotEmpty;

  /// Which of the four P2 empties this day is in (M-007 — four DISTINCT
  /// empties, each with a different next step). Null when the day has rows.
  ///
  /// [closedByOverride] cannot be derived from this payload (see [hasOverride])
  /// — it comes from the availability-editor snapshot, which is the only
  /// shipped read that discloses a `closed` override. It is a parameter rather
  /// than a field so a caller that does not know stays on the pre-existing
  /// three-way answer instead of silently claiming "not closed".
  ScheduleDayEmpty? emptyState({bool closedByOverride = false}) {
    if (timelineAppointments.isNotEmpty) return null;
    // A FAILED free-times read is not an empty day, and it is not a closed one
    // either — an unknown grid cannot support any empty claim. This guard must
    // stay AHEAD of the closure branch.
    if (!slotsLoaded) return null;
    if (hasPublishedHours) return ScheduleDayEmpty.noAppointments;
    if (closedByOverride) return ScheduleDayEmpty.closedByOverride;
    return ScheduleDayEmpty.noHours;
  }

  /// True when the day publishes NO hours yet still carries appointments —
  /// the "these were booked before the hours changed" case, which is a real
  /// D7-01b outcome (closing a day does NOT cancel what is already booked).
  bool get hasRowsOutsidePublishedHours =>
      slotsLoaded && !hasPublishedHours && timelineAppointments.isNotEmpty;

  /// True when [nowUtc] is more than [staleAfter] past the last successful
  /// reconcile — the honest "Last updated 9:41 AM" line. A fake-live view is
  /// worse than a stale one that admits it (UI-SPEC § Realtime).
  bool isStale(DateTime nowUtc, {Duration staleAfter = const Duration(minutes: 2)}) =>
      nowUtc.toUtc().difference(fetchedAt.toUtc()) > staleAfter;
}

/// The four distinct day empties (surface 10).
enum ScheduleDayEmpty {
  /// Hours are published; nobody has booked them yet.
  noAppointments,

  /// No hours are published for this day at all — a weekday the weekly
  /// template never opened, or a practitioner who has published nothing.
  noHours,

  /// An availability OVERRIDE closed this specific date (D7-01b).
  ///
  /// Distinct from [noHours] because the next step differs: [noHours] invites
  /// publishing hours, while a deliberately closed day is already correct and
  /// only needs to say so — with its reason when one was recorded. Rendering
  /// the two identically told a doctor their Eid holiday was an unconfigured
  /// weekday.
  closedByOverride,
}

/// One row of the WEEK toggle — a day SUMMARY, never a rendered grid.
///
/// D7-31 chose the day list to keep low-end Android smooth, and a 7×N time grid
/// reintroduces exactly that cost; the founder re-confirmed the list at the
/// design gate (surface 3). So the week is seven of these.
class ScheduleDaySummary {
  const ScheduleDaySummary({
    required this.day,
    required this.anchor,
    required this.timezone,
    required this.bookedCount,
    required this.arrivedCount,
    required this.freeSlotCount,
    required this.hasPublishedHours,
    this.closedByOverride = false,
    this.hasRowsOutsidePublishedHours = false,
  });

  /// `DateTime.utc(y, m, d)` — the identity token this row selects.
  final DateTime day;

  /// An INSTANT inside this facility-local day, so the row's label can be
  /// rendered by the same zone-correct formatter every other surface uses
  /// (the day key itself must never be formatted).
  final DateTime anchor;

  final String timezone;
  final int bookedCount;
  final int arrivedCount;
  final int freeSlotCount;
  final bool hasPublishedHours;

  /// An override CLOSED this date. Carried per-row: the week resolves seven
  /// independent judgements from one snapshot, and a single boolean hoisted out
  /// of the loop would mark all seven closed the moment any one of them was.
  final bool closedByOverride;

  /// This day publishes NO hours and still carries appointments — the row-level
  /// mirror of [ProviderScheduleDay.hasRowsOutsidePublishedHours], carried
  /// per-row for exactly the reason [closedByOverride] is.
  ///
  /// Not derivable from [bookedCount] + [arrivedCount]: `timelineAppointments`
  /// also keeps `noshow` and `fulfilled` rows, which neither count includes, so
  /// summing the two would call a closed day with three no-shows empty.
  final bool hasRowsOutsidePublishedHours;

  /// Whether the row shows its counts — deliberately **not**
  /// [hasPublishedHours] alone.
  ///
  /// Closing a date never cancels what is already booked (D7-01b), so a closed
  /// day can hold five standing appointments. The counts are computed for it
  /// correctly (`provider_schedule_provider.dart:172-175` builds a real
  /// [ProviderScheduleDay] per day and reads them off it) — before this getter
  /// they were simply never rendered, and the week row said only "Closed" over
  /// five booked patients. That is the most dangerous reading this surface can
  /// produce, and it is the one a clinician most needs not to get.
  ///
  /// The day view has never had the defect: its stat tiles are unconditional
  /// (`provider_schedule_screen.dart:640-657`) and a separate notice names the
  /// closure. This is that same rule, one surface over — the week must make the
  /// distinctions the day view makes, or the defect is merely moved.
  bool get showsCounts => hasPublishedHours || hasRowsOutsidePublishedHours;
}
