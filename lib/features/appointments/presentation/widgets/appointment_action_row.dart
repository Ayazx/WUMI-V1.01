import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/priority_chip.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/appointment.dart';
import '../../domain/appointment_status.dart';
import '../../domain/appointment_time_format.dart';
import 'lifecycle_actions.dart';

/// **THE** staff appointment row — a fixed time gutter, an un-truncated content
/// column, and lifecycle actions revealed by a caret (founder decision,
/// 2026-07-28).
///
/// ## One row, two surfaces — by rule, not by preference
///
/// This renders on the provider **Schedule** tab (UI-SPEC surface 10) and in the
/// clinician worklist Home **"Today's appointments"** section (surface 11). Both
/// are the same concept — a staff-facing appointment with lifecycle actions — so
/// it is ONE widget, not a copy each (ENGINEERING.md §2 principle 8 / ledger
/// **M-006** / memory `reusable-widgets-shared`).
///
/// It was extracted at the 07-16 close, when the worklist section was found to
/// have exactly the defect the schedule row had just been rebuilt to fix. The
/// two had already drifted while claiming not to have: the worklist's gutter was
/// 68dp under a comment reading *"the same fixed leading time gutter the Schedule
/// tab uses, so the two surfaces scan identically"* — the Schedule tab's was 76dp.
/// A comment asserting sameness is not sameness; sharing the widget is.
///
/// ── WHY IT EXPANDS, AND WHAT IT REPLACED ──────────────────────────────────
/// The row previously rendered [LifecycleActions] INLINE, beside the content.
/// That widget takes its intrinsic width (`mainAxisSize.min`) and is a sibling
/// of the `Expanded` content column, so on a real 1080-wide device the action
/// cluster was served first and the clinical content divided ~150dp between
/// them. Measured on-device at the 07-16 close: the patient name rendered as
/// `Dev Pati…`, both chips as `Arriv…` / `Over…`, and the purpose broke
/// MID-WORD as `Walk-in co` / `nsultation`. That defeats DF-114 — 07-17 added a
/// migration, an audited RPC and seven pgTAP rows precisely so a clinician
/// could read WHOSE appointment a row is.
///
/// Collapsed, nothing competes for width, so nothing truncates. The actions
/// move into a panel that only exists when asked for, where they have the full
/// card width and need no icons to stay legible.
///
/// ── THE RULES THIS ROW HOLDS ──────────────────────────────────────────────
/// * **Nothing is ever truncated.** No `maxLines`, no `TextOverflow.ellipsis`
///   on the name or the purpose. They wrap, and because the column is now wide
///   enough for the longest word, they wrap at SPACES rather than mid-word.
/// * **The caret is absent when there is nothing to do.** Gated on
///   [LifecycleActions.hasActionsFor] — the SAME predicate the panel itself
///   gates on — so a `fulfilled`, `cancelled`, `noshow` or `waitlist` row shows
///   no caret rather than opening an empty drawer. Asking the shared predicate
///   rather than re-deriving `status == booked || arrived` here is deliberate:
///   a duplicated rule is how the row and the panel would silently disagree.
/// * **Which actions appear is the panel's business, not the row's.** The rail
///   layout already gates arrive / start-encounter / reschedule / no-show /
///   cancel on the exact statuses `…0119` accepts, so a finished visit cannot
///   offer "Start encounter" and a non-cancellable one cannot offer "Cancel".
/// * **Tags sit bottom-right** and flow to a second run when narrow —
///   `AppointmentStatusChip` is already a `Wrap` when it carries a marker.
class AppointmentActionRow extends StatefulWidget {
  const AppointmentActionRow({
    super.key,
    required this.appointment,
    required this.timezone,
    required this.patientName,
    required this.onChanged,
  });

  final Appointment appointment;

  /// The FACILITY's zone (D7-26), never the device's — the row's time must read
  /// the same for a clinician travelling as it does for the front desk.
  final String timezone;

  /// The patient's display name (DF-114), or null when the audited label read
  /// has not landed or did not disclose one. Null renders the row exactly as
  /// 07-13 shipped it — never a blank field and never a fabricated name.
  final String? patientName;

  /// Called after any SUCCESSFUL lifecycle mutation so the host surface
  /// re-reads its own derived state (a keepAlive provider that mutates and does
  /// not reload leaves a stale row until restart — the Phase-6 "Dispensed 0×"
  /// defect).
  final Future<void> Function() onChanged;

  @override
  State<AppointmentActionRow> createState() => _AppointmentActionRowState();
}

class _AppointmentActionRowState extends State<AppointmentActionRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final appointment = widget.appointment;
    final patientName = widget.patientName;
    final start = appointment.startTime;
    final timeLabel = start == null
        ? ''
        : AppointmentTimeFormat.time(start, widget.timezone);
    final canAct = LifecycleActions.hasActionsFor(appointment);
    final open = canAct && _expanded;

    return Semantics(
      // Screen readers hear the person before the time; sighted users scan the
      // time gutter first. Both orders are correct for their own medium.
      label: patientName == null
          ? null
          : l10n.scheduleRowPatient(patientName, timeLabel),
      child: Card(
        margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          // The open row carries a `primary` edge so it is obvious WHICH row
          // the action panel belongs to when several are on screen.
          side: BorderSide(color: open ? colors.primary : colors.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(dimens.radiusMd),
              // The BODY still opens the full record; only the caret toggles.
              // Two controls, two distinct jobs — the caret never navigates and
              // the body never expands.
              onTap: () => context.push(
                RouteNames.clinicianAppointmentDetailPath(appointment.id),
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // THE GUTTER. Fixed width so every row's time lands on the
                    // same x — that is what makes the day scan as a timeline.
                    // ONE value, shared by both surfaces; they used to declare
                    // 76 and 68 while each claiming to match the other.
                    SizedBox(
                      width: 76,
                      child: Text(
                        timeLabel,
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
                          // DF-114: WHOSE appointment this is, first — the
                          // UI-SPEC's "time · patient · status". Absent when the
                          // audited label read has not landed or disclosed
                          // nothing, which renders the exact row 07-13 shipped.
                          if (patientName != null)
                            Text(
                              patientName,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          if (appointment.description != null) ...[
                            SizedBox(height: dimens.xs / 2),
                            Text(
                              appointment.description!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          SizedBox(height: dimens.xs),
                          // TAGS, bottom-right. The chip is itself a `Wrap` when
                          // it carries a marker, so two tags sit side by side
                          // when there is room and stack when there is not.
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: AppointmentStatusChip(
                              status: appointment.status,
                              marker: appointment.isOverbook
                                  ? AppointmentMarker.overbooked
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (canAct)
                      IconButton(
                        tooltip: _expanded
                            ? l10n.scheduleRowHideActions
                            : l10n.scheduleRowShowActions,
                        onPressed: () => setState(() => _expanded = !_expanded),
                        icon: Icon(
                          _expanded
                              ? Symbols.keyboard_arrow_up
                              : Symbols.keyboard_arrow_down,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (open) ...[
              Divider(height: 1, thickness: 1, color: colors.border),
              Padding(
                padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The SAME rail the appointment detail renders, not a copy
                    // of it — so the two can never offer different actions for
                    // the same appointment, and the filled primary button the
                    // inline variant had degraded to a bare text button comes
                    // back for free.
                    LifecycleActions(
                      appointment: appointment,
                      showReschedule: true,
                      // The founder's approved expanded panel carries Cancel.
                      // It reaches the SAME confirm sheet + RPC + device-
                      // reminder sweep the appointment detail uses, because
                      // that behaviour was lifted into a shared action rather
                      // than copied here (M-006).
                      showCancel: true,
                      onChanged: widget.onChanged,
                    ),
                    SizedBox(height: dimens.xs),
                    // The detail carries what a list row cannot: the proxy
                    // "For {name}" line, "Booked by {staff}", the reschedule
                    // chain rows, and the cross-zone note (UI-SPEC surface 8).
                    Center(
                      child: TextButton(
                        onPressed: () => context.push(
                          RouteNames.clinicianAppointmentDetailPath(
                            appointment.id,
                          ),
                        ),
                        child: Text(l10n.scheduleRowViewDetails),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
