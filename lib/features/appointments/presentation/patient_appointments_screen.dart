import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/notifications/notification_service.dart'
    show ReminderPermission;
import '../../../core/prefs/wumi_prefs.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../data/appointment_offline.dart';
import '../domain/appointment.dart';
import '../domain/appointment_status.dart';
import '../domain/appointment_time_format.dart';
import '../domain/provider_search.dart';
import '../providers/available_slots_provider.dart' show bookingSubjectsProvider;
import '../../patient/presentation/widgets/complete_profile_prompt.dart';
import '../providers/patient_appointments_provider.dart';

/// The patient Appointments tab — UI-SPEC surface 1, D7-29.
///
/// Composition (the founder-approved shape, 07-DESIGN-GATE): filter rail
/// (Upcoming default) → a pinned **Happening now** strip when an appointment's
/// window contains the current instant → date-grouped rows → the one primary
/// "Book appointment" CTA.
///
/// Treatment **B · Warm Depth**, CALM density (`lg` section rhythm,
/// `bodyLarge` body). Deliberately **no Glass-Sky hero**: DESIGN-SYSTEM §1.3
/// reserves C for genuine hero moments and this is a list the patient reopens
/// constantly.
///
/// ## Two binding gate findings are implemented here, not just cited
///
/// * **Never `opacity` to de-emphasise** — the muted text on this screen is
///   `textSecondary`, which is AA-guarded by
///   `test/core/theme/text_secondary_contrast_test.dart`. Opacity multiplies
///   against whatever is behind it and drifts per surface.
/// * **An advisory strip is a plain `surface` card + a status-coloured 1px
///   border + the shared `StatusPill`** — never a washed banner. D6-45 measured
///   a status pill on a 0.14 wash at **4.19, which FAILS AA**, and the
///   Happening-now strip carries a pill.
class PatientAppointmentsScreen extends ConsumerStatefulWidget {
  const PatientAppointmentsScreen({super.key});

  @override
  ConsumerState<PatientAppointmentsScreen> createState() =>
      _PatientAppointmentsScreenState();
}

class _PatientAppointmentsScreenState
    extends ConsumerState<PatientAppointmentsScreen> {
  /// Which rail is showing. Pure view state with no server meaning, so it lives
  /// in the widget rather than becoming a provider nobody else reads. The rail
  /// RULES (what counts as upcoming/past/cancelled) live in the domain
  /// [PatientAppointmentsView], where they are unit-testable.
  PatientAppointmentFilter _filter = PatientAppointmentFilter.upcoming;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final async = ref.watch(patientAppointmentsProvider);
    final rows = async.value;
    // hasError is asked BEFORE isLoading on purpose — see [asyncReadFailed]:
    // Riverpod 3 parks a failed provider in `AsyncLoading(error: …, retrying)`,
    // so branching on isLoading first renders the skeleton forever and the
    // error state becomes unreachable.
    final failed = asyncReadFailed(async);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appointmentsTitle)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FilterRail(
              selected: _filter,
              // Disabled only while there is genuinely nothing to filter, so a
              // tap during a cold load cannot select a rail with no data.
              enabled: rows != null,
              onSelected: (f) => setState(() => _filter = f),
            ),
            Expanded(child: _body(rows, failed, async.error)),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                dimens.md,
                dimens.sm,
                dimens.md,
                dimens.md,
              ),
              child: SizedBox(
                // 52dp — the themed primary-CTA contract (UI-SPEC Spacing).
                height: 52,
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push(RouteNames.patientAppointmentBook),
                  icon: const Icon(Symbols.calendar_add_on),
                  label: Text(l10n.appointmentsBookCta),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Three body states, in the order that keeps each of them REACHABLE.
  ///
  /// * a failed read with nothing to show → the error state + Retry;
  /// * any list (even one whose latest re-read failed) → the list;
  /// * otherwise → the cold-load skeleton.
  Widget _body(List<Appointment>? rows, bool failed, Object? error) {
    if (rows == null) {
      return failed
          // A cold retry re-runs build(), which is what puts the skeleton back
          // and makes the retry visible.
          ? _AppointmentsError(
              onRetry: () => ref.invalidate(patientAppointmentsProvider),
              error: error,
            )
          : const _AppointmentsSkeleton();
    }
    return _AppointmentsBody(
      view: PatientAppointmentsView(
        appointments: rows,
        nowUtc: DateTime.now().toUtc(),
      ),
      filter: _filter,
      onRefresh: _refresh,
    );
  }

  /// Pull-to-refresh. A failure KEEPS the list and says so — the UI-SPEC's
  /// "Showing the last-loaded list." case — rather than blanking a list the
  /// patient can still read or, worse, failing silently.
  Future<void> _refresh() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(patientAppointmentsProvider.notifier).refresh();
    if (ok || !mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.appointmentsRefreshFailed),
          action: SnackBarAction(
            label: l10n.appointmentsRetry,
            onPressed: () => ref.invalidate(patientAppointmentsProvider),
          ),
        ),
      );
  }
}

/// Upcoming · Past · Cancelled. Every chip is ≥48dp.
class _FilterRail extends StatelessWidget {
  const _FilterRail({
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final PatientAppointmentFilter selected;
  final bool enabled;
  final ValueChanged<PatientAppointmentFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    String label(PatientAppointmentFilter f) => switch (f) {
          PatientAppointmentFilter.upcoming => l10n.appointmentsFilterUpcoming,
          PatientAppointmentFilter.past => l10n.appointmentsFilterPast,
          PatientAppointmentFilter.cancelled => l10n.appointmentsFilterCancelled,
        };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      child: Row(
        children: [
          for (final f in PatientAppointmentFilter.values) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ChoiceChip(
                label: Text(label(f)),
                selected: f == selected,
                onSelected: enabled ? (_) => onSelected(f) : null,
              ),
            ),
            SizedBox(width: dimens.sm),
          ],
        ],
      ),
    );
  }
}

/// The populated / empty body for the selected rail.
class _AppointmentsBody extends ConsumerWidget {
  const _AppointmentsBody({
    required this.view,
    required this.filter,
    required this.onRefresh,
  });

  final PatientAppointmentsView view;
  final PatientAppointmentFilter filter;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dimens = context.wumiDimens;
    // A separate read with its own failure mode — a label read that fails leaves
    // the rows exactly as 07-11 shipped them rather than blanking a list the
    // patient can still use (DF-111).
    final labels =
        ref.watch(patientAppointmentLabelsProvider).value ??
            const <String, AppointmentLabel>{};

    // WHOSE appointment each row is, when the caller is a PROXY (D7-08).
    //
    // This is DF-114 in mirror image. `…0123` added a fourth proxy branch to
    // `p_appointments_select` and `listMine()` deliberately carries no
    // `patient_id` filter, so a guardian's Upcoming rail interleaves their own
    // appointments with each dependent's — previously rendered identically, with
    // nothing on the row saying which was which. The UI-SPEC's surface-1 row
    // reads `… status chip · "For {name}" when proxied`, and
    // `AppointmentMarker.forDependent` was fully implemented in
    // `AppointmentMarkerChip` but passed by NO caller.
    //
    // No new read is needed: `api_list_booking_subjects` already gives
    // patientId → label for exactly the people this caller may book for, and it
    // is already watched by the booking flow. Self is EXCLUDED, so the marker
    // appears only where it carries information — a patient with no dependents
    // sees no change at all.
    final dependentNames = <String, String?>{
      for (final s in ref.watch(bookingSubjectsProvider).value ??
          const <BookingSubject>[])
        if (!s.isSelf) s.patientId: s.label,
    };

    final groups = view.groupedFor(filter);
    // The strip is pinned ABOVE the rails, so a live appointment is never hidden
    // by whichever filter the patient last used (D7-29: "current" is a strip,
    // not a fourth filter).
    final live = view.happeningNow;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: EdgeInsetsDirectional.only(
          start: dimens.md,
          end: dimens.md,
          bottom: dimens.lg,
        ),
        children: [
          // UI-SPEC surface 1 + §16: a blocked permission is NOT silent — the
          // ladder lives on reminder preferences, and this tab carries a
          // one-time hint so a patient who never opens that screen still learns
          // that no reminder is coming.
          //
          // Gated on `blocked` ONLY, which is what both spec lines say ("a
          // reminders-blocked … hint"; "A refused or blocked permission").
          // `notRequested` is neither refused nor blocked and is already served
          // by the ladder's own "Allow notifications" rung, so showing it here
          // too would nag a patient who has simply not visited that screen yet.
          //
          // One-time: `CompleteProfilePrompt` persists its own dismissal, and
          // it owns its trailing gap, so a dismissed hint leaves no stray space.
          if (ref.watch(reminderPermissionProvider).value ==
              ReminderPermission.blocked)
            CompleteProfilePrompt(
              title: AppLocalizations.of(context)!.appointmentsRemindersOffTitle,
              body: AppLocalizations.of(context)!.appointmentsRemindersOffBody,
              dismissKey: WumiPrefs.kRemindersOffHintDismissed,
              onTap: () => context.push(RouteNames.patientReminderPreferences),
            ),
          if (live != null) ...[
            _HappeningNowStrip(appointment: live),
            SizedBox(height: dimens.lg),
          ],
          if (groups.isEmpty)
            _RailEmpty(filter: filter)
          else
            for (final group in groups) ...[
              _DayHeader(group: group, nowUtc: view.nowUtc),
              SizedBox(height: dimens.sm),
              for (final appointment in group.appointments) ...[
                _AppointmentRow(
                  appointment: appointment,
                  movedToId: view.movedToIdFor(appointment),
                  label: labels[appointment.id],
                  // Present ONLY for a proxied row (see `dependentNames`), so
                  // the row can distinguish "booked for a dependent whose name
                  // I know" from "my own". The VALUE may still be null — a
                  // dependent whose patient record carries no name renders the
                  // generic "For a dependent", which is true, rather than a
                  // broken "For " fragment.
                  isForDependent:
                      dependentNames.containsKey(appointment.patientId),
                  dependentName: dependentNames[appointment.patientId],
                ),
                SizedBox(height: dimens.sm),
              ],
              SizedBox(height: dimens.md),
            ],
        ],
      ),
    );
  }
}

/// The pinned "Happening now" strip.
///
/// **D6-45 form** — a plain `surface` card + a `labAbnormal` 1px border + the
/// shared [StatusPill] via [AppointmentStatusChip]. NOT a washed banner: a status
/// pill on a 0.14 wash measures 4.19 and fails AA.
class _HappeningNowStrip extends StatelessWidget {
  const _HappeningNowStrip({required this.appointment});

  final Appointment appointment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final start = appointment.startTime;

    return Card(
      margin: EdgeInsetsDirectional.only(top: dimens.md),
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.labAbnormal),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: () => context.push(
          RouteNames.patientAppointmentDetailPath(appointment.id),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Symbols.pace, size: 20, color: colors.labAbnormal),
                  SizedBox(width: dimens.sm),
                  Expanded(
                    child: Text(
                      l10n.appointmentsHappeningNow,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  AppointmentStatusChip(status: appointment.status),
                ],
              ),
              SizedBox(height: dimens.sm),
              if (start != null)
                Text(
                  AppointmentTimeFormat.rangeWithZone(
                    l10n,
                    start,
                    appointment.endTime,
                    appointment.timezone,
                  ),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              if (appointment.description != null) ...[
                SizedBox(height: dimens.xs),
                Text(
                  appointment.description!,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: colors.textSecondary),
                ),
              ],
              SizedBox(height: dimens.sm),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => context.push(
                    RouteNames.patientAppointmentDetailPath(appointment.id),
                  ),
                  child: Text(l10n.appointmentsHappeningNowOpen),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `Today · Mon, 27 Jul 2026` — rendered from a row's own instant + zone, never
/// by formatting the group key (which is a calendar identity token, not a time).
class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.group, required this.nowUtc});

  final AppointmentDayGroup group;
  final DateTime nowUtc;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final first = group.appointments.first;
    final start = first.startTime;

    final label = start == null
        ? l10n.appointmentsNoTimeGroup
        : AppointmentTimeFormat.dayHeader(
            l10n,
            start,
            first.timezone,
            nowUtc: nowUtc,
          );

    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.md),
      child: Text(label, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// One appointment row.
///
/// The primary line is the TIME RANGE in the appointment's own zone (with the
/// cross-zone suffix when the phone would read differently), because that is the
/// most identifying fact the patient's read path actually discloses — see
/// [Appointment]'s doc for why there is no practitioner or clinic name here yet
/// (DF-111).
class _AppointmentRow extends StatelessWidget {
  const _AppointmentRow({
    required this.appointment,
    this.movedToId,
    this.label,
    this.isForDependent = false,
    this.dependentName,
  });

  final Appointment appointment;

  /// Whether this row belongs to someone the caller books FOR, rather than to
  /// the caller (D7-08). Kept separate from [dependentName] because "proxied
  /// but unnamed" and "not proxied" are different facts and must not collapse:
  /// a null name still gets the generic marker.
  final bool isForDependent;

  /// The dependent's display name, or null when their patient record carries
  /// none — never a fabricated one (ENGINEERING.md §2.1).
  final String? dependentName;

  /// The id this appointment was MOVED TO, when the list contains it — turns the
  /// row into a linked pair rather than an orphaned cancellation.
  final String? movedToId;

  /// WHO and WHERE (DF-111 / `…0122`), or null when the label read has not
  /// answered — which is a normal state, not a failure.
  final AppointmentLabel? label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final start = appointment.startTime;

    final when = start == null
        ? l10n.appointmentsWaitlistNoTime
        : AppointmentTimeFormat.rangeWithZone(
            l10n,
            start,
            appointment.endTime,
            appointment.timezone,
          );

    final subtitle = <String>[
      // DF-111, closed by `…0122`: WHO and WHERE, when the label read returned
      // them. A row whose label is missing renders exactly as 07-11 shipped it —
      // still true, just less specific — rather than a blank or a fabrication.
      if (label != null && !label!.isEmpty)
        <String>[
          if (label!.practitionerLabel != null) label!.practitionerLabel!,
          if (label!.practitionerSpecialty != null) label!.practitionerSpecialty!,
          if (label!.facilityLabel != null) label!.facilityLabel!,
        ].join(' · '),
      if (appointment.description != null) appointment.description!,
      if (start == null && appointment.desiredDate != null)
        l10n.appointmentsWaitlistFor(
          AppointmentTimeFormat.calendarDate(appointment.desiredDate!),
        ),
    ];

    return Semantics(
      button: true,
      label: l10n.appointmentsRowSemantic(when, _statusLabel(l10n)),
      child: Card(
        margin: EdgeInsetsDirectional.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          side: BorderSide(color: colors.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          onTap: () => context.push(
            RouteNames.patientAppointmentDetailPath(appointment.id),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        when,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    SizedBox(width: dimens.sm),
                    Icon(
                      Symbols.chevron_right,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
                for (final line in subtitle) ...[
                  SizedBox(height: dimens.xs),
                  Text(
                    line,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: colors.textSecondary),
                  ),
                ],
                SizedBox(height: dimens.sm),
                Wrap(
                  spacing: dimens.xs,
                  runSpacing: dimens.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppointmentStatusChip(
                      status: appointment.status,
                      // The overbook MARKER renders beside the status; the
                      // recorded overbook REASON never does on a patient
                      // surface (T-07-33) — it is not even fetched here.
                      marker: appointment.isOverbook
                          ? AppointmentMarker.overbooked
                          : null,
                    ),
                    if (movedToId != null)
                      // Generic label, deliberately: the replacement's time is
                      // only known when the list carries it, and a half-built
                      // "Moved to " fragment would be worse than the true
                      // generic. The detail resolves the exact time.
                      const AppointmentMarkerChip(
                        marker: AppointmentMarker.movedTo,
                      ),
                    if (appointment.previousAppointmentId != null)
                      const AppointmentMarkerChip(
                        marker: AppointmentMarker.movedFrom,
                      ),
                    // "For {name}" — the D7-08 proxy marker the UI-SPEC's
                    // surface-1 row specifies. Renders in the INLINE register
                    // (accentSoft behind the ICON only, text on `surface`),
                    // which is the AA-clean form: textSecondary ON accentSoft
                    // measures 4.25-4.40 in light across the three themes and
                    // is below the 4.5 floor.
                    if (isForDependent)
                      AppointmentMarkerChip(
                        marker: AppointmentMarker.forDependent,
                        value: dependentName,
                      ),
                  ],
                ),
                // "Book again" on a terminal row — the UI-SPEC's surface-1
                // *Partial* state ("a cancelled row showing Book again").
                //
                // On its OWN full-width line, never inline beside the content.
                // An action placed in the row's header Row would be a non-flex
                // sibling of the `Expanded` time column and would take its
                // intrinsic width first — the exact starvation this pass exists
                // to remove. Here it costs the content nothing.
                //
                // Rebooking is the Cancelled rail's whole purpose, so without
                // this the rail's only payoff cost an extra navigation through
                // the detail (where `appointmentsBookAgain` was the single
                // existing call site).
                if (appointment.isCancelled) ...[
                  SizedBox(height: dimens.xs),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () =>
                          context.push(RouteNames.patientAppointmentBook),
                      icon: const Icon(Symbols.calendar_add_on, size: 18),
                      label: Text(l10n.appointmentsBookAgain),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _statusLabel(AppLocalizations l10n) => switch (appointment.status) {
        AppointmentStatus.booked => l10n.appointmentStatusBooked,
        AppointmentStatus.arrived => l10n.appointmentStatusArrived,
        AppointmentStatus.fulfilled => l10n.appointmentStatusFulfilled,
        AppointmentStatus.cancelled => l10n.appointmentStatusCancelled,
        AppointmentStatus.noshow => l10n.appointmentStatusNoshow,
        AppointmentStatus.pending => l10n.appointmentStatusPending,
        AppointmentStatus.waitlist => l10n.appointmentStatusWaitlist,
      };
}

/// THREE DISTINCT empties — one per rail (M-007). A single shared "nothing here"
/// would make two of the three states unverifiable and tell the patient nothing
/// about what to do next.
class _RailEmpty extends StatelessWidget {
  const _RailEmpty({required this.filter});

  final PatientAppointmentFilter filter;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final (icon, title, body) = switch (filter) {
      PatientAppointmentFilter.upcoming => (
          Symbols.event_upcoming,
          l10n.appointmentsEmptyUpcomingTitle,
          l10n.appointmentsEmptyUpcomingBody,
        ),
      PatientAppointmentFilter.past => (
          Symbols.history,
          l10n.appointmentsEmptyPast,
          null,
        ),
      PatientAppointmentFilter.cancelled => (
          Symbols.event_busy,
          l10n.appointmentsEmptyCancelled,
          null,
        ),
    };

    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xl),
      child: Column(
        children: [
          Icon(icon, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          if (body != null) ...[
            SizedBox(height: dimens.sm),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// The COLD-load error state — what failed + what to do + Retry (UX-PATTERNS
/// P2). Reached only when there is no list at all; a failed re-read over an
/// existing list keeps the list and says so in a snackbar instead.
class _AppointmentsError extends StatelessWidget {
  const _AppointmentsError({required this.onRetry, this.error});

  final VoidCallback onRetry;

  /// The failure that produced this state, so an OFFLINE read can say what
  /// still works instead of the generic "check your connection and Retry"
  /// (07-UI-SPEC Copywriting Contract, surface 1). Nullable because the state
  /// is also reachable without one.
  final Object? error;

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
          l10n.appointmentsErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          isOfflineFailure(error)
              ? l10n.appointmentsOfflineBanner
              : l10n.appointmentsErrorBody,
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textSecondary),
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

/// The load skeleton — the REAL layout's shape (a day header + rows), not a
/// spinner (UX-PATTERNS P2).
class _AppointmentsSkeleton extends StatelessWidget {
  const _AppointmentsSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    Widget bar(double height, {double widthFactor = 1}) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: widthFactor,
            child: Container(
              height: height,
              margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
            ),
          ),
        );

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        bar(16, widthFactor: 0.45),
        SizedBox(height: dimens.sm),
        bar(84),
        bar(84),
        SizedBox(height: dimens.md),
        bar(16, widthFactor: 0.35),
        SizedBox(height: dimens.sm),
        bar(84),
      ],
    );
  }
}
