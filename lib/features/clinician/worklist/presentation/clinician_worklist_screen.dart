import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/auth/active_facility_provider.dart';
import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_color_tokens.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/priority_chip.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../analytics/widgets/role_analytics_panel.dart';
import '../../../appointments/presentation/widgets/appointment_action_row.dart';
import '../../../appointments/providers/appointment_today_provider.dart';
import '../../../appointments/providers/patient_appointments_provider.dart'
    show asyncReadFailed;
import '../../../appointments/providers/provider_schedule_provider.dart'
    show schedulePatientLabelsProvider, scheduleLabelKey;
import '../../../auth/providers/auth_state_provider.dart';
import '../../../referrals/widgets/referrals_panel.dart';
import '../../../shell/widgets/shell_widgets.dart';
import '../../lookup/data/clinician_lookup_repository.dart'
    show ClinicianLookupException;
import '../../lookup/providers/clinician_lookup_provider.dart';
import '../domain/worklist_summary.dart';
import '../data/worklist_repository.dart' show WorklistException;
import '../providers/worklist_provider.dart';

/// The D4-02 clinician worklist — the SHARED dense home body for BOTH the doctor
/// and nurse shells (composition ①, founder-approved 2026-07-08):
///
///   Glass-Sky header → Find-patient CTA → 3 stat tiles → "Needs attention" triage
///   strip (resume-drafts + urgent/STAT orders) → Today's-patients / My-open-orders.
///
/// Wired to REAL counts through the AUDITED read bracket (`api_get_clinician_worklist`
/// — purpose-of-use='administrative', posture/vault-scoped). There is NO hardcoded
/// role fork here — doctor and nurse render the same worklist (both document +
/// order); the prescribe-capability difference is enforced live on the record/
/// prescribe surfaces (`canPrescribeProvider`, DB-authoritative). Each role home
/// passes only its [roleLabel] for the header chip.
///
/// Tokens only (`context.wumiColors.*` / `context.wumiDimens.*` / Material Symbols)
/// — never a raw hex or magic number. Light + dark, WCAG-AA.
class ClinicianWorklistScreen extends ConsumerWidget {
  const ClinicianWorklistScreen({
    super.key,
    required this.roleLabel,
    required this.schedulePath,
    this.roleView = 'doctor',
  });

  /// The localized role noun for the Glass-Sky header chip ("Doctor" / "Nurse").
  final String roleLabel;

  /// Where the "Today's appointments" section's **See all ›** goes — the
  /// caller's own Schedule branch (`/doctor/schedule` or `/nurse/schedule`).
  ///
  /// Passed in rather than sniffed from the current route: this body is shared
  /// by both shells and has no role fork, and introspecting the URL to
  /// reconstruct which one is showing would be a second, drifting answer to a
  /// question the caller already knows.
  final String schedulePath;

  /// Analytics role view passed to `api_get_role_analytics` (`doctor` or `clinic`).
  final String roleView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final email = ref.watch(authStateProvider).value?.email ?? '';
    final name = shellDisplayNameFromEmail(email, fallback: roleLabel);

    final facilitiesAsync = ref.watch(myFacilitiesProvider);
    final facilities = facilitiesAsync.value ?? const <MyFacility>[];
    final activeFacility = ref.watch(activeFacilityProvider);
    final selectedOrgId = activeFacility?.organizationId;
    final needsFacilityPick =
        facilities.length > 1 && selectedOrgId == null;

    final async = ref.watch(worklistProvider(selectedOrgId));
    final facilityName =
        activeFacility?.name ?? async.value?.actingFacilityName;

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.shellGreeting(name),
          roleLabel: roleLabel,
          trailing: facilities.length > 1
              ? _FacilitySwitcherChip(
                  facilities: facilities,
                  selectedOrgId: selectedOrgId,
                  label: facilityName != null
                      ? l10n.worklistFacilityChip(facilityName)
                      : 'Select facility',
                  onSelected: (orgId) =>
                      ref.read(selectedFacilityProvider.notifier).select(orgId),
                )
              : (facilityName == null
                  ? null
                  : _FacilityChip(
                      label: l10n.worklistFacilityChip(facilityName))),
        ),
        Expanded(
          child: needsFacilityPick
              ? _FacilityPickerPrompt(
                  facilities: facilities,
                  onSelected: (orgId) =>
                      ref.read(selectedFacilityProvider.notifier).select(orgId),
                )
              : RefreshIndicator(
                  onRefresh: () async => ref
                      .read(worklistProvider(selectedOrgId).notifier)
                      .refresh(),
                  child: async.when(
                    loading: () => const _WorklistSkeleton(),
                    error: (err, __) => _WorklistError(
                      errorMessage:
                          err is WorklistException ? err.message : null,
                      onRetry: () => ref
                          .read(worklistProvider(selectedOrgId).notifier)
                          .refresh(),
                    ),
              data: (w) => ListView(
                padding: EdgeInsetsDirectional.all(dimens.md),
                children: [
                  const _FindPatientCta(),
                  SizedBox(height: dimens.sm),
                  Wrap(
                    spacing: dimens.sm,
                    runSpacing: dimens.xs,
                    children: <Widget>[
                      ActionChip(
                        label: const Text('Rooming'),
                        onPressed: () => context.push(RouteNames.clinicianRooming),
                      ),
                      ActionChip(
                        label: const Text('Rehab'),
                        onPressed: () =>
                            context.push(RouteNames.clinicianRehabilitation),
                      ),
                      ActionChip(
                        label: const Text('Dental'),
                        onPressed: () => context.push(RouteNames.clinicianDental),
                      ),
                      ActionChip(
                        label: const Text('Inpatient'),
                        onPressed: () =>
                            context.push(RouteNames.clinicianInpatient),
                      ),
                      ActionChip(
                        label: const Text('ED & MAR'),
                        onPressed: () => context.push(RouteNames.clinicianEdMar),
                      ),
                    ],
                  ),
                  SizedBox(height: dimens.md),
                  _StatTiles(summary: w),
                  SizedBox(height: dimens.md),
                  if (w.hasNeedsAttention) ...[
                    _NeedsAttention(summary: w),
                    SizedBox(height: dimens.md),
                  ],
                  // D7-30 / UI-SPEC surface 11 — the day's PLAN, sitting above
                  // the day's WORK. Deliberately outside the `w.isEmpty` fork:
                  // a clinician with no encounters yet can still have a full
                  // appointment book, and hiding it behind "no patients today"
                  // would make the morning look empty when it is not.
                  _TodayAppointments(schedulePath: schedulePath),
                  SizedBox(height: dimens.md),
                  if (w.isEmpty)
                    const _WorklistEmpty()
                  else ...[
                    _TodayPatients(summary: w),
                    SizedBox(height: dimens.md),
                    _OpenOrders(summary: w),
                  ],
                  if (selectedOrgId != null) ...[
                    SizedBox(height: dimens.md),
                    FacilityReferralsPanel(
                      facilityId: selectedOrgId,
                      silentOnError: true,
                    ),
                    SizedBox(height: dimens.md),
                    RoleAnalyticsPanel(
                      facilityId: selectedOrgId,
                      roleView: roleView,
                      silentOnError: true,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FacilitySwitcherChip extends StatelessWidget {
  const _FacilitySwitcherChip({
    required this.facilities,
    required this.selectedOrgId,
    required this.label,
    required this.onSelected,
  });

  final List<MyFacility> facilities;
  final String? selectedOrgId;
  final String label;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: PopupMenuButton<String>(
        initialValue: selectedOrgId,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final f in facilities)
            PopupMenuItem<String>(
              value: f.organizationId,
              child: Row(
                children: [
                  Icon(
                    f.organizationId == selectedOrgId
                        ? Symbols.check_circle
                        : Symbols.location_on,
                    size: 18,
                  ),
                  SizedBox(width: dimens.sm),
                  Expanded(child: Text(f.name)),
                ],
              ),
            ),
        ],
        child: Container(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.sm,
            vertical: dimens.xs,
          ),
          decoration: BoxDecoration(
            color: AppColorTokens.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(dimens.radiusSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Symbols.location_on,
                size: 14,
                color: AppColorTokens.white,
              ),
              SizedBox(width: dimens.xs),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColorTokens.white,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
              SizedBox(width: dimens.xs),
              const Icon(
                Symbols.expand_more,
                size: 16,
                color: AppColorTokens.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FacilityPickerPrompt extends StatelessWidget {
  const _FacilityPickerPrompt({
    required this.facilities,
    required this.onSelected,
  });

  final List<MyFacility> facilities;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.lg),
        Icon(Symbols.domain, size: 48, color: colors.primary),
        SizedBox(height: dimens.md),
        Text(
          'Select a facility',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          'Select one facility before opening the worklist.',
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.lg),
        for (final f in facilities)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
            child: Card(
              child: ListTile(
                leading: Icon(Symbols.location_on, color: colors.primary),
                title: Text(f.name),
                subtitle: f.role.isNotEmpty ? Text(f.role) : null,
                trailing: const Icon(Symbols.chevron_right),
                onTap: () => onSelected(f.organizationId),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Header facility chip (frosted, on the Glass-Sky gradient) ──────────────────
class _FacilityChip extends StatelessWidget {
  const _FacilityChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: dimens.sm,
          vertical: dimens.xs,
        ),
        decoration: BoxDecoration(
          color: AppColorTokens.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(dimens.radiusSm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Symbols.location_on,
              size: 14,
              color: AppColorTokens.white,
            ),
            SizedBox(width: dimens.xs),
            // `label` is an UNBOUNDED runtime value — the raw `organizations`
            // display name (`worklistFacilityChip` is literally '{facility}').
            // A `mainAxisSize.min` Row hands its non-flex children an infinite
            // cross-axis constraint, so an unwrapped Text takes its natural
            // width and the Row simply OVERFLOWS once the header's
            // `screen − lg*2` slot is exceeded — the same shape StatusPill was
            // fixed for after it overflowed by 31px on the Schedule tab.
            // Flexible bounds it; the label WRAPS rather than ellipsizing,
            // because a facility name is identity content and the founder rule
            // is that identity is never truncated.
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColorTokens.white,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── The prominent "Find patient" primary CTA card → the lookup ────────────────
class _FindPatientCta extends StatelessWidget {
  const _FindPatientCta();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Material(
      color: colors.primary,
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: () => context.push(RouteNames.clinicianPatientLookup),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: onPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                ),
                child: Icon(Symbols.person_search, color: onPrimary, size: 24),
              ),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.worklistFindPatientTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: onPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: dimens.xs / 2),
                    Text(
                      l10n.worklistFindPatientSubtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: onPrimary.withValues(alpha: 0.92),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Symbols.chevron_right, color: onPrimary),
            ],
          ),
        ),
      ),
    );
  }
}

// ── The three real-count stat tiles ───────────────────────────────────────────
class _StatTiles extends StatelessWidget {
  const _StatTiles({required this.summary});

  final WorklistSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ShellStatRow(
      tiles: [
        // "Seen today", NOT "Today's patients" (07-UAT F10). The number is
        // `counts.today_patients` from `api_get_clinician_worklist`, which the
        // live `pg_proc` body defines as DISTINCT patients on the clinician's
        // own `public.encounters` inside the clinic-local (Asia/Karachi) day —
        // it never reads `public.appointments`. So a `0` here above a full
        // "Today's appointments" section is CORRECT, and the old label was what
        // made it read as a counting bug. If this ever looks wrong again, check
        // the label before the arithmetic.
        ShellStatTile(
          label: l10n.worklistStatTodayPatients,
          value: '${summary.todayPatientCount}',
        ),
        ShellStatTile(
          label: l10n.worklistStatOpenOrders,
          value: '${summary.openOrderCount}',
        ),
        ShellStatTile(
          label: l10n.worklistStatDrafts,
          value: '${summary.draftCount}',
        ),
      ],
    );
  }
}

// ── The "Needs attention" triage strip (resume-drafts + urgent/STAT orders) ────
class _NeedsAttention extends ConsumerWidget {
  const _NeedsAttention({required this.summary});

  final WorklistSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    final rows = <Widget>[];
    for (final o in summary.attentionOrders) {
      rows.add(
        _AttentionRow(
          icon: Symbols.labs,
          fg: colors.labCritical,
          bg: colors.labCriticalBg,
          // WHOSE order this is, on the title line — alone. It used to be
          // '{analyte} · {patient}' on a `maxLines: 1` line, so the end-anchored
          // ellipsis ate the patient EVERY time: the most urgent surface on the
          // clinician home never said who the STAT order belonged to. The
          // analyte moves to the meta line, where it also wraps.
          title: o.patientDisplayName,
          meta: _orderMeta(
            o.codeDisplay,
            l10n.worklistOrderPlaced(_time(context, o.authoredOn)),
          ),
          chip: PriorityChip(priority: o.priority),
          onTap: () => _openRecord(
            context,
            ref,
            o.patientId,
            organizationId: summary.actingFacility,
          ),
        ),
      );
    }
    for (final d in summary.draftEncounters) {
      rows.add(
        _AttentionRow(
          icon: Symbols.edit_note,
          fg: colors.pending,
          bg: colors.pendingBg,
          title: l10n.worklistDraftResume(d.patientDisplayName),
          meta: l10n.worklistDraftStarted(_time(context, d.periodStart)),
          chip: StatusPill(
            label: l10n.worklistDraftChip,
            fg: colors.labAbnormal,
            lightTint: colors.labAbnormalBg,
            icon: Symbols.edit_note,
          ),
          onTap: () => _resumeDraft(context, d),
        ),
      );
    }

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labAbnormal,
          lightTint: colors.labAbnormalBg,
          alpha: 0.14,
        ),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.labAbnormal.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.notification_important,
                size: 18,
                color: colors.labAbnormal,
              ),
              SizedBox(width: dimens.xs),
              Text(
                l10n.worklistNeedsAttention,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SizedBox(height: dimens.sm),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: dimens.md, color: colors.border),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.icon,
    required this.fg,
    required this.bg,
    required this.title,
    required this.meta,
    required this.chip,
    required this.onTap,
  });

  final IconData icon;
  final Color fg;
  final Color bg;
  final String title;
  final String meta;
  final Widget chip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return InkWell(
      borderRadius: BorderRadius.circular(dimens.radiusSm),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xs),
        child: Row(
          // Top-aligned because the content column now WRAPS (see below), so
          // the tile and the chip anchor to the first line instead of floating
          // to the middle of a two-line row — the same treatment
          // `AppointmentActionRow` uses.
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: statusTintBg(context, fg: fg, lightTint: bg),
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Icon(icon, size: 16, color: fg),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // No `maxLines` / `overflow` on either line: the title is a
                  // patient name and the meta carries the ordered analyte, and
                  // the founder rule is that identity and clinical content WRAP
                  // rather than truncate (`AppointmentActionRow` holds the same
                  // rule). The chip beside this column takes its intrinsic
                  // width, so this column gets the remainder — which is enough
                  // to wrap at spaces, but was never enough to ellipsize
                  // honestly.
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    meta,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: dimens.sm),
            chip,
          ],
        ),
      ),
    );
  }
}

// ── Today's APPOINTMENTS section (D7-30 / UI-SPEC surface 11) ─────────────────
//
// It reads the SAME keepAlive realtime provider the Schedule tab does — one
// socket, two surfaces (D7-33 scopes realtime to today only, and this section
// is a today view) — and now renders the SAME row widget too.
//
// **DF-114 reached this surface at the 07-16 close.** The comment that used to
// sit here explained why the rows carried no patient name: at 07-13 no shipped
// read disclosed one to a clinician. 07-17 then added `…0123` +
// `api_get_appointment_patient_labels` and wired it into the schedule rows, the
// arrived-waiting strip and the staff detail rail — but not here, even though
// DF-114's own entry names surfaces 10 **and** 11. So the explanation outlived
// the constraint it described and read as a current design decision. Fixing
// only where the reviewer pointed is the M-006 sibling-path failure; both
// surfaces now share one row and one audited label read.
class _TodayAppointments extends ConsumerWidget {
  const _TodayAppointments({required this.schedulePath});

  final String schedulePath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final async = ref.watch(appointmentTodayProvider);
    final day = async.value;
    // hasError BEFORE isLoading — Riverpod 3 parks a failure in
    // `AsyncLoading(error: …, retrying)`, so the other order never reaches the
    // error branch (07-11's measured finding).
    final failed = asyncReadFailed(async);

    // DF-114 on surface 11. ONE audited call for the whole section, keyed on the
    // id SET — never one per row (the RPC writes one `authz.audit_log` row per
    // CALL). This section and the Schedule tab read the SAME keepAlive provider
    // for the day, so when both are mounted they resolve to the same cache entry
    // and the same single audited read rather than two.
    final labelKey = scheduleLabelKey([
      for (final a in day?.timelineAppointments ?? const []) a.id,
    ]);
    final names = labelKey.isEmpty
        ? const <String, String>{}
        : ref.watch(schedulePatientLabelsProvider(labelKey)).value ??
              const <String, String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          label: l10n.worklistSectionTodayAppointments,
          trailing: TextButton(
            onPressed: () => context.go(schedulePath),
            child: Text(l10n.worklistSeeAllSchedule),
          ),
        ),
        SizedBox(height: dimens.sm),
        if (day == null)
          // The section never raises its own error card (UI-SPEC surface 11) —
          // the worklist owns that chrome. A quiet inline line says which half
          // is missing instead of leaving a silent gap.
          _InlineEmpty(
            text: failed
                ? l10n.scheduleErrorTitle
                : l10n.worklistTodayAppointmentsLoading,
          )
        else if (day.timelineAppointments.isEmpty)
          _InlineEmpty(text: l10n.worklistTodayAppointmentsEmpty)
        else
          // THE SHARED staff appointment row — literally the same widget the
          // Schedule tab renders (principle 8 / M-006), not a lookalike.
          //
          // What used to be here was a hand-built Card whose `Expanded` status
          // chip was a sibling of an INLINE `LifecycleActions`. That widget
          // takes its intrinsic width, so it was served first and the chip got
          // the remainder — on-device the marker rendered as `Overb…`. It is
          // the identical defect the Schedule tab was rebuilt to fix, in the
          // one surface that fix did not reach, which is why the row is now
          // shared rather than fixed twice.
          for (final a in day.timelineAppointments)
            AppointmentActionRow(
              // Keyed by appointment id — same realtime-reorder hazard as the
              // Schedule tab (they read the SAME provider). An unkeyed
              // stateful row lets Flutter re-bind an OPEN action panel to a
              // different patient when the live list inserts or reorders.
              key: ValueKey(a.id),
              appointment: a,
              timezone: day.timezone,
              // DF-114 reaches surface 11 too. Its own registry entry names
              // surfaces 10 AND 11, but 07-17 wired only the schedule rows, the
              // arrived strip and the detail rail — so this section still
              // carried the comment explaining why it had no patient name long
              // after the read that discloses one shipped. Same audited RPC,
              // same ONE call per id-set (see schedulePatientLabels).
              patientName: names[a.id],
              onChanged: () =>
                  ref.read(appointmentTodayProvider.notifier).refresh(),
            ),
      ],
    );
  }
}

// ── "Patients seen today" section ─────────────────────────────────────────────
//
// The day's WORK, directly under the day's PLAN. Its rows come from
// `summary.todayPatients` — the clinician's own ENCOUNTERS in the clinic-local
// day — so it is legitimately empty while `_TodayAppointments` above it is full.
// It was headed "Today's patients" until 07-UAT F10, where exactly that reading
// ("these are my patients today") collided with the booked list above it.
class _TodayPatients extends ConsumerWidget {
  const _TodayPatients({required this.summary});

  final WorklistSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(label: l10n.worklistSectionTodayPatients),
        SizedBox(height: dimens.sm),
        if (summary.todayPatients.isEmpty)
          _InlineEmpty(text: l10n.worklistEmptyTitle)
        else
          for (final p in summary.todayPatients)
            _WorklistRow(
              avatarText: p.initials,
              avatarFg: colors.primary,
              avatarBg: colors.accentSoft,
              title: p.displayName,
              meta: _patientMeta(context, p),
              trailing: Icon(
                Symbols.chevron_right,
                color: colors.textSecondary,
              ),
              onTap: () => _openRecord(
                context,
                ref,
                p.id,
                organizationId: summary.actingFacility,
              ),
            ),
      ],
    );
  }

  String _patientMeta(BuildContext context, WorklistPatient p) {
    final l10n = AppLocalizations.of(context)!;
    final parts = <String>[];
    if (p.ageYears != null) parts.add('${p.ageYears}');
    if (p.genderShort != null) parts.add(p.genderShort!);
    parts.add(
      p.lastSeen == null
          ? l10n.worklistPatientNewToday
          : l10n.worklistPatientLastSeen(_time(context, p.lastSeen)),
    );
    return parts.join(' · ');
  }
}

// ── My open orders section (with the cancel-order destructive) ────────────────
class _OpenOrders extends ConsumerWidget {
  const _OpenOrders({required this.summary});

  final WorklistSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(label: l10n.worklistSectionOpenOrders),
        SizedBox(height: dimens.sm),
        if (summary.openOrders.isEmpty)
          _InlineEmpty(text: l10n.worklistOrdersEmpty)
        else
          for (final o in summary.openOrders)
            _WorklistRow(
              avatarIcon: Symbols.labs,
              avatarFg: colors.primary,
              avatarBg: colors.accentSoft,
              // Same split as the triage strip above: the patient owns the
              // title line, the analyte moves to the meta line. Composed into
              // one `maxLines: 1` line, the end-anchored ellipsis meant the
              // name never rendered at all.
              title: o.patientDisplayName,
              meta: _orderMeta(
                o.codeDisplay,
                o.isPatientFulfillable
                    ? l10n.worklistOrderPatientToProvide(
                        _time(context, o.authoredOn),
                      )
                    : l10n.worklistOrderPlaced(_time(context, o.authoredOn)),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PriorityChip(priority: o.priority),
                  SizedBox(width: dimens.xs),
                  IconButton(
                    // NOT `VisualDensity.compact`: that is a -2/-2 density,
                    // which `ButtonStyleButton` turns into a 40x40 padded
                    // minimum — it shrinks the HIT AREA, not just the visual
                    // box, and 40 is under the project's 48dp floor (QUAL-01).
                    // The explicit constraints hold the floor on every platform
                    // rather than depending on `adaptivePlatformDensity`, which
                    // is itself compact on desktop/web.
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: l10n.worklistCancelOrderTooltip,
                    icon: Icon(
                      Symbols.cancel,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                    onPressed: () => _confirmCancel(context, ref, o),
                  ),
                ],
              ),
              onTap: () => _openRecord(
                context,
                ref,
                o.patientId,
                organizationId: summary.actingFacility,
              ),
            ),
      ],
    );
  }
}

// ── Shared dense row (avatar tile + title/meta + trailing) ─────────────────────
class _WorklistRow extends StatelessWidget {
  const _WorklistRow({
    this.avatarText,
    this.avatarIcon,
    required this.avatarFg,
    required this.avatarBg,
    required this.title,
    required this.meta,
    required this.trailing,
    required this.onTap,
  });

  final String? avatarText;
  final IconData? avatarIcon;
  final Color avatarFg;
  final Color avatarBg;
  final String title;
  final String meta;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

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
          padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
          child: Row(
            // The content column wraps (see below), so the avatar tile and the
            // trailing cluster anchor to the first line.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: avatarBg,
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                ),
                child: avatarIcon != null
                    ? Icon(avatarIcon, size: 18, color: avatarFg)
                    : Text(
                        avatarText ?? '?',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: avatarFg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The title is ALWAYS a patient name here (today's patients
                    // and my open orders both pass one) and the meta carries the
                    // ordered analyte, so neither is truncated: both wrap. The
                    // `trailing` cluster is intrinsic-width and therefore
                    // measured first, which is exactly why an ellipsis on this
                    // column silently deleted identity instead of degrading.
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      meta,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: dimens.xs),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

// ── The section header ────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, this.trailing});

  final String label;

  /// An optional trailing action (07-13: the Today's-appointments section's
  /// "See all ›"). Optional so the two existing call sites are untouched.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    final action = trailing;
    if (action == null) return text;
    return Row(
      children: [
        Expanded(child: text),
        action,
      ],
    );
  }
}

// Priority chip: now the shared `PriorityChip` (core/widgets/priority_chip.dart)
// — D7-34 / DF-90 consolidation of the seven identical copies.

class _InlineEmpty extends StatelessWidget {
  const _InlineEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
      ),
    );
  }
}

// ── The empty / error / skeleton states ───────────────────────────────────────
class _WorklistEmpty extends StatelessWidget {
  const _WorklistEmpty();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xl),
      child: Column(
        children: [
          Icon(Symbols.stethoscope, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            l10n.worklistEmptyTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.worklistEmptyBody,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _WorklistError extends StatelessWidget {
  const _WorklistError({required this.onRetry, this.errorMessage});

  final VoidCallback onRetry;
  final String? errorMessage;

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
          l10n.worklistErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          errorMessage ?? l10n.worklistErrorBody,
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
            label: Text(l10n.worklistRetry),
          ),
        ),
      ],
    );
  }
}

class _WorklistSkeleton extends StatelessWidget {
  const _WorklistSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    Widget bar(double w, double h) => Container(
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
        bar(double.infinity, 56),
        SizedBox(height: dimens.sm),
        Row(
          children: [
            Expanded(child: bar(0, 64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(0, 64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(0, 64)),
          ],
        ),
        SizedBox(height: dimens.md),
        bar(double.infinity, 60),
        bar(double.infinity, 60),
      ],
    );
  }
}

// ── Actions ───────────────────────────────────────────────────────────────────

/// The order row's meta line: `"{analyte} · {when}"`.
///
/// The analyte moved OFF the title line (which is the patient's name) so the
/// identity is never the half an ellipsis eats. When an order carries no coded
/// display the separator is dropped too, so the row reads `"Placed 9:40 AM"`
/// rather than a dangling `" · Placed 9:40 AM"`.
String _orderMeta(String? codeDisplay, String when) {
  final code = codeDisplay?.trim() ?? '';
  return code.isEmpty ? when : '$code · $when';
}

/// 12-hour local time ("9:40 AM") for a nullable timestamp (UI-SPEC — 12-hour).
String _time(BuildContext context, DateTime? t) =>
    t == null ? '' : AppDateFormat.of('h:mm a').format(t.toLocal());

/// Resume an in-progress draft encounter directly (no new encounter is created).
void _resumeDraft(BuildContext context, WorklistDraft d) {
  context.push(
    RouteNames.clinicianEncounterPath(
      encounterId: d.id,
      patientId: d.patientId,
      organizationId: d.organizationId ?? '',
      patientName: d.patientDisplayName,
    ),
  );
}

/// Open a patient's point-of-care record via the AUDITED treatment bootstrap
/// (mints/threads the grant + logs the correlated READ), then navigate — the same
/// path the lookup "Start encounter" uses.
Future<void> _openRecord(
  BuildContext context,
  WidgetRef ref,
  String patientId, {
  String? organizationId,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final open = await ref
        .read(clinicianLookupProvider.notifier)
        .open(
          patientId: patientId,
          organizationId: organizationId,
          purpose: 'treatment',
          errorMessage: l10n.clinicianLookupError,
        );
    if (!context.mounted) return;
    context.push(
      RouteNames.clinicianPatientRecordPath(patientId),
      extra: <String, dynamic>{
        'encounter_id': open.encounterId,
        'correlation_id': open.correlationId,
        'record': open.record,
      },
    );
  } on ClinicianLookupException catch (e) {
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// The "Cancel this order?" destructive confirm (UI-SPEC surface 7). Cancel is the
/// safe default; on confirm the order is revoked via api_cancel_service_request and
/// the worklist refreshes.
Future<void> _confirmCancel(
  BuildContext context,
  WidgetRef ref,
  WorklistOrder o,
) async {
  final l10n = AppLocalizations.of(context)!;
  final colors = context.wumiColors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.worklistCancelDialogTitle),
      content: Text(l10n.worklistCancelDialogBody(o.codeDisplay ?? '')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.worklistCancelKeep),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(foregroundColor: colors.consentRevoked),
          child: Text(l10n.worklistCancelConfirm),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref
        .read(worklistProvider(null).notifier)
        .cancelOrder(o.id, errorMessage: l10n.worklistCancelError);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.worklistCancelSuccess)));
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.worklistCancelError)));
  }
}
