import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/clinical_form_scaffold.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/presentation/widgets/role_label.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../data/availability_repository.dart';
import '../domain/availability_template.dart';
import '../providers/appointment_today_provider.dart';
import '../providers/available_slots_provider.dart';
import '../providers/manage_availability_provider.dart';
import '../providers/patient_appointments_provider.dart';
import '../providers/provider_schedule_provider.dart';
import 'widgets/advisory_notice_card.dart';
import 'widgets/appointment_confirm_sheet.dart';

/// The availability editor — UI-SPEC surface 13 (D7-35 + D7-01), the phase's
/// most net-new surface.
///
/// ## The founder-approved composition (07-DESIGN-GATE, 2026-07-27)
///
/// **Option A + visible labels.** Seven day rows, ALWAYS visible and ALWAYS
/// open — never a summary line plus a sheet, never a day-chip selector. Each
/// open row carries a `Start · End · Slot length` LABEL row above its controls,
/// because bare `9:00 AM` / `5:00 PM` fields are placeholder-only, which the
/// design system forbids and which the founder called out by name. A closed day
/// collapses to the day name, the switch and the word "Closed". Then, in order:
/// "Copy Monday to all weekdays" · "Specific days & holidays" (carrying the
/// printed precedence line) · "Who can edit my times".
///
/// ## The case that must not be fudged
///
/// Closing hours that already contain bookings. The editor shows the COUNT,
/// states plainly that existing appointments are **not cancelled**, offers
/// "Review them", and still allows saving — the doctor's stated intent wins and
/// the patients' bookings survive. It is therefore an ADVISORY card, not a
/// destructive confirmation: `errorRed` is reserved for removing a delegate.
///
/// ## Wall time, and nothing but wall time
///
/// Every time on this screen is a clock reading with no date and no zone
/// ([WallTime]). It is never converted, never combined with a date, and never
/// used in arithmetic. The type has no date component, so those mistakes are not
/// available rather than merely discouraged — see `availability_template.dart`'s
/// header and the phase's Time & Timezone Display Contract § 1.
///
/// ## Draftability (FND-07), stated honestly
///
/// Typed input is never lost: the seven rows, the override draft and the
/// delegate draft live in this widget's state and survive every failed save —
/// the save error says so out loud ("Your changes are kept"). There is no
/// cross-launch persistence, and the UI never claims one: the "Draft saved."
/// line the UI-SPEC lists under *Partial* is deliberately NOT rendered, because
/// nothing writes a draft anywhere. Registered as DF-120 rather than faked.
/// Whether the editor's seven day rows should be (re-)seeded from [snapshot].
///
/// Extracted from `build` so the decision is testable: the bug it encodes is
/// invisible to every widget test in this repo, because it turns on WHICH
/// snapshot object a refreshing provider hands back, not on anything rendered.
///
/// Three cases, and the third is F3:
///
/// 1. **A different target** → seed. The screen is now editing someone else.
/// 2. **Same target, no reload armed** → do NOT seed. Re-seeding on every
///    rebuild would discard typed input the moment any provider ticked — the
///    M-024 re-edit trap in its UI form.
/// 3. **A reload is armed** (a mutation just succeeded) → seed ONLY once a
///    genuinely new snapshot object has arrived. `AsyncValue.value` keeps
///    serving the PREVIOUS data while the provider refreshes, so the naive
///    version — clear the flag, seed on the next build — seeded from the
///    pre-mutation snapshot and then marked itself done, and the real answer
///    was never applied. Measured on-device: saving 45 minutes reported
///    success, redisplayed 30, and the server held 45.
///
/// Identity, not equality: the retained stale value IS the object we already
/// seeded from, whereas a completed read is always a new instance. A fresh read
/// that happens to be value-equal is still the answer we were waiting for.
@visibleForTesting
bool shouldReseedEditorRows({
  required Object? snapshot,
  required AvailabilityEditorTarget? target,
  required AvailabilityEditorTarget? seededFor,
  required Object? seededSnapshot,
  required bool awaitingReload,
}) {
  if (snapshot == null) return false;
  if (seededFor != target) return true;
  return awaitingReload && !identical(seededSnapshot, snapshot);
}

class ManageAvailabilityScreen extends ConsumerStatefulWidget {
  const ManageAvailabilityScreen({super.key, required this.practitionerId});

  /// The route's `:practitionerId`. [kAvailabilitySelfSentinel] means "whoever
  /// the provider surfaces are pointed at" — the caller for a doctor, the picked
  /// doctor for a nurse.
  final String practitionerId;

  @override
  ConsumerState<ManageAvailabilityScreen> createState() =>
      _ManageAvailabilityScreenState();
}

class _ManageAvailabilityScreenState
    extends ConsumerState<ManageAvailabilityScreen> {
  /// The seven editable day rows. Null until the first snapshot seeds them.
  List<DayHours>? _days;

  /// The snapshot the rows were seeded from — the diff baseline, so a day the
  /// user never touched produces no RPC call at all.
  List<DayHours>? _baseline;

  /// The snapshot identity the rows were seeded from. Re-seeding on every
  /// rebuild would discard typed input the moment any provider ticked (the
  /// M-024 re-edit trap in its UI form).
  AvailabilityEditorTarget? _seededFor;

  /// The exact snapshot OBJECT the rows were seeded from — reference identity,
  /// not equality.
  ///
  /// F3: `_reload` used to clear [_seededFor] and invalidate, on the assumption
  /// that the next build would therefore see fresh data. It does not.
  /// `AsyncValue.value` **retains the previous data while the provider is
  /// refreshing**, so the very next build re-seeded the grid from the STALE
  /// snapshot and then set `_seededFor = target`, which made the guard skip the
  /// re-seed when the real data finally landed. A save of 45 min reported
  /// "Availability saved", redisplayed **30**, and the server held **45** —
  /// the rows only corrected themselves if you left the screen and came back.
  ///
  /// Identity is what discriminates here: the retained stale value is the SAME
  /// object we already seeded from, while a completed read is always a new one.
  /// Equality would not do — a fresh read that happens to be value-equal is
  /// still the answer we were waiting for.
  Object? _seededSnapshot;

  /// Set by [_reload]: a mutation succeeded and the rows must be re-seeded from
  /// the server's answer, but ONLY once that answer actually arrives.
  bool _awaitingReload = false;

  bool _saving = false;
  String? _saveError;

  /// Whether the one-shot entry re-read below has already fired.
  ///
  /// [didChangeDependencies] runs again on every inherited-widget change — a
  /// theme switch, a locale change, the keyboard opening — and re-reading the
  /// server on each of those would be a per-frame RPC, not a fix.
  bool _refreshedOnEntry = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_refreshedOnEntry) return;
    _refreshedOnEntry = true;
    // F2 — the snapshot this screen opens on must be CURRENT, and it was not.
    //
    // `availabilityEditor` is autoDispose, which reads as "it cannot outlive
    // this screen". It does: `scheduleAvailability` watches the SAME family
    // entry (`provider_schedule_provider.dart:62`) so the Schedule tab can tell
    // a day closed by an override from a weekday with no hours, and the
    // Schedule tab is a `StatefulShellRoute.indexedStack` branch
    // (`app_router.dart:729`) whose IndexedStack keeps the screen mounted for
    // the rest of the process. From the first visit to that tab onward the
    // family entry is PINNED, so every later open of this editor re-read a
    // cache. Measured on-device 2026-09-06: the close-with-bookings advisory
    // said "2 appointments" for a weekday holding **1** after an in-app cancel,
    // and only a cold launch corrected it.
    //
    // Invalidating HERE — as well as at the appointment writers, which now do
    // it too — is what makes the count right regardless of WHO staled it. The
    // counted set is `status IN ('booked','arrived')` (`…0124:225`), and
    // `authz.close_appointment_on_encounter_finalize` (`…0119:299`) drops a row
    // out of it from the ENCOUNTER flow, with no client write anywhere near
    // this feature. A writer list can never cover that; an entry re-read does.
    //
    // Cost is one RPC on a deliberate screen open — the same trade the
    // decision-time re-read in `_addDateChange` already makes — and it cannot
    // disturb typed input: nothing is seeded before the first build, and an
    // appointment write cannot change the weekly template the rows seed FROM.
    // Family-wide because the target is resolved asynchronously and is not
    // known yet here; `invalidate` (never `refresh`) because it is applied at
    // the end of the frame rather than under a live build.
    //
    // `didChangeDependencies` and NOT `initState`: `WidgetRef.invalidate`
    // resolves the container through `dependOnInheritedWidgetOfExactType`
    // (`consumer.dart:374`), which the framework asserts against before
    // `initState` completes — *"called before
    // _ManageAvailabilityScreenState.initState() completed"*, thrown on the
    // first run of this screen's own regression test. This still lands before
    // the first `build`, which is the property that matters.
    ref.invalidate(availabilityEditorProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final targetAsync = ref.watch(
      availabilityEditorTargetProvider(widget.practitionerId),
    );
    final target = targetAsync.value;

    final snapshotAsync = ref.watch(availabilityEditorProvider(target));
    final snapshot = snapshotAsync.value;

    // The `!= null` stays HERE rather than only inside the helper: it is what
    // promotes `snapshot` to non-null for the two `fromSnapshot` calls below.
    if (snapshot != null &&
        shouldReseedEditorRows(
          snapshot: snapshot,
          target: target,
          seededFor: _seededFor,
          seededSnapshot: _seededSnapshot,
          awaitingReload: _awaitingReload,
        )) {
      _days = DayHours.fromSnapshot(snapshot);
      _baseline = DayHours.fromSnapshot(snapshot);
      _seededFor = target;
      _seededSnapshot = snapshot;
      _awaitingReload = false;
    }

    return Scaffold(
      appBar: AppBar(title: Text(_title(l10n, snapshot))),
      body: SafeArea(
        child: _body(l10n, targetAsync, target, snapshotAsync, snapshot),
      ),
    );
  }

  /// "Manage availability", or "Manage availability · Dr {name}" when someone is
  /// editing a calendar that is not their own — so it is never ambiguous whose
  /// times are being changed.
  String _title(AppLocalizations l10n, AvailabilityEditorSnapshot? snapshot) {
    final label = snapshot?.practitionerLabel;
    final selfId = ref.watch(scheduleContextProvider).value?.selfPractitionerId;
    final target = ref
        .watch(availabilityEditorTargetProvider(widget.practitionerId))
        .value;
    final isSelf = target != null && target.practitionerId == selfId;
    if (isSelf || label == null) return l10n.availabilityTitle;
    return l10n.availabilityTitleFor(label);
  }

  Widget _body(
    AppLocalizations l10n,
    AsyncValue<AvailabilityEditorTarget?> targetAsync,
    AvailabilityEditorTarget? target,
    AsyncValue<AvailabilityEditorSnapshot?> snapshotAsync,
    AvailabilityEditorSnapshot? snapshot,
  ) {
    if (asyncReadFailed(targetAsync) || asyncReadFailed(snapshotAsync)) {
      return _AvailabilityMessage(
        icon: Symbols.error,
        title: l10n.availabilityLoadErrorTitle,
        body: l10n.availabilityLoadErrorBody,
        action: (
          l10n.availabilityRetry,
          () {
            ref.invalidate(
              availabilityEditorTargetProvider(widget.practitionerId),
            );
            ref.invalidate(availabilityEditorProvider(target));
          },
        ),
      );
    }

    if (targetAsync.value == null && !targetAsync.isLoading) {
      // No facility, or a nurse who has not picked a doctor yet. A real state,
      // not a failure — and saying which is what stops it reading as a bug.
      return _AvailabilityMessage(
        icon: Symbols.event_busy,
        title: l10n.availabilityNoTargetTitle,
        body: l10n.availabilityNoTargetBody,
      );
    }

    final days = _days;
    // A snapshot only exists when a target resolved — `availabilityEditor`
    // returns null for a null target — but the analyzer cannot see that across
    // two providers, so the pair is checked together here rather than asserted
    // with a `!` four lines later.
    if (snapshot == null || days == null || target == null) {
      return const _AvailabilitySkeleton();
    }

    if (!snapshot.canEdit) {
      return _ReadOnlyView(snapshot: snapshot, days: days);
    }

    return ClinicalFormScaffold(
      submitLabel: l10n.availabilitySaveCta,
      submitting: _saving,
      submitIcon: Symbols.save,
      onSubmit: () => unawaited(_save(target, snapshot)),
      header: _saveError == null
          ? null
          : _AvailabilityMessageInline(text: _saveError!),
      sections: [
        _weeklySection(l10n, snapshot, days, target),
        _overridesSection(l10n, snapshot, target),
        _delegatesSection(l10n, snapshot, target),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SECTION 1 — "Weekly hours": seven always-open rows (composition A)
  // ══════════════════════════════════════════════════════════════════════════

  ClinicalFormSection _weeklySection(
    AppLocalizations l10n,
    AvailabilityEditorSnapshot snapshot,
    List<DayHours> days,
    AvailabilityEditorTarget target,
  ) {
    final dimens = context.wumiDimens;
    final closedWithBookings = <int>[
      for (final day in days)
        if (!day.open &&
            _baselineFor(day.weekday).open &&
            snapshot.bookedOnWeekday(day.weekday) > 0)
          day.weekday,
    ];
    final affected = snapshot.bookedOnWeekdays(closedWithBookings);

    return ClinicalFormSection(
      title: l10n.availabilityWeeklyTitle,
      children: [
        if (snapshot.hasNoHours) ...[
          _AvailabilityMessageInline(text: l10n.availabilityNoHoursBody),
          SizedBox(height: dimens.sm),
        ],
        for (final weekday in kWeekdayDisplayOrder)
          _DayRow(
            key: ValueKey<int>(weekday),
            day: days.firstWhere((d) => d.weekday == weekday),
            extraSessions: extraRuleCount(snapshot, weekday),
            onChanged: (next) => setState(() {
              final index = days.indexWhere((d) => d.weekday == weekday);
              days[index] = next;
              _saveError = null;
            }),
          ),
        SizedBox(height: dimens.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _copyMondayToWeekdays,
            icon: const Icon(Symbols.content_copy, size: 18),
            label: Text(l10n.availabilityCopyMonday),
          ),
        ),
        // The case that must not be fudged. Advisory, NOT destructive: closing a
        // day stops NEW bookings and cancels nothing, so this is the
        // plain-surface + amber-border card, and Save stays enabled.
        if (affected > 0) ...[
          SizedBox(height: dimens.sm),
          AdvisoryNoticeCard(
            title: l10n.availabilityClosedWithBookingsTitle(affected),
            body: l10n.availabilityClosedWithBookingsBody,
            pillLabel: l10n.availabilityClosedWithBookingsPill,
            pillIcon: Symbols.warning,
            action: TextButton(
              onPressed: _reviewBookings,
              child: Text(l10n.availabilityReviewBookings),
            ),
          ),
        ],
      ],
    );
  }

  DayHours _baselineFor(int weekday) =>
      (_baseline ?? const <DayHours>[]).firstWhere(
        (d) => d.weekday == weekday,
        orElse: () => DayHours.blank(weekday),
      );

  /// "Review them" on the closed-day-with-bookings notice — back to the Schedule.
  ///
  /// This used to be a flat `context.push(RouteNames.doctorSchedule)`, which was
  /// wrong on both rails. This editor lives at `/clinician/availability/:id`, an
  /// UNOWNED prefix, and `ProviderScheduleScreen` pushes it from BOTH
  /// `/doctor/schedule` and `/nurse/schedule` behind `canEdit` — the very
  /// delegate permission this screen's own "Who can edit my times" grants to a
  /// nurse. So for a nurse the hardcoded `/doctor/...` is a prefix they do not
  /// own and `_redirect` case (f) rewrites the push mid-flight (DF-133/DF-134);
  /// for a doctor it was not redirected but stacked a SECOND schedule shell on
  /// top of the editor instead of going back to the one they came from.
  ///
  /// Popping is both the correct navigation and the role-blind one: in the real
  /// flow the Schedule is already underneath, so this returns to exactly the one
  /// the actor arrived from, whichever rail that was. The fallback covers the
  /// debug jump menu, which enters with `go` and leaves nothing to pop —
  /// role-resolved rather than hardcoded, for the reason above.
  void _reviewBookings() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    final role = ref.read(authStateProvider).value?.role;
    context.go(role == null ? RouteNames.login : roleSchedulePath(role));
  }

  /// "Copy Monday to all weekdays" — Tue…Fri adopt Monday's HOURS while keeping
  /// their own rule identity, so the save edits each day's own rule rather than
  /// pointing four weekdays at Monday's row.
  void _copyMondayToWeekdays() {
    final days = _days;
    if (days == null) return;
    final monday = days.firstWhere((d) => d.weekday == 1);
    setState(() {
      for (final weekday in kCopyTargetWeekdays) {
        final index = days.indexWhere((d) => d.weekday == weekday);
        days[index] = days[index].adoptHoursFrom(monday);
      }
      _saveError = null;
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SECTION 2 — "Specific days & holidays" (D7-01b)
  // ══════════════════════════════════════════════════════════════════════════

  ClinicalFormSection _overridesSection(
    AppLocalizations l10n,
    AvailabilityEditorSnapshot snapshot,
    AvailabilityEditorTarget target,
  ) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    return ClinicalFormSection(
      title: l10n.availabilityOverridesTitle,
      children: [
        // Printed in the section, not left implicit (UI-SPEC surface 13).
        Text(
          l10n.availabilityOverridePrecedence,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        SizedBox(height: dimens.sm),
        if (snapshot.overrides.isEmpty)
          _AvailabilityMessageInline(text: l10n.availabilityNoOverrides)
        else
          for (final override in snapshot.overrides)
            _OverrideRow(
              entry: override,
              isPast: override.date.compareTo(snapshot.today) < 0,
              onClear: () => unawaited(_clearOverride(target, override)),
            ),
        SizedBox(height: dimens.xs),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => unawaited(_addDateChange(target, snapshot)),
            icon: const Icon(Symbols.event_repeat, size: 18),
            label: Text(l10n.availabilityAddDateChange),
          ),
        ),
      ],
    );
  }

  Future<void> _addDateChange(
    AvailabilityEditorTarget target,
    AvailabilityEditorSnapshot snapshot,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final today = snapshot.today;

    final picked = await showDatePicker(
      context: context,
      // The FACILITY's calendar today — not the device's. A clinic in Karachi
      // before 05:00 local is still on the previous UTC date, which is the
      // `…0072` class of defect one field over.
      initialDate: today.toPickerDate(),
      firstDate: today.toPickerDate(),
      lastDate: today.plusDays(365).toPickerDate(),
    );
    if (picked == null || !mounted) return;

    // The picker answers with a calendar CHOICE; only its y/m/d is read.
    final date = CalendarDate.fromParts(picked);
    final draft = await showModalBottomSheet<_OverrideDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.wumiDimens.radiusLg),
        ),
      ),
      builder: (sheetContext) =>
          _OverrideSheet(date: date, bookedCount: snapshot.bookedOnDate(date)),
    );
    if (draft == null || !mounted) return;

    // D8 / UI-SPEC "Destructive & high-stakes" table: closing a day that
    // ALREADY HAS BOOKINGS is confirmed before it is written. The advisory card
    // the sheet shows is informational and Save stays live behind it, so until
    // now the only thing between "I tapped closed" and a written override was a
    // sheet the clinician had already decided to dismiss.
    //
    // `destructive: false` is deliberate and is what the spec's own body copy
    // says: closing a day stops NEW bookings and does not cancel the existing
    // ones, so this is high-stakes but not destructive, and it must not borrow
    // the errorRed register that cancel uses.
    //
    // Gated on `draft.closed` — a "different hours" override narrows a day
    // rather than shutting it, which is a different question with a different
    // count, and is not what this copy asks.
    if (draft.closed) {
      // F2 — read the count at the moment of the DECISION, not at screen-open.
      //
      // `snapshot` is whatever this screen fetched when it opened, and the
      // editor is autoDispose so it does not re-read while it stays mounted.
      // Measured on-device 2026-09-06: this gate announced "3 appointments are
      // already booked" for a date that held **5**, and the same date on the
      // same database read 5 after a relaunch. Under-reporting here is the one
      // failure this advisory exists to prevent — `availability_template.dart`
      // says exactly that at the `bookedOnWeekday` doc — so the number is
      // re-read rather than trusted.
      //
      // Cheap and safe: it is one RPC, on a deliberate user action, and it
      // cannot disturb unsaved edits — the build-time seed guard only re-seeds
      // on a target change or an armed `_awaitingReload`, and this is neither.
      ref.invalidate(availabilityEditorProvider(target));
      final fresh =
          await ref.read(availabilityEditorProvider(target).future) ?? snapshot;
      if (!mounted) return;

      final booked = fresh.bookedOnDate(date);
      if (booked > 0) {
        final confirmed = await showAppointmentConfirmSheet(
          context: context,
          title: l10n.availabilityCloseDayTitle(date.format()),
          body: l10n.availabilityCloseDayBody(booked),
          confirmLabel: l10n.availabilityCloseDayConfirm,
          dismissLabel: l10n.availabilityCloseDayDismiss,
          destructive: false,
        );
        if (confirmed != true || !mounted) return;
      }
    }

    // M-012: the WRITE goes through the keepAlive repository, never through the
    // autoDispose notifier — this sheet is already gone by the time the RPC
    // settles, and a disposed `Ref` there is how an RPC silently never runs.
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(availabilityRepositoryProvider)
          .setOverride(
            practitionerId: target.practitionerId,
            organizationId: target.organizationId,
            date: date,
            kind: draft.closed ? 'closed' : 'custom',
            start: draft.closed ? null : draft.start,
            end: draft.closed ? null : draft.end,
            slotMinutes: draft.closed ? null : draft.slotMinutes,
            reason: draft.reason,
            errorMessage: l10n.availabilitySaveErrorBody,
          );
      _reload(target);
      _say(messenger, l10n.availabilityOverrideSaved);
    } on AvailabilityException catch (e) {
      _say(messenger, e.message);
    }
  }

  Future<void> _clearOverride(
    AvailabilityEditorTarget target,
    AvailabilityOverride override,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(availabilityRepositoryProvider)
          .setOverride(
            practitionerId: target.practitionerId,
            organizationId: target.organizationId,
            date: override.date,
            // 07-07's own removal verb. Without it a mis-entered holiday would
            // strand the day shut with no client path to undo it.
            kind: 'clear',
            errorMessage: l10n.availabilitySaveErrorBody,
          );
      _reload(target);
      _say(messenger, l10n.availabilityOverrideCleared);
    } on AvailabilityException catch (e) {
      _say(messenger, e.message);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SECTION 3 — "Who can edit my times" (D7-01a)
  // ══════════════════════════════════════════════════════════════════════════

  ClinicalFormSection _delegatesSection(
    AppLocalizations l10n,
    AvailabilityEditorSnapshot snapshot,
    AvailabilityEditorTarget target,
  ) {
    final dimens = context.wumiDimens;
    final delegates = snapshot.delegates ?? const <AvailabilityDelegate>[];

    return ClinicalFormSection(
      title: l10n.availabilityDelegatesTitle,
      children: [
        if (delegates.isEmpty)
          _AvailabilityMessageInline(text: l10n.availabilityNoDelegates)
        else
          for (final delegate in delegates)
            _DelegateRow(
              delegate: delegate,
              // The NARROWER tier. A delegate may change the hours and must
              // never appoint or revoke delegates — the server refuses it
              // (`authz.can_grant_availability_delegate`), and the UI must not
              // offer a control the server would reject.
              canRemove: snapshot.canGrantDelegate,
              onRemove: () => unawaited(_removeDelegate(target, delegate)),
            ),
        if (snapshot.canGrantDelegate) ...[
          SizedBox(height: dimens.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => unawaited(_addDelegate(target)),
              icon: const Icon(Symbols.person_add, size: 18),
              label: Text(l10n.availabilityAddDelegate),
            ),
          ),
        ] else ...[
          SizedBox(height: dimens.xs),
          _AvailabilityMessageInline(text: l10n.availabilityDelegateReadOnly),
        ],
      ],
    );
  }

  Future<void> _addDelegate(AvailabilityEditorTarget target) async {
    final l10n = AppLocalizations.of(context)!;
    final picked = await showModalBottomSheet<DelegateCandidate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.wumiDimens.radiusLg),
        ),
      ),
      builder: (sheetContext) => const _DelegateSearchSheet(),
    );
    if (picked == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(availabilityRepositoryProvider)
          .setDelegate(
            practitionerId: target.practitionerId,
            delegateUserId: picked.userId,
            active: true,
            errorMessage: l10n.availabilitySaveErrorBody,
          );
      _reload(target);
      _say(messenger, l10n.availabilityDelegateAdded(picked.label));
    } on AvailabilityException catch (e) {
      _say(messenger, e.message);
    }
  }

  /// Removing a delegate IS destructive (`errorRed` + "Keep access") — unlike
  /// closing a day, which cancels nothing. The two are deliberately styled
  /// differently, per the UI-SPEC's destructive table.
  Future<void> _removeDelegate(
    AvailabilityEditorTarget target,
    AvailabilityDelegate delegate,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final name = delegate.label ?? l10n.availabilityDelegateUnnamed;

    final confirmed = await showAppointmentConfirmSheet(
      context: context,
      title: l10n.availabilityRemoveDelegateTitle(name),
      body: l10n.availabilityRemoveDelegateBody,
      confirmLabel: l10n.availabilityRemoveDelegateConfirm,
      dismissLabel: l10n.availabilityRemoveDelegateDismiss,
      destructive: true,
    );
    // M-032: the sheet closes itself before anything below runs, so nothing
    // invalidates a provider that rebuilds the route under a live modal.
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(availabilityRepositoryProvider)
          .setDelegate(
            practitionerId: target.practitionerId,
            delegateUserId: delegate.userId,
            active: false,
            errorMessage: l10n.availabilitySaveErrorBody,
          );
      _reload(target);
      _say(messenger, l10n.availabilityDelegateRemoved(name));
    } on AvailabilityException catch (e) {
      _say(messenger, e.message);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SAVE — diff the seven rows against the baseline and write only the changes
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _save(
    AvailabilityEditorTarget target,
    AvailabilityEditorSnapshot snapshot,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final days = _days;
    if (days == null) return;

    // Refuse what the server would refuse, rather than surfacing a raw
    // constraint violation: `…0115` CHECKs `ends_at_local > starts_at_local`.
    final malformed = days.where((d) => d.open && !d.isWellFormed);
    if (malformed.isNotEmpty) {
      setState(() => _saveError = l10n.availabilityInvalidWindow);
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });

    final repository = ref.read(availabilityRepositoryProvider);
    try {
      for (final day in days) {
        final previous = _baselineFor(day.weekday);
        // A day the user never touched writes nothing. This is also the M-024
        // re-edit guard in its UI form: the diff is against the LAST SAVED
        // baseline, which is re-seeded after every successful save, so a second
        // edit of an already-saved row is still dirty and still flushes.
        if (!day.differsFrom(previous)) continue;

        await repository.upsertRule(
          practitionerId: target.practitionerId,
          organizationId: target.organizationId,
          weekday: day.weekday,
          start: day.start,
          end: day.end,
          slotMinutes: day.slotMinutes,
          active: day.open,
          // Re-open a dormant rule rather than inserting a second one beside
          // it: `…0115` has no DELETE verb, so a toggled-off day leaves its row
          // behind, and inserting every time would grow a duplicate per toggle.
          ruleId: day.ruleId ?? day.dormantRuleId,
          errorMessage: l10n.availabilitySaveErrorBody,
        );
      }

      if (!mounted) return;
      setState(() => _saving = false);
      _reload(target);
      _say(messenger, l10n.availabilitySaved);
    } on AvailabilityException catch (e) {
      if (!mounted) return;
      // FND-07: the typed rows are NOT discarded, and the message says so.
      setState(() {
        _saving = false;
        _saveError = e.message;
      });
    }
  }

  /// Re-reads the snapshot and re-seeds the diff baseline from it.
  ///
  /// The re-seed is what makes a SECOND edit of the same row still dirty — the
  /// UI limb of M-024, whose original form was a data-entry grid that flushed
  /// only rows that had never been persisted.
  void _reload(AvailabilityEditorTarget target) {
    // NOT `_seededFor = null` — that made the next build re-seed from the value
    // the refreshing provider was still holding, i.e. the pre-mutation one (F3).
    // Arm instead, and let the seed fire when a new snapshot object lands.
    _awaitingReload = true;
    ref.invalidate(availabilityEditorProvider(target));
    // The published hours changed, so every surface derived from them is stale:
    // the provider schedule's day/week reads and the patient-facing free-times
    // horizon. Leaving them cached is the Phase-6 "Dispensed 0×" defect
    // (`b72e693`) — a mutation that does not reload its own derived state.
    ref.invalidate(providerScheduleDayProvider);
    ref.invalidate(providerScheduleWeekProvider);
    ref.invalidate(slotHorizonProvider);
  }

  void _say(ScaffoldMessengerState messenger, String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

// ════════════════════════════════════════════════════════════════════════════
// The seven day rows — composition A, with the founder-required label row
// ════════════════════════════════════════════════════════════════════════════

class _DayRow extends StatelessWidget {
  const _DayRow({
    super.key,
    required this.day,
    required this.extraSessions,
    required this.onChanged,
  });

  final DayHours day;

  /// ACTIVE rules beyond the first on this weekday. The editor renders ONE
  /// window per day, so a doctor with a morning AND an evening clinic is TOLD
  /// that a second session exists rather than having it silently hidden — or,
  /// worse, silently overwritten.
  final int extraSessions;

  final ValueChanged<DayHours> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Container(
        padding: EdgeInsetsDirectional.all(dimens.sm),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _dayName(l10n, day.weekday),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (!day.open)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: dimens.sm),
                    child: Text(
                      l10n.availabilityClosed,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                Semantics(
                  label: _dayName(l10n, day.weekday),
                  child: Switch(
                    value: day.open,
                    onChanged: (open) => onChanged(day.copyWith(open: open)),
                  ),
                ),
              ],
            ),
            if (day.open) ...[
              SizedBox(height: dimens.xs),
              // THE LABEL ROW the founder required. Bare `9:00 AM` / `5:00 PM`
              // controls are placeholder-only fields, which the design system
              // forbids ("labels always visible above the field").
              //
              // Start and End share ONE row 1:1; the slot stepper gets its own
              // line below. They used to divide a single row 1:1:2, which left
              // each time field 76dp — minus its `sm` padding pair and its 1px
              // border, 58dp of text for a value that measures ~61dp
              // ("10:00 AM" / "12:30 PM" at bodyMedium), so a two-digit hour
              // WRAPPED inside the 48dp box at default text scale on the 360dp
              // reference device. Split 1:1 each field now has ~136dp of text
              // room, and the stepper's label ~214dp instead of 54dp.
              Row(
                children: [
                  Expanded(
                    child: _FieldLabel(text: l10n.availabilityFieldStart),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(child: _FieldLabel(text: l10n.availabilityFieldEnd)),
                ],
              ),
              SizedBox(height: dimens.xs),
              Row(
                children: [
                  Expanded(
                    child: _WallTimeField(
                      value: day.start,
                      semanticsLabel: l10n.availabilityFieldStart,
                      onChanged: (t) => onChanged(day.copyWith(start: t)),
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: _WallTimeField(
                      value: day.end,
                      semanticsLabel: l10n.availabilityFieldEnd,
                      onChanged: (t) => onChanged(day.copyWith(end: t)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: dimens.sm),
              _FieldLabel(text: l10n.availabilityFieldSlot),
              SizedBox(height: dimens.xs),
              _SlotStepper(
                minutes: day.slotMinutes,
                onChanged: (m) => onChanged(day.copyWith(slotMinutes: m)),
              ),
              if (!day.isWellFormed) ...[
                SizedBox(height: dimens.xs),
                Text(
                  l10n.availabilityInvalidWindow,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.labCritical,
                  ),
                ),
              ],
              if (extraSessions > 0) ...[
                SizedBox(height: dimens.xs),
                Text(
                  l10n.availabilityExtraSessions(extraSessions),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall
        // `textSecondary`, never an opacity — the AA-guarded token
        // (07-DESIGN-GATE finding 2).
        ?.copyWith(color: context.wumiColors.textSecondary),
  );
}

/// A WALL-TIME picker. ≥48dp, and it never produces anything but an
/// hour/minute pair.
///
/// `showTimePicker` answers with a `TimeOfDay`, which is itself a clock reading
/// with no date — the two types line up exactly, so nothing is converted on
/// either side of the call.
class _WallTimeField extends StatelessWidget {
  const _WallTimeField({
    required this.value,
    required this.semanticsLabel,
    required this.onChanged,
  });

  final WallTime value;
  final String semanticsLabel;
  final ValueChanged<WallTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      label: semanticsLabel,
      value: value.format(),
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        onTap: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: value.hour % 24, minute: value.minute),
          );
          if (picked == null) return;
          onChanged(WallTime(picked.hour, picked.minute));
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: AlignmentDirectional.centerStart,
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.sm),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(dimens.radiusSm),
            border: Border.all(color: colors.border),
          ),
          child: Text(
            value.format(),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ),
    );
  }
}

/// The D7-02 slot-length stepper — both buttons ≥48dp.
///
/// It moves along [kSlotMinuteSteps] rather than by a fixed increment: `…0115`
/// CHECKs 5–240 minutes, and a curated ladder of clinically meaningful lengths
/// is both faster to reach and impossible to put out of range.
class _SlotStepper extends StatelessWidget {
  const _SlotStepper({required this.minutes, required this.onChanged});

  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final index = kSlotMinuteSteps.indexOf(minutes);
    final position = index < 0
        // A rule created elsewhere may carry a length off the ladder. Snap to
        // the nearest step rather than silently rewriting the value.
        ? kSlotMinuteSteps.indexWhere((m) => m >= minutes)
        : index;
    final safe = position < 0 ? kSlotMinuteSteps.length - 1 : position;

    return Semantics(
      label: l10n.availabilityFieldSlot,
      value: l10n.availabilitySlotMinutes(minutes),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(dimens.radiusSm),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: l10n.availabilitySlotShorter,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: safe <= 0
                  ? null
                  : () => onChanged(kSlotMinuteSteps[safe - 1]),
              icon: const Icon(Symbols.remove, size: 18),
            ),
            Flexible(
              child: Text(
                l10n.availabilitySlotMinutes(minutes),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            IconButton(
              tooltip: l10n.availabilitySlotLonger,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: safe >= kSlotMinuteSteps.length - 1
                  ? null
                  : () => onChanged(kSlotMinuteSteps[safe + 1]),
              icon: const Icon(Symbols.add, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Overrides
// ════════════════════════════════════════════════════════════════════════════

class _OverrideRow extends StatelessWidget {
  const _OverrideRow({
    required this.entry,
    required this.isPast,
    required this.onClear,
  });

  final AvailabilityOverride entry;
  final bool isPast;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final detail = entry.closed
        ? l10n.availabilityOverrideClosed
        : (entry.start != null && entry.end != null)
        ? l10n.availabilityOverrideHours(
            entry.start!.format(),
            entry.end!.format(),
          )
        : l10n.availabilityOverrideCustom;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPast
                      ? l10n.availabilityOverridePast(entry.date.format())
                      : entry.date.format(),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    // Dimmed with the AA-guarded token, never `opacity`.
                    color: isPast ? colors.textSecondary : null,
                  ),
                ),
                Text(
                  entry.reason == null ? detail : '$detail · ${entry.reason}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.availabilityOverrideRemove,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onClear,
            icon: Icon(Symbols.close, size: 20, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// What "Add a date change" collects: Closed, or Different hours.
class _OverrideDraft {
  const _OverrideDraft({
    required this.closed,
    this.start,
    this.end,
    this.slotMinutes,
    this.reason,
  });

  final bool closed;
  final WallTime? start;
  final WallTime? end;
  final int? slotMinutes;
  final String? reason;
}

class _OverrideSheet extends StatefulWidget {
  const _OverrideSheet({required this.date, required this.bookedCount});

  final CalendarDate date;

  /// Still-standing appointments already on this date. Shown BEFORE the choice
  /// is made, so closing a day with bookings is an informed act rather than a
  /// surprise afterwards.
  final int bookedCount;

  @override
  State<_OverrideSheet> createState() => _OverrideSheetState();
}

class _OverrideSheetState extends State<_OverrideSheet> {
  bool _closed = true;
  WallTime _start = const WallTime(10, 0);
  WallTime _end = const WallTime(12, 0);
  int _slotMinutes = kDefaultSlotMinutes;
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final wellFormed = _closed || _end.minutesOfDay > _start.minutesOfDay;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        0,
        dimens.md,
        dimens.md + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.availabilityOverrideSheetTitle(widget.date.format()),
              style: theme.textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            if (widget.bookedCount > 0) ...[
              AdvisoryNoticeCard(
                title: l10n.availabilityClosedWithBookingsTitle(
                  widget.bookedCount,
                ),
                body: l10n.availabilityClosedWithBookingsBody,
                pillLabel: l10n.availabilityClosedWithBookingsPill,
                pillIcon: Symbols.warning,
              ),
              SizedBox(height: dimens.md),
            ],
            SegmentedButton<bool>(
              segments: [
                ButtonSegment<bool>(
                  value: true,
                  label: Text(l10n.availabilityOverrideClosed),
                ),
                ButtonSegment<bool>(
                  value: false,
                  label: Text(l10n.availabilityOverrideDifferentHours),
                ),
              ],
              selected: {_closed},
              onSelectionChanged: (s) => setState(() => _closed = s.first),
            ),
            if (!_closed) ...[
              SizedBox(height: dimens.md),
              Row(
                children: [
                  Expanded(
                    child: _FieldLabel(text: l10n.availabilityFieldStart),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(child: _FieldLabel(text: l10n.availabilityFieldEnd)),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    flex: 2,
                    child: _FieldLabel(text: l10n.availabilityFieldSlot),
                  ),
                ],
              ),
              SizedBox(height: dimens.xs),
              Row(
                children: [
                  Expanded(
                    child: _WallTimeField(
                      value: _start,
                      semanticsLabel: l10n.availabilityFieldStart,
                      onChanged: (t) => setState(() => _start = t),
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: _WallTimeField(
                      value: _end,
                      semanticsLabel: l10n.availabilityFieldEnd,
                      onChanged: (t) => setState(() => _end = t),
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    flex: 2,
                    child: _SlotStepper(
                      minutes: _slotMinutes,
                      onChanged: (m) => setState(() => _slotMinutes = m),
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: dimens.md),
            TextField(
              controller: _reason,
              decoration: InputDecoration(
                labelText: l10n.availabilityOverrideReasonLabel,
              ),
            ),
            SizedBox(height: dimens.md),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: !wellFormed
                    ? null
                    : () => Navigator.of(context).pop(
                        _OverrideDraft(
                          closed: _closed,
                          start: _start,
                          end: _end,
                          slotMinutes: _slotMinutes,
                          reason: _reason.text.trim().isEmpty
                              ? null
                              : _reason.text.trim(),
                        ),
                      ),
                child: Text(l10n.availabilityOverrideSaveCta),
              ),
            ),
            SizedBox(height: dimens.sm),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.availabilityOverrideDismiss),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Delegates
// ════════════════════════════════════════════════════════════════════════════

class _DelegateRow extends StatelessWidget {
  const _DelegateRow({
    required this.delegate,
    required this.canRemove,
    required this.onRemove,
  });

  final AvailabilityDelegate delegate;
  final bool canRemove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    final parts = <String>[
      if (delegate.role != null) roleLabel(l10n, delegate.role!),
      if (delegate.grantedAt != null)
        l10n.availabilityDelegateAddedOn(delegate.grantedAt!.format()),
    ];

    return ListTile(
      minTileHeight: 48,
      contentPadding: EdgeInsetsDirectional.zero,
      leading: Icon(Symbols.person, color: colors.textSecondary),
      title: Text(delegate.label ?? l10n.availabilityDelegateUnnamed),
      subtitle: parts.isEmpty
          ? null
          : Text(
              parts.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
      trailing: !canRemove
          ? null
          : IconButton(
              tooltip: l10n.availabilityRemoveDelegateConfirm,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: onRemove,
              icon: Icon(
                Symbols.person_remove,
                size: 20,
                color: colors.labCritical,
              ),
            ),
    );
  }
}

/// The "Add someone" search sheet.
///
/// Debounced, and it commits rather than watching every keystroke: the
/// underlying RPC is rate-limited at 120 calls per rolling hour and charges the
/// budget BEFORE matching (`…0045:100`), so a per-keystroke search would burn a
/// staff member's hour in about a minute of typing.
class _DelegateSearchSheet extends ConsumerStatefulWidget {
  const _DelegateSearchSheet();

  @override
  ConsumerState<_DelegateSearchSheet> createState() =>
      _DelegateSearchSheetState();
}

class _DelegateSearchSheetState extends ConsumerState<_DelegateSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      setState(() => _query = value.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final async = ref.watch(delegateCandidatesProvider(_query));
    final results = async.value;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        0,
        dimens.md,
        dimens.md + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.availabilityAddDelegateTitle,
            style: theme.textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: _onChanged,
            onSubmitted: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              labelText: l10n.availabilityAddDelegateSearchLabel,
              helperText: l10n.availabilityAddDelegateSearchHelper,
              prefixIcon: const Icon(Symbols.search),
            ),
          ),
          SizedBox(height: dimens.sm),
          if (_query.length < 3)
            _AvailabilityMessageInline(text: l10n.availabilityAddDelegateHint)
          else if (results == null)
            Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: asyncReadFailed(async)
                  ? _AvailabilityMessageInline(
                      text: l10n.availabilityAddDelegateSearchError,
                    )
                  : const Center(child: CircularProgressIndicator()),
            )
          else if (results.isEmpty)
            _AvailabilityMessageInline(
              text: l10n.availabilityAddDelegateNoMatch(_query),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final candidate in results)
                    ListTile(
                      minTileHeight: 48,
                      leading: Icon(
                        Symbols.person,
                        color: colors.textSecondary,
                      ),
                      title: Text(candidate.label),
                      subtitle: candidate.role == null
                          ? null
                          : Text(roleLabel(l10n, candidate.role!)),
                      onTap: () => Navigator.of(context).pop(candidate),
                    ),
                ],
              ),
            ),
          SizedBox(height: dimens.sm),
        ],
      ),
    );
  }
}

// The RAW coarse-role token that `…0045` and `…0124` both publish is localized
// through the SHARED `roleLabel()` (`lib/features/admin/presentation/widgets/
// role_label.dart`), never a switch of this screen's own. It already maps all
// nine roles of the model and falls through to the raw token for an unknown
// one; a second mapping is how two screens end up calling the same person two
// different things (M-006). The import crosses a feature boundary deliberately
// — the alternative was a tenth copy of a nine-line lookup.

// ════════════════════════════════════════════════════════════════════════════
// The permission-denied READ-ONLY view (UI-SPEC surface 13 § Partial)
// ════════════════════════════════════════════════════════════════════════════

/// What a facility colleague who is NOT a delegate sees.
///
/// **Rendered read-only, never as a blank error.** They can see the published
/// hours — which is exactly what `p_practitioner_availability_select` admits
/// them to — with one neutral, non-blaming line saying they cannot change them
/// and what to do about it.
///
/// The "Who can edit my times" section is deliberately ABSENT rather than empty:
/// `…0124` returns `delegates: null` below the edit gate, and rendering an empty
/// list would state "no one can edit these times", which is a claim this caller
/// has no basis for.
class _ReadOnlyView extends StatelessWidget {
  const _ReadOnlyView({required this.snapshot, required this.days});

  final AvailabilityEditorSnapshot snapshot;
  final List<DayHours> days;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final name = snapshot.practitionerLabel;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        _AvailabilityMessageInline(
          text: name == null
              ? l10n.availabilityDeniedBodyGeneric
              : l10n.availabilityDeniedBody(name),
        ),
        SizedBox(height: dimens.md),
        Text(l10n.availabilityWeeklyTitle, style: theme.textTheme.titleMedium),
        SizedBox(height: dimens.sm),
        for (final weekday in kWeekdayDisplayOrder)
          () {
            final day = days.firstWhere((d) => d.weekday == weekday);
            return Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _dayName(l10n, weekday),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    day.open
                        ? l10n.availabilityOverrideHours(
                            day.start.format(),
                            day.end.format(),
                          )
                        : l10n.availabilityClosed,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            );
          }(),
        if (snapshot.overrides.isNotEmpty) ...[
          SizedBox(height: dimens.lg),
          Text(
            l10n.availabilityOverridesTitle,
            style: theme.textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          for (final override in snapshot.overrides)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: Text(
                override.closed
                    ? '${override.date.format()} · ${l10n.availabilityOverrideClosed}'
                    : '${override.date.format()} · '
                          '${l10n.availabilityOverrideHours(override.start?.format() ?? '', override.end?.format() ?? '')}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// Shared P2 pieces
// ════════════════════════════════════════════════════════════════════════════

String _dayName(AppLocalizations l10n, int weekday) => switch (weekday) {
  0 => l10n.weekdaySunday,
  1 => l10n.weekdayMonday,
  2 => l10n.weekdayTuesday,
  3 => l10n.weekdayWednesday,
  4 => l10n.weekdayThursday,
  5 => l10n.weekdayFriday,
  _ => l10n.weekdaySaturday,
};

/// A quiet inline line — the empties, the hints, and the save error.
class _AvailabilityMessageInline extends StatelessWidget {
  const _AvailabilityMessageInline({required this.text});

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

class _AvailabilityMessage extends StatelessWidget {
  const _AvailabilityMessage({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: colors.textSecondary),
            SizedBox(height: dimens.sm),
            Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: dimens.xs),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (action != null) ...[
              SizedBox(height: dimens.md),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: action!.$2,
                  child: Text(action!.$1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The load skeleton — seven day-row bars plus an override block.
class _AvailabilitySkeleton extends StatelessWidget {
  const _AvailabilitySkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        for (var i = 0; i < 9; i++)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
            child: Container(
              height: i < 7 ? 64 : 40,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
            ),
          ),
      ],
    );
  }
}
