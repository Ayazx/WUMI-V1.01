import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inbox_kit.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/reconnecting_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../data/appointment_offline.dart';
import '../domain/appointment.dart';
import '../domain/appointment_status.dart';
import '../domain/appointment_time_format.dart';
import '../domain/availability_template.dart';
import '../domain/provider_schedule.dart';
import '../domain/provider_search.dart';
import '../providers/appointment_today_provider.dart';
import '../providers/patient_appointments_provider.dart' show asyncReadFailed;
import '../providers/provider_schedule_provider.dart';
import 'widgets/appointment_action_row.dart';
import 'widgets/lifecycle_actions.dart';

/// The provider schedule — UI-SPEC surface 10 (D7-30 / D7-31 / D7-33), mounted
/// as the Schedule tab of BOTH the doctor and the nurse shell.
///
/// ## The founder-approved composition (07-DESIGN-GATE surface 3)
///
/// A **hybrid**: the three stat tiles the UI-SPEC specifies (Booked · Arrived ·
/// Free) **and** the time in a fixed leading gutter column, so the day scans as
/// a timeline. Below that: the day header (`Today · Mon, 27 Jul 2026`) with a
/// "Hours changed" chip when the day carries an override, then time-ordered
/// rows, with **contiguous free windows collapsed to ONE dim row each**.
///
/// **Week is a 7-row list of day summaries, never a rendered grid** — D7-31
/// chose the day list to keep low-end Android smooth, and a 7×N time grid
/// reintroduces exactly that cost. Day is the default.
///
/// ## Two binding corrections the gate made to the UI-SPEC's own wording
///
/// 1. **The "Arrived, waiting" strip is NOT a literal `_NeedsAttention` clone.**
///    §10 says clone it, but `_NeedsAttention` is the 0.14-wash form, and D6-45
///    measured a status pill on a 0.14 wash at **4.19 — FAILS AA**. This strip
///    carries an `Arrived` pill, so it is a plain `surface` card + a
///    `labAbnormal` 1px border + the shared `StatusPill`. The UI-SPEC
///    contradicts itself there; D6-45 wins.
/// 2. **Nothing is dimmed with `opacity`** — a free row is `textSecondary`,
///    which is AA-guarded by `test/core/theme/text_secondary_contrast_test.dart`.
///    Opacity multiplies against whatever is behind it and drifts per surface.
///
/// The facility label is deliberately NOT `_NeedsAttention`'s sibling
/// `_FacilityChip`: that chip is white-on-white@0.18, built to sit on the
/// Glass-Sky gradient, and it would be unreadable on `surface` here. Same class
/// of mistake as (1), so the label is an icon + `textSecondary` row instead.
///
/// ## Live vs static (D7-33)
///
/// **Today** is served by the realtime [appointmentTodayProvider]. **Every
/// other day is static** and carries no live affordance at all — no
/// reconnecting banner, no changes pill, no dot. A static day that looks live
/// is a lie a provider would act on.
class ProviderScheduleScreen extends ConsumerStatefulWidget {
  const ProviderScheduleScreen({super.key});

  @override
  ConsumerState<ProviderScheduleScreen> createState() =>
      _ProviderScheduleScreenState();
}

enum _ScheduleView { day, week }

class _ProviderScheduleScreenState
    extends ConsumerState<ProviderScheduleScreen> {
  final ScrollController _scroll = ScrollController();

  _ScheduleView _view = _ScheduleView.day;

  /// The facility-local day key on screen. Null means TODAY — deliberately a
  /// sentinel rather than a computed date, because the client does not know the
  /// facility's calendar day until a payload tells it (D7-27), and guessing it
  /// from the device is the `…0072` defect.
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_reportScrollPosition);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_reportScrollPosition)
      ..dispose();
    super.dispose();
  }

  /// Tells the realtime notifier whether the list is idle at the top, which is
  /// what decides live-apply vs buffering behind the changes pill.
  void _reportScrollPosition() {
    if (!_scroll.hasClients) return;
    ref
        .read(appointmentTodayProvider.notifier)
        .setIdleAtTop(_scroll.offset <= 0);
  }

  bool get _isToday => _selectedDay == null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final targetAsync = ref.watch(scheduleTargetProvider);
    final target = targetAsync.value;

    // The week the Week toggle shows is DERIVED from [_selectedDay], never
    // stored beside it. It used to be its own field, assigned once — the first
    // time Week was opened — and never re-anchored, so paging Day forward to
    // Mon 14 Sep and then tapping Week still showed 7–13 Sep. Two states
    // answering one question ("which days am I looking at?") will drift; one
    // state cannot. Selecting a row in the week already writes [_selectedDay],
    // so the round trip Week → Day → Week is closed by the same derivation.
    //
    // WATCHED (not `_todayKey()`'s `ref.read`) and narrowed with `.select` to
    // the day KEY: the anchor for "no day picked yet" is TODAY, which the
    // client does not know until a payload discloses it (D7-27). Reading it
    // imperatively meant a Week opened before the first payload landed showed
    // the skeleton forever, because nothing rebuilt when the answer arrived.
    // `.select` is what keeps that from re-rendering the screen on every
    // realtime reconcile — the key changes at most once a day. Same idiom as
    // `lib/app.dart:141`.
    final todayKey =
        ref.watch(appointmentTodayProvider.select((a) => a.value?.day));
    final anchorDay = _selectedDay ?? todayKey;
    final weekStart = anchorDay == null ? null : _mondayOf(anchorDay);

    // DF-132: the availability editor's entry point OUTSIDE the empty state.
    // The UI-SPEC (:835) puts a "Manage availability" CTA on the no-hours
    // empty, and that ships below — but that empty exists only until the first
    // hours are published, so on its own it leaves an editor with hours in it
    // reachable from nowhere but the kDebugMode jump menu, which is tree-shaken
    // out of release. Gated on the SERVER's answer
    // (`authz.can_edit_availability`, surfaced as
    // AvailabilityEditorSnapshot.canEdit) rather than on a role guess, so a
    // nurse sees it exactly when they are a delegate of the doctor currently
    // picked. Unresolved or failed reads degrade to ABSENT — the same "we do
    // not know" fallback the day list applies to closure, and the safe
    // direction for an affordance whose server call would refuse anyway.
    final canEditAvailability =
        ref.watch(scheduleAvailabilityProvider).value?.canEdit ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.scheduleTitle),
        actions: [
          if (canEditAvailability)
            IconButton(
              icon: const Icon(Symbols.edit_calendar),
              tooltip: l10n.availabilityTitle,
              // The `me` sentinel, never a hand-built path: it resolves through
              // the SAME scheduleTargetProvider this screen is already pointed
              // at, so the button and its destination cannot disagree about
              // whose calendar is being opened.
              onPressed: () =>
                  context.push(RouteNames.clinicianManageAvailabilityPath()),
            ),
        ],
      ),
      body: SafeArea(
        child: targetAsync.isLoading && !targetAsync.hasValue
            ? const _ScheduleSkeleton()
            : target == null
            ? _ScheduleTargetMissing(
                onPick: (id) =>
                    ref.read(scheduleSubjectProvider.notifier).select(id),
              )
            : Column(
                children: [
                  _ScheduleHeader(
                    target: target,
                    view: _view,
                    onViewChanged: _setView,
                    onPickPractitioner: (id) =>
                        ref.read(scheduleSubjectProvider.notifier).select(id),
                  ),
                  SizedBox(height: dimens.sm),
                  Expanded(
                    child: _view == _ScheduleView.week
                        ? _WeekBody(
                            weekStart: weekStart,
                            onDaySelected: _selectDayFromWeek,
                          )
                        : _isToday
                        ? _TodayBody(
                            scroll: _scroll,
                            onShift: _shiftDay,
                            onToday: _goToday,
                          )
                        : _StaticDayBody(
                            day: _selectedDay!,
                            onShift: _shiftDay,
                            onToday: _goToday,
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  /// Switch the toggle — and nothing else. The week the Week body shows is
  /// derived in [build] from [_selectedDay], so there is no second cursor to
  /// re-anchor here; that re-anchoring, done once and only when the field was
  /// still null, was the whole of the Day/Week desync.
  void _setView(_ScheduleView view) => setState(() => _view = view);

  void _selectDayFromWeek(DateTime day) {
    final today = _todayKey();
    setState(() {
      _view = _ScheduleView.day;
      _selectedDay = (today != null && day == today) ? null : day;
    });
  }

  /// Move the pager by [delta] calendar days from [from].
  ///
  /// Landing back on TODAY resets the sentinel to null, which is what puts the
  /// view back on the LIVE provider — a static copy of today would silently
  /// stop updating while still looking like today.
  void _shiftDay(DateTime from, int delta) {
    final next = AppointmentTimeFormat.shiftDay(from, delta);
    final today = _todayKey();
    setState(() {
      _selectedDay = (today != null && next == today) ? null : next;
    });
  }

  void _goToday() => setState(() => _selectedDay = null);

  /// TODAY's facility-local day key, once a payload has disclosed it.
  DateTime? _todayKey() => ref.read(appointmentTodayProvider).value?.day;

  static DateTime _mondayOf(DateTime dayKey) =>
      AppointmentTimeFormat.shiftDay(dayKey, -(dayKey.weekday - 1));
}

// ── Header: facility label + Day/Week toggle + the ‹ Today › pager ────────────

class _ScheduleHeader extends ConsumerWidget {
  const _ScheduleHeader({
    required this.target,
    required this.view,
    required this.onViewChanged,
    required this.onPickPractitioner,
  });

  final ScheduleTarget target;
  final _ScheduleView view;
  final ValueChanged<_ScheduleView> onViewChanged;
  final ValueChanged<String?> onPickPractitioner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final context0 = ref.watch(scheduleContextProvider).value;
    // Only a user with no practitioner row of their own is CHOOSING a subject;
    // for a doctor the schedule is simply theirs and a picker would be noise.
    final canPick = context0 != null && context0.selfPractitionerId == null;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        dimens.sm,
        dimens.md,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (target.facilityName != null) ...[
            Row(
              // Start-aligned so the pin stays level with the first line of a
              // facility name that now wraps.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Symbols.location_on,
                  size: 16,
                  color: colors.textSecondary,
                ),
                SizedBox(width: dimens.xs),
                Expanded(
                  // NOT truncated. This is the only line on the Schedule tab
                  // that says WHICH clinic's day is on screen, and there is no
                  // detail surface a tap could reveal it on (`_pick` opens a
                  // PRACTITIONER picker). At ~193dp it clipped at ~27 characters,
                  // so "Shifa International Hospital, Islamabad" — and any two
                  // sites of one group sharing a prefix — became
                  // indistinguishable. It is one header line, and the Column
                  // around it grows, so it wraps.
                  child: Text(
                    target.facilityName!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            // The action gets its OWN line rather than competing with the
            // facility name for the header's width: a `TextButton` carrying the
            // two-word "Change doctor" label is a non-flex sibling, so a Row
            // serves its ~115dp intrinsic width BEFORE the Expanded label is
            // measured. Same move the "Arrived, waiting" strip below already
            // makes, and the founder-approved schedule row (commit f9182ae).
            if (canPick)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => _pick(context, ref),
                  child: Text(l10n.scheduleChangeDoctor),
                ),
              ),
          ],
          SizedBox(height: dimens.sm),
          SegmentedButton<_ScheduleView>(
            segments: [
              ButtonSegment<_ScheduleView>(
                value: _ScheduleView.day,
                icon: const Icon(Symbols.calendar_view_day, size: 18),
                label: Text(l10n.scheduleViewDay),
              ),
              ButtonSegment<_ScheduleView>(
                value: _ScheduleView.week,
                icon: const Icon(Symbols.calendar_view_week, size: 18),
                label: Text(l10n.scheduleViewWeek),
              ),
            ],
            selected: <_ScheduleView>{view},
            showSelectedIcon: false,
            onSelectionChanged: (s) => onViewChanged(s.first),
          ),
        ],
      ),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const _PractitionerPickerSheet(),
    );
    if (chosen != null) onPickPractitioner(chosen);
  }
}

/// The ‹ Today › date pager. Lives inside the scrolling body so the day header
/// and the pager travel together (they answer the same question).
class _DayPager extends StatelessWidget {
  const _DayPager({
    required this.dayKey,
    required this.timezone,
    required this.isToday,
    required this.onShift,
    required this.onToday,
  });

  final DateTime dayKey;
  final String timezone;
  final bool isToday;
  final ValueChanged<int> onShift;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    // The day header is rendered from an INSTANT inside the day, never from the
    // day key itself — formatting an identity token is the classic off-by-one.
    final anchor = AppointmentTimeFormat.dayStartInstant(dayKey, timezone);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: l10n.schedulePreviousDay,
              onPressed: () => onShift(-1),
              icon: const Icon(Symbols.chevron_left),
            ),
            Expanded(
              child: Center(
                child: Text(
                  AppointmentTimeFormat.dayHeader(
                    l10n,
                    anchor,
                    timezone,
                    nowUtc: DateTime.now().toUtc(),
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.scheduleNextDay,
              onPressed: () => onShift(1),
              icon: const Icon(Symbols.chevron_right),
            ),
          ],
        ),
        // "Today" sits on its own line rather than inside the pager Row. Two
        // 48dp chevrons plus this button's M3 64dp minimum width left the date
        // ~164dp, and one tap of › lands on the LONGEST label the formatter
        // produces — "Tomorrow · Wed, 30 Jul 2026", ~230dp — so the header
        // wrapped to two lines at 1.0 scale on a 360dp device. Off the row it
        // keeps the full span between the chevrons.
        if (!isToday)
          TextButton(
            onPressed: onToday,
            style: TextButton.styleFrom(foregroundColor: colors.primary),
            child: Text(l10n.scheduleToday),
          ),
      ],
    );
  }
}

// ── The TODAY body (live) ────────────────────────────────────────────────────

class _TodayBody extends ConsumerWidget {
  const _TodayBody({
    required this.scroll,
    required this.onShift,
    required this.onToday,
  });

  final ScrollController scroll;
  final void Function(DateTime from, int delta) onShift;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final async = ref.watch(appointmentTodayProvider);
    final day = async.value;
    // hasError BEFORE isLoading — Riverpod 3 parks a failure in
    // `AsyncLoading(error: …, retrying)`, so the other order makes the error
    // state unreachable (07-11's measured finding).
    final failed = asyncReadFailed(async);

    if (day == null) {
      if (failed) {
        return _ScheduleError(
          onRetry: () => ref.invalidate(appointmentTodayProvider),
          error: async.error,
        );
      }
      return const _ScheduleSkeleton();
    }

    final reconnecting =
        day.connection == AppointmentTodayConnection.reconnecting;

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () =>
              ref.read(appointmentTodayProvider.notifier).refresh(),
          child: _DayList(
            day: day,
            scroll: scroll,
            live: true,
            onShift: onShift,
            onToday: onToday,
            onChanged: () =>
                ref.read(appointmentTodayProvider.notifier).refresh(),
          ),
        ),
        // The quiet top overlay: reconnect affordance + the buffered-changes
        // pill. Never covers the list interactively.
        PositionedDirectional(
          top: dimens.sm,
          start: dimens.md,
          end: dimens.md,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (reconnecting)
                ReconnectingBanner(label: l10n.scheduleReconnecting),
              if (day.changeCount > 0) ...[
                if (reconnecting) SizedBox(height: dimens.xs),
                NewItemsPill(
                  label: l10n.scheduleChanges(day.changeCount),
                  onTap: () async {
                    await ref
                        .read(appointmentTodayProvider.notifier)
                        .flushChanges();
                    if (scroll.hasClients) {
                      await scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      );
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ── A STATIC (non-today) day — no live affordance at all ─────────────────────

class _StaticDayBody extends ConsumerWidget {
  const _StaticDayBody({
    required this.day,
    required this.onShift,
    required this.onToday,
  });

  final DateTime day;
  final void Function(DateTime from, int delta) onShift;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(providerScheduleDayProvider(day));
    final loaded = async.value;
    final failed = asyncReadFailed(async);

    if (loaded == null) {
      if (failed) {
        return _ScheduleError(
          onRetry: () => ref.invalidate(providerScheduleDayProvider(day)),
          error: async.error,
        );
      }
      return const _ScheduleSkeleton();
    }

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(providerScheduleDayProvider(day)),
      child: _DayList(
        day: loaded,
        live: false,
        onShift: onShift,
        onToday: onToday,
        onChanged: () async => ref.invalidate(providerScheduleDayProvider(day)),
      ),
    );
  }
}

// ── The day list itself (shared by the live and the static day) ──────────────

class _DayList extends ConsumerWidget {
  const _DayList({
    required this.day,
    required this.live,
    required this.onShift,
    required this.onToday,
    required this.onChanged,
    this.scroll,
  });

  final ProviderScheduleDay day;
  final bool live;
  final void Function(DateTime from, int delta) onShift;
  final VoidCallback onToday;
  final Future<void> Function() onChanged;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final anchor = AppointmentTimeFormat.dayStartInstant(day.day, day.timezone);
    final arrived = day.arrivedWaiting;
    final entries = day.entries;

    // D7-01b: is this date CLOSED by an override, rather than merely a weekday
    // with no published hours? The schedule's own reads cannot tell (a closed
    // day resolves to zero windows, exactly like a weekend), so the answer
    // comes from the availability-editor snapshot.
    //
    // Degraded through `.value` — never `requireValue` — for the same reason as
    // the label read below: an exception escaping this build is captured by
    // FlutterError.onError and fails the E2E at teardown even though the screen
    // still matches. Not-yet-loaded and errored both mean "we do not know",
    // which correctly falls back to the pre-existing three-way answer.
    final availability = ref.watch(scheduleAvailabilityProvider).value;
    final override = availability?.overrideOn(CalendarDate.fromParts(day.day));
    final closedByOverride = override?.closed ?? false;
    final closedReason = closedByOverride ? override?.reason : null;

    final empty = day.emptyState(closedByOverride: closedByOverride);

    // DF-114, closed by `…0123`: WHOSE appointment each row is. ONE audited call
    // for the whole day, keyed on the id SET (see schedulePatientLabels) — never
    // one per row. A missing or failed name degrades to the row 07-13 shipped
    // (time · status · markers · purpose) rather than blanking the schedule.
    final labelKey = scheduleLabelKey([
      for (final entry in entries)
        if (entry is ScheduleAppointmentEntry) entry.appointment.id,
      for (final a in arrived) a.id,
    ]);
    final names = labelKey.isEmpty
        ? const <String, String>{}
        : ref.watch(schedulePatientLabelsProvider(labelKey)).value ??
              const <String, String>{};

    return ListView(
      controller: scroll,
      // A short list still has to be able to fire the RefreshIndicator.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        _DayPager(
          dayKey: day.day,
          timezone: day.timezone,
          isToday: live,
          onShift: (delta) => onShift(day.day, delta),
          onToday: onToday,
        ),
        SizedBox(height: dimens.sm),
        ShellStatRow(
          tiles: [
            ShellStatTile(
              label: l10n.scheduleStatBooked,
              value: '${day.bookedCount}',
            ),
            ShellStatTile(
              label: l10n.scheduleStatArrived,
              value: '${day.arrivedCount}',
            ),
            ShellStatTile(
              label: l10n.scheduleStatFree,
              // A failed free-times read must not render as a confident "0
              // free" — an em dash says "we do not know", which is true.
              value: day.slotsLoaded ? '${day.freeSlotCount}' : '—',
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        if (arrived.isNotEmpty) ...[
          _ArrivedWaiting(
            appointments: arrived,
            timezone: day.timezone,
            names: names,
            onChanged: onChanged,
          ),
          SizedBox(height: dimens.md),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                AppointmentTimeFormat.dayHeader(
                  l10n,
                  anchor,
                  day.timezone,
                  nowUtc: DateTime.now().toUtc(),
                ),
                // Same substitution as the "Arrived, waiting" heading below:
                // titleSmall already IS 14/w600, so the literal was restating
                // the theme rather than departing from it.
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (day.hasOverride)
              const AppointmentMarkerChip(
                marker: AppointmentMarker.hoursChanged,
              ),
          ],
        ),
        if (live) ...[SizedBox(height: dimens.xs / 2), _LastUpdated(day: day)],
        SizedBox(height: dimens.sm),
        if (day.hasRowsOutsidePublishedHours) ...[
          // Same root cause as the closed empty below, one branch over: when the
          // day is CLOSED and still carries appointments, say so, rather than
          // the generic "outside published hours" that also covers an
          // unpublished weekday. Closing a day never cancels what is already
          // booked (D7-01b), which is exactly why this row can be non-empty.
          _Notice(
            text: closedByOverride
                ? l10n.scheduleRowsOnClosedDayNotice
                : l10n.scheduleRowsOutsideHoursNotice,
          ),
          SizedBox(height: dimens.sm),
        ],
        if (!day.slotsLoaded) ...[
          _Notice(text: l10n.scheduleFreeWindowsUnavailable),
          SizedBox(height: dimens.sm),
        ],
        if (empty != null)
          _DayEmpty(
            empty: empty,
            anchor: anchor,
            timezone: day.timezone,
            closedReason: closedReason,
            canEditAvailability: availability?.canEdit ?? false,
          )
        else
          for (final entry in entries)
            switch (entry) {
              ScheduleAppointmentEntry(:final appointment) =>
                AppointmentActionRow(
                  // KEYED BY APPOINTMENT ID — a safety requirement, not tidiness.
                  //
                  // This row is STATEFUL (the expand caret) and the panel it
                  // opens holds LifecycleActions' own busy state. This is the
                  // REALTIME today list, so `appointmentTodayProvider` inserts
                  // and reorders entries under it. Without a key Flutter
                  // matches elements BY POSITION, so an already-open panel can
                  // be re-bound to a different appointment — offering Mark
                  // arrived, Mark no-show or Cancel for the WRONG patient,
                  // while the cancel confirmation names only a TIME and would
                  // not give the mistake away. Found by a code review.
                  key: ValueKey(appointment.id),
                  appointment: appointment,
                  timezone: day.timezone,
                  patientName: names[appointment.id],
                  onChanged: onChanged,
                ),
              // DF-116 CLOSED by 07-14: the free-window row is now tappable and
              // opens STAFF booking pre-filled with this practitioner, this
              // facility and this exact window. 07-13 shipped it as an honest
              // non-tappable row because the route did not exist yet; it does
              // now, so the affordance the UI-SPEC specifies is real rather
              // than a redirect into the PATIENT's own booking journey.
              ScheduleFreeEntry() => _FreeWindowRow(
                entry: entry,
                timezone: day.timezone,
                onTap: () {
                  final target = ref.read(scheduleTargetProvider).value;
                  if (target == null) return;
                  context.push(
                    RouteNames.clinicianAppointmentBookPath(
                      practitionerId: target.practitionerId,
                      organizationId: target.organizationId,
                      start: entry.start,
                      end: entry.end,
                    ),
                  );
                },
              ),
            },
        SizedBox(height: dimens.xl),
        // The honesty line the free-times list carries everywhere else: this
        // grid is advisory, the EXCLUDE constraint is the authority.
        Text(
          l10n.scheduleAdvisoryNote,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// The pinned "Arrived, waiting" strip.
///
/// **A plain `surface` card + a `labAbnormal` 1px border + the shared
/// `StatusPill`** — deliberately NOT the `_NeedsAttention` 0.14-wash form the
/// UI-SPEC names, because D6-45 measured a status pill on that wash at 4.19,
/// below the AA 4.5 floor, and this strip carries an `Arrived` pill. The
/// UI-SPEC contradicts itself on this point; the measurement wins
/// (07-DESIGN-GATE finding 3).
class _ArrivedWaiting extends StatelessWidget {
  const _ArrivedWaiting({
    required this.appointments,
    required this.timezone,
    required this.names,
    required this.onChanged,
  });

  final List<Appointment> appointments;
  final String timezone;

  /// Appointment id → patient display name (DF-114). A missing key is the
  /// normal "not disclosed / not loaded" state, not an error.
  final Map<String, String> names;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.labAbnormal),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.how_to_reg, size: 18, color: colors.labAbnormal),
              SizedBox(width: dimens.xs),
              Text(
                l10n.scheduleArrivedWaiting,
                // titleSmall IS Figtree 14/w600 — the same thing this was
                // hand-rolling, but on the locked scale. 13 is not a size the
                // scale defines (DESIGN-SYSTEM §3) and sat below the 14 floor
                // named for dense clinical body.
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
          SizedBox(height: dimens.sm),
          for (var i = 0; i < appointments.length; i++) ...[
            if (i > 0) Divider(height: dimens.md, color: colors.border),
            Row(
              children: [
                SizedBox(
                  width: 76,
                  child: Text(
                    appointments[i].startTime == null
                        ? ''
                        : AppointmentTimeFormat.time(
                            appointments[i].startTime!,
                            timezone,
                          ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // WHO is waiting. Rendered ABOVE the chip because a
                      // clinician walking out to the waiting room is looking for
                      // a person, not a status.
                      if (names[appointments[i].id] != null) ...[
                        // NOT truncated. The strip's whole job is to tell a
                        // clinician WHO is waiting, so an ellipsised name is the
                        // one thing it must never render (07-16 measured it as
                        // `Dev Pa…` on-device).
                        Text(
                          names[appointments[i].id]!,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: dimens.xs / 2),
                      ],
                      // Tags bottom-right, matching [AppointmentActionRow] — the strip
                      // and the day list show the same appointment and must not
                      // present it two different ways.
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: AppointmentStatusChip(
                          status: appointments[i].status,
                          marker: appointments[i].isOverbook
                              ? AppointmentMarker.overbooked
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // The action gets its OWN full-width line rather than competing
            // with the name for the row's width. This strip is the one place
            // the UI-SPEC does put an action inline, so it keeps it — it just
            // stops starving the content to do so.
            SizedBox(height: dimens.xs),
            LifecycleActions(
              appointment: appointments[i],
              onChanged: onChanged,
            ),
          ],
        ],
      ),
    );
  }
}

/// A contiguous run of free windows, collapsed to ONE dim row.
///
/// Dimmed with the `textSecondary` TOKEN, never `opacity` (07-DESIGN-GATE
/// finding 2).
///
/// **DF-116 closed (07-14).** It is now TAPPABLE and opens staff booking
/// pre-filled with this practitioner, this facility and this window — the
/// affordance the UI-SPEC specifies. 07-13 shipped it as a non-tappable
/// informational row because `RouteNames.clinicianAppointmentBook` did not
/// exist yet, and an `InkWell` that goes nowhere is worse than an honest row.
///
/// The whole row is one ≥48dp target (QUAL-01) and carries a `button` semantic
/// so a screen-reader user hears that it does something.
class _FreeWindowRow extends StatelessWidget {
  const _FreeWindowRow({
    required this.entry,
    required this.timezone,
    required this.onTap,
  });

  final ScheduleFreeEntry entry;
  final String timezone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final range = AppointmentTimeFormat.range(
      l10n,
      entry.start,
      entry.end,
      timezone,
    );

    return Semantics(
      label: l10n.scheduleFreeWindow(range),
      hint: l10n.scheduleFreeWindowTapHint,
      button: true,
      child: Padding(
        padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusSm),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: AlignmentDirectional.centerStart,
            padding: EdgeInsetsDirectional.only(
              start: dimens.sm + dimens.xs,
              end: dimens.sm + dimens.xs,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 76 - (dimens.sm + dimens.xs),
                  child: Text(
                    AppointmentTimeFormat.time(entry.start, timezone),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    l10n.scheduleFreeWindow(range),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Icon(
                  Symbols.chevron_right,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── The WEEK toggle — a 7-row summary LIST, never a grid ─────────────────────

class _WeekBody extends ConsumerWidget {
  const _WeekBody({required this.weekStart, required this.onDaySelected});

  final DateTime? weekStart;
  final ValueChanged<DateTime> onDaySelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dimens = context.wumiDimens;
    final start = weekStart;
    if (start == null) return const _ScheduleSkeleton();

    final async = ref.watch(providerScheduleWeekProvider(start));
    final rows = async.value;
    final failed = asyncReadFailed(async);

    if (rows == null) {
      if (failed) {
        return _ScheduleError(
          onRetry: () => ref.invalidate(providerScheduleWeekProvider(start)),
          error: async.error,
        );
      }
      return const _ScheduleSkeleton();
    }

    return RefreshIndicator(
      onRefresh: () async =>
          ref.invalidate(providerScheduleWeekProvider(start)),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsetsDirectional.all(dimens.md),
        children: [
          for (final row in rows)
            _WeekRow(summary: row, onTap: () => onDaySelected(row.day)),
        ],
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.summary, required this.onTap});

  final ScheduleDaySummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Card(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppointmentTimeFormat.weekdayDate(
                        summary.anchor,
                        summary.timezone,
                      ),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // The counts and the hours-state are TWO independent facts,
                    // not three exclusive branches. The old ternary chain made
                    // them exclusive, so a date CLOSED by an override rendered
                    // the single word "Closed" over however many patients were
                    // still standing on it — and closing a date never cancels
                    // what is already booked (D7-01b), so that is a real and
                    // routine state, not a corner. The counts were correct all
                    // along (`provider_schedule_provider.dart:172-175`); only
                    // the render suppressed them. See
                    // `ScheduleDaySummary.showsCounts`.
                    //
                    // Counts first, then the state word: the same order the day
                    // list uses (stat tiles at :640, then the closure notice at
                    // :692), so the two surfaces do not disagree about which
                    // fact leads. At least one of the two always renders —
                    // `hasPublishedHours` implies `showsCounts`.
                    if (summary.showsCounts) ...[
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        l10n.scheduleWeekRowSummary(
                          summary.bookedCount,
                          summary.arrivedCount,
                          summary.freeSlotCount,
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    if (!summary.hasPublishedHours) ...[
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        // The distinction the day view's four empties make: a
                        // day CLOSED on purpose is already correct and only
                        // needs to say so, while a day that never had hours
                        // invites publishing them.
                        summary.closedByOverride
                            ? l10n.scheduleWeekRowClosed
                            : l10n.scheduleWeekRowNoHours,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Symbols.chevron_right, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

// ── States ───────────────────────────────────────────────────────────────────

/// The four distinct day empties (M-007).
class _DayEmpty extends StatelessWidget {
  const _DayEmpty({
    required this.empty,
    required this.anchor,
    required this.timezone,
    this.closedReason,
    this.canEditAvailability = false,
  });

  final ScheduleDayEmpty empty;
  final DateTime anchor;
  final String timezone;

  /// May the acting user edit the times of the practitioner on screen
  /// (`authz.can_edit_availability`)? Gates the UI-SPEC's "Manage availability"
  /// CTA — "shown only when the acting user may edit" (:835). Defaults FALSE so
  /// an unresolved snapshot hides the affordance rather than offering a doctor
  /// a button the server would refuse.
  final bool canEditAvailability;

  /// The reason recorded on the closing override ("Eid holiday"), when the
  /// practitioner gave one. Null is the ordinary case and gets the plain copy —
  /// it is never filled with a guess, because inventing a reason would put
  /// words in the practitioner's mouth on their own schedule.
  final String? closedReason;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final day = AppointmentTimeFormat.weekdayDate(anchor, timezone);

    final (icon, title, body) = switch (empty) {
      ScheduleDayEmpty.noAppointments => (
        Symbols.event_available,
        l10n.scheduleEmptyNoAppointmentsTitle(day),
        l10n.scheduleEmptyNoAppointmentsBody,
      ),
      ScheduleDayEmpty.noHours => (
        Symbols.event_busy,
        l10n.scheduleEmptyNoHoursTitle(day),
        l10n.scheduleEmptyNoHoursBody,
      ),
      // A deliberately closed date is already CORRECT — it needs stating, not
      // fixing, so its glyph reads as "blocked on purpose" rather than as the
      // unconfigured `event_busy` beside it, and its body offers the reason
      // instead of inviting the practitioner to publish hours.
      ScheduleDayEmpty.closedByOverride => (
        Symbols.do_not_disturb_on,
        l10n.scheduleEmptyClosedTitle(day),
        closedReason == null
            ? l10n.scheduleEmptyClosedBody
            : l10n.scheduleEmptyClosedBodyWithReason(closedReason!),
      ),
    };

    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xl),
      child: Column(
        children: [
          Icon(icon, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          Text(
            body,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          // UI-SPEC surface 10, the no-hours empty (:835): "You haven't
          // published any hours yet." + "Manage availability" (shown only when
          // the acting user may edit). Deliberately NOT on the other two
          // empties: `noAppointments` already has hours published and needs no
          // fixing, and a day `closedByOverride` is already CORRECT — offering
          // to edit hours there would read as "this is misconfigured" about a
          // holiday the practitioner set on purpose.
          if (empty == ScheduleDayEmpty.noHours && canEditAvailability) ...[
            SizedBox(height: dimens.md),
            Center(
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    context.push(RouteNames.clinicianManageAvailabilityPath()),
                icon: const Icon(Symbols.edit_calendar),
                label: Text(l10n.availabilityTitle),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Couldn't load the schedule. Showing the last-loaded day." + Retry.
class _ScheduleError extends StatelessWidget {
  const _ScheduleError({required this.onRetry, this.error});

  /// The failure that produced this state, so an OFFLINE read says what still
  /// works ("you can see today's schedule") instead of the generic body —
  /// 07-UI-SPEC Copywriting Contract, surface 10.
  final Object? error;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          l10n.scheduleErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          isOfflineFailure(error)
              ? l10n.scheduleOfflineBanner
              : l10n.scheduleErrorBody,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.appointmentsRetry),
          ),
        ),
      ],
    );
  }
}

/// The load skeleton, in the real layout's shape (UX-PATTERNS P2).
class _ScheduleSkeleton extends StatelessWidget {
  const _ScheduleSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    Widget bar(double h) => Container(
      height: h,
      width: double.infinity,
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
    );
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        bar(44),
        SizedBox(height: dimens.sm),
        Row(
          children: [
            Expanded(child: bar(64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(64)),
          ],
        ),
        SizedBox(height: dimens.md),
        bar(60),
        bar(60),
        bar(60),
        bar(60),
        bar(60),
      ],
    );
  }
}

/// No practitioner and/or no facility could be resolved — a real state, not an
/// error.
class _ScheduleTargetMissing extends ConsumerWidget {
  const _ScheduleTargetMissing({required this.onPick});

  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final scheduleContext = ref.watch(scheduleContextProvider).value;

    // No facility membership at all — nothing a picker could fix.
    if (scheduleContext != null && !scheduleContext.hasFacility) {
      return _Message(
        icon: Symbols.domain_disabled,
        title: l10n.scheduleNoFacilityTitle,
        body: l10n.scheduleNoFacilityBody,
      );
    }

    final practitioners = ref.watch(facilityPractitionersProvider).value;
    if (practitioners == null) return const _ScheduleSkeleton();
    if (practitioners.isEmpty) {
      return _Message(
        icon: Symbols.person_search,
        title: l10n.scheduleNoPractitionersTitle,
        body: l10n.scheduleNoPractitionersBody,
      );
    }

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Text(
          l10n.schedulePickPractitionerTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.xs),
        Text(
          l10n.schedulePickPractitionerBody,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.md),
        for (final p in practitioners)
          _PractitionerRow(
            practitioner: p,
            onTap: () => onPick(p.practitionerId),
          ),
      ],
    );
  }
}

class _PractitionerPickerSheet extends ConsumerWidget {
  const _PractitionerPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final practitioners = ref.watch(facilityPractitionersProvider).value;

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          dimens.md,
          0,
          dimens.md,
          dimens.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.schedulePickPractitionerTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            if (practitioners == null)
              const Center(child: CircularProgressIndicator())
            else
              for (final p in practitioners)
                _PractitionerRow(
                  practitioner: p,
                  onTap: () => Navigator.of(context).pop(p.practitionerId),
                ),
          ],
        ),
      ),
    );
  }
}

class _PractitionerRow extends StatelessWidget {
  const _PractitionerRow({required this.practitioner, required this.onTap});

  final ProviderResult practitioner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final specialties = practitioner.specialtyLine;

    return Card(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      practitioner.label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (specialties != null)
                      Text(
                        specialties,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Symbols.chevron_right, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(icon, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          body,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// A quiet inline notice on `surface` — never a tinted wash carrying a pill.
class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Icon(Symbols.info, size: 16, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Last updated 9:41 AM" — shown only when the last successful reconcile is
/// older than 2× the heartbeat. A fake-live view is worse than a stale one that
/// admits it (UI-SPEC § Realtime).
class _LastUpdated extends StatelessWidget {
  const _LastUpdated({required this.day});

  final ProviderScheduleDay day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final now = DateTime.now().toUtc();
    if (!day.isStale(now)) return const SizedBox.shrink();
    return Text(
      l10n.scheduleLastUpdated(
        AppointmentTimeFormat.time(day.fetchedAt, day.timezone),
      ),
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
    );
  }
}

// The "Reconnecting…" banner and the buffered-changes pill: now the shared
// `ReconnectingBanner` / `NewItemsPill` (core/widgets/reconnecting_banner.dart,
// core/widgets/inbox_kit.dart). Both were body-identical to the Phase-5/6 inbox
// kit's copies — and the pill's private name here was `_ChangesPill`, so no
// name-based sweep could ever have paired it with `_NewOrdersPill` /
// `_NewScriptsPill`. The reduced-motion decision it used to make locally now
// lives in the one widget, which is what stops the three drifting apart again.
