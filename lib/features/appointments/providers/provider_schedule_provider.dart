import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/appointment_repository.dart';
import '../data/availability_repository.dart';
import '../domain/appointment_time_format.dart';
import '../domain/availability_template.dart';
import '../domain/free_slot.dart';
import '../domain/provider_schedule.dart';
import '../domain/provider_search.dart';
import 'appointment_today_provider.dart';
import 'manage_availability_provider.dart';

part 'provider_schedule_provider.g.dart';

/// The FACILITY's IANA zone, taken from a payload rather than guessed.
///
/// Every non-today read has to name its own range bounds (`…0116` defaults to
/// the facility day only when BOTH are omitted), and the bounds of "28 July at
/// this clinic" are a zone question. No shipped read path discloses
/// `facilities.timezone` directly — but `api_get_provider_schedule` returns it,
/// so the TODAY read is the source and this provider just carries it forward.
/// That is deliberately not a second read: reusing the one already made costs
/// no round trip and, more importantly, no second `authz.audit_log` row.
///
/// Falls back to the formatter's UTC fallback when there is no target at all,
/// which is a state with nothing to render anyway.
@Riverpod(keepAlive: true)
Future<String> scheduleZone(Ref ref) async {
  final today = await ref.watch(appointmentTodayProvider.future);
  return today?.timezone ?? AppointmentTimeFormat.fallbackZone;
}

/// The availability-editor snapshot, read by the SCHEDULE so it can tell a day
/// CLOSED by an override from a weekday that simply has no hours (D7-01b).
///
/// The schedule's own two reads cannot answer that question: `…0115` returns
/// resolved WINDOWS, and a closed day resolves to none — indistinguishable from
/// a weekend. `api_get_availability_editor` (`…0124`) is the only shipped read
/// that discloses the override itself, and it discloses the `overrides` list
/// ABOVE its edit gate (`…0124:166-183`, outside the `IF v_can_edit` blocks
/// that guard `delegates` and `booked_by_date`), so a viewer who may not edit
/// still learns the day is closed.
///
/// **autoDispose (`@riverpod`), deliberately NOT the `keepAlive` of
/// [scheduleZone] beside it.** The snapshot carries a practitioner's
/// configuration and a per-day count of their patients' appointments, so it
/// must not outlive the screen or survive a sign-out — the same reason
/// [availabilityEditor] itself is autoDispose.
///
/// Resolves through [availabilityEditorTargetProvider] rather than building a
/// target by hand, so "whose calendar is on screen" keeps exactly ONE
/// definition, and this shares the editor's family cache instead of paying for
/// a second read of the same RPC.
///
/// Null is a real state (no target, or the read has not landed) and every
/// caller must degrade to "not closed" rather than assert closure.
@riverpod
Future<AvailabilityEditorSnapshot?> scheduleAvailability(Ref ref) async {
  final target =
      await ref.watch(availabilityEditorTargetProvider(kAvailabilitySelfSentinel).future);
  if (target == null) return null;
  return ref.watch(availabilityEditorProvider(target).future);
}

/// ONE static day of the schedule — every day that is **not** today (D7-33).
///
/// Deliberately a plain request-response provider with **no socket**: a future
/// day carries no live affordance at all (no reconnecting banner, no pill, no
/// dot), because a static day that looks live is a lie the provider would act
/// on. Pull-to-refresh is the only refresh gesture there.
///
/// autoDispose: it holds the day's appointments, which are PHI, so it must not
/// outlive the screen or survive a sign-out.
@riverpod
Future<ProviderScheduleDay?> providerScheduleDay(Ref ref, DateTime day) async {
  final target = await ref.watch(scheduleTargetProvider.future);
  if (target == null) return null;
  final zone = await ref.watch(scheduleZoneProvider.future);
  return loadScheduleDay(
    appointments: ref.watch(appointmentRepositoryProvider),
    availability: ref.watch(availabilityRepositoryProvider),
    target: target,
    dayKey: day,
    zoneHint: zone,
  );
}

/// The WEEK toggle's seven day summaries (QUAL-02 / D7-31).
///
/// **A list of day summaries, never a rendered grid.** D7-31 chose the day list
/// to keep low-end Android smooth and the founder re-confirmed it at the design
/// gate; a 7×N time grid reintroduces exactly the cost the decision avoided.
///
/// One schedule read covers the whole week (the server caps the span at 62
/// days, so 7 is comfortably inside it) and the seven free/busy grids are
/// fetched concurrently — seven sequential round trips would make the toggle
/// feel broken on a Pakistani mobile network, and `api_get_available_slots` has
/// no rate limit of its own (unlike the directory search).
///
/// The per-day counts are computed by building a real [ProviderScheduleDay] for
/// each day, so "booked", "arrived" and "free" mean exactly the same thing in
/// the week rows as they do in the day view — one definition, not two.
@riverpod
Future<List<ScheduleDaySummary>> providerScheduleWeek(
  Ref ref,
  DateTime weekStart,
) async {
  final target = await ref.watch(scheduleTargetProvider.future);
  if (target == null) return const [];
  final zone = await ref.watch(scheduleZoneProvider.future);

  final days = <DateTime>[
    for (var i = 0; i < 7; i++) AppointmentTimeFormat.shiftDay(weekStart, i),
  ];

  final range = await ref.watch(appointmentRepositoryProvider).providerSchedule(
        practitionerId: target.practitionerId,
        organizationId: target.organizationId,
        from: AppointmentTimeFormat.dayStartInstant(weekStart, zone),
        to: AppointmentTimeFormat.dayStartInstant(
          AppointmentTimeFormat.shiftDay(weekStart, 7),
          zone,
        ),
      );

  final availability = ref.watch(availabilityRepositoryProvider);
  final grids = await Future.wait<List<FreeSlot>>([
    for (final day in days)
      availability.slotsForDay(
        practitionerId: target.practitionerId,
        organizationId: target.organizationId,
        date: day,
      ),
  ]);

  // Closure is ADDITIVE information: if this read fails we simply do not know
  // about overrides and every row falls back to the pre-existing answer. It
  // must never take the whole week down — a week that fails to render because
  // an advisory lookup errored is a worse outcome than a week that cannot
  // distinguish "closed" from "no hours".
  AvailabilityEditorSnapshot? editor;
  try {
    editor = await ref.watch(scheduleAvailabilityProvider.future);
  } catch (_) {
    editor = null;
  }

  final now = DateTime.now().toUtc();
  return <ScheduleDaySummary>[
    for (var i = 0; i < days.length; i++)
      () {
        final day = days[i];
        final dayModel = ProviderScheduleDay(
          day: day,
          timezone: range.timezone,
          appointments: range.appointments
              .where((a) =>
                  a.startTime != null &&
                  AppointmentTimeFormat.dayKey(a.startTime!, range.timezone) ==
                      day)
              .toList(growable: false),
          slots: grids[i],
          fetchedAt: now,
        );
        return ScheduleDaySummary(
          day: day,
          // An INSTANT inside the day, so the row label goes through the same
          // zone-correct formatter as everything else (a day key must never be
          // formatted directly — contract § 3 rule 3).
          anchor: AppointmentTimeFormat.dayStartInstant(day, range.timezone),
          timezone: range.timezone,
          bookedCount: dayModel.bookedCount,
          arrivedCount: dayModel.arrivedCount,
          freeSlotCount: dayModel.freeSlotCount,
          hasPublishedHours: dayModel.hasPublishedHours,
          // Off the same `dayModel` as the counts above, for the same "one
          // definition, not two" reason: a closed day that still carries
          // standing appointments must be the SAME judgement in a week row as
          // it is in the day list, which reads
          // `ProviderScheduleDay.hasRowsOutsidePublishedHours` directly.
          hasRowsOutsidePublishedHours: dayModel.hasRowsOutsidePublishedHours,
          // Resolved PER DAY from the one snapshot — seven independent
          // judgements, never one boolean hoisted out of the loop.
          closedByOverride:
              editor?.isClosedOn(CalendarDate.fromParts(day)) ?? false,
        );
      }(),
  ];
}

/// The practitioners a nurse / receptionist can pick between at their facility.
///
/// Reuses the shipped discovery RPC (`api_search_providers`, `…0118`) in
/// `provider` mode with an EMPTY query, which is a legitimate call there: the
/// 3-character minimum applies to a NAME search only, and a facility-narrowed
/// browse deliberately carries no query (`…0118:1046`). It returns exactly the
/// doctors who publish ACTIVE hours at this facility — which is the same set
/// whose schedules are worth opening.
///
/// ⚠ It is RATE-LIMITED at 120 calls per rolling hour per caller and the budget
/// is charged before any matching work, so this is fetched once and cached for
/// the session rather than on every tab visit.
@Riverpod(keepAlive: true)
Future<List<ProviderResult>> facilityPractitioners(Ref ref) async {
  final context = await ref.watch(scheduleContextProvider.future);
  final organizationId = context.organizationId;
  if (organizationId == null) return const [];
  final results = await ref.watch(availabilityRepositoryProvider).search(
        mode: ProviderSearchMode.provider,
        query: '',
        organizationId: organizationId,
      );
  return results.whereType<ProviderResult>().toList(growable: false);
}

/// WHOSE appointment each row is — **DF-114**, closed by `…0123`.
///
/// ## Why the family key is a STRING of ids rather than a day
///
/// The name read is AUDITED and writes **one `authz.audit_log` row per CALL**,
/// so the unit that must be cached is the ID SET, not the screen. Keying on the
/// ids means the audited call is made once per distinct set and re-made only
/// when the set actually changes — which is exactly when a name could be
/// missing. Keying on a DAY would silently re-audit on every realtime
/// reconcile, even when the day's appointments did not change; keying per ROW
/// would write one audit row per appointment for a single glance at a schedule.
///
/// [idsKey] is a comma-joined list of appointment ids. Callers build it with
/// [scheduleLabelKey], which SORTS — two renders of the same day in a different
/// order must be one cache entry and one audited read, not two.
///
/// A failed or absent name is NOT an error: the rows render exactly as 07-13
/// shipped them (time · status · markers · purpose) rather than blanking, so
/// this returns an empty map instead of propagating.
@riverpod
Future<Map<String, String>> schedulePatientLabels(Ref ref, String idsKey) async {
  if (idsKey.isEmpty) return const {};
  final ids = idsKey.split(',');
  try {
    return await ref
        .watch(appointmentRepositoryProvider)
        .patientLabels(ids);
  } on AppointmentException {
    // The name is an enrichment of a row that already renders. Degrading to "no
    // name" is the honest fallback; failing the schedule because a label read
    // failed would be a worse screen than the one this replaced.
    return const {};
  }
}

/// The stable cache key for [schedulePatientLabels] — sorted, comma-joined.
///
/// Sorting is load-bearing rather than tidy: the schedule orders rows by start
/// time and the detail rail passes a single id, so without it the same set
/// reached by two paths would be two cache entries and two audited reads.
String scheduleLabelKey(Iterable<String> appointmentIds) {
  final ids = appointmentIds.toSet().toList(growable: false)..sort();
  return ids.join(',');
}
