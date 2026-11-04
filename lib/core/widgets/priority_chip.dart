import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../features/appointments/domain/appointment_status.dart';
import '../../features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import '../../l10n/app_localizations.dart';
import '../theme/app_theme_extension.dart';
import 'status_pill.dart';

/// The ONE priority / status chip kit (D7-34, closing DF-90).
///
/// Before this file the identical `OrderPriority` -> [StatusPill] wrapper was
/// copy-pasted **seven** times — six named `_PriorityChip` (labs home / order
/// detail / result entry, clinician worklist, pharmacist home / prescription
/// detail) and a seventh named `_PriorityPill` (pharmacist dispense) that the
/// name-based `_PriorityChip` grep never saw. All seven are deleted; this is the
/// only copy. Founder rule: a widget used in more than one place MUST be ONE
/// shared widget (ENGINEERING.md §2 principle 8, memory `reusable-widgets-shared`).
///
/// Everything here renders **colour + icon + label**, never colour alone
/// (DESIGN-SYSTEM §2.6 / WCAG 1.4.1), and every tinted surface goes through
/// [StatusPill] so the mode-adaptive dark treatment (`statusTintBg` at
/// alpha 0.05 + `statusTintBorder`) is applied in exactly one place (DF-71).

/// The read-only order-priority chip: Routine (slate) / Urgent (amber) /
/// STAT (red), on the D3-33 clinical tokens.
///
/// Verbatim behaviour of the seven deleted private copies — same tokens, same
/// glyphs, same `l10n` labels, same [StatusPill] arguments.
class PriorityChip extends StatelessWidget {
  const PriorityChip({super.key, required this.priority});

  final OrderPriority priority;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final (fg, bg, icon, label) = switch (priority) {
      OrderPriority.routine => (
          colors.pending,
          colors.pendingBg,
          Symbols.schedule,
          l10n.orderPriorityRoutine,
        ),
      OrderPriority.urgent => (
          colors.labAbnormal,
          colors.labAbnormalBg,
          Symbols.priority_high,
          l10n.orderPriorityUrgent,
        ),
      OrderPriority.stat => (
          colors.labCritical,
          colors.labCriticalBg,
          Symbols.error,
          l10n.orderPriorityStat,
        ),
    };
    return StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
  }
}

/// The **selectable** priority chip (D4-20 / D3-33) — an input control, not a
/// status pill.
///
/// Moved verbatim from `order_test_screen.dart`'s private `_PriorityChip`; it
/// was never a [StatusPill] and folding it into [PriorityChip] would be a
/// behaviour change, not a refactor. Selected fill is mode-adaptive (W-11): in
/// light it is the `color@0.16` tint as before; in dark [statusTintBg] washes
/// `surface` toward `color` at the smaller alpha so the selected label (drawn
/// in `color`) stays >= 4.5:1 — Routine (slate) and STAT (red) were sub-AA on
/// the raw 0.16 tint in dark. The 1.5px border still carries the selection
/// meaning.
class SelectablePriorityChip extends StatelessWidget {
  const SelectablePriorityChip({
    super.key,
    required this.color,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return InkWell(
      borderRadius: BorderRadius.circular(dimens.radiusSm),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.sm, vertical: dimens.sm),
        decoration: BoxDecoration(
          color: isSelected
              ? statusTintBg(context,
                  fg: color, lightTint: color.withValues(alpha: 0.16))
              : Colors.transparent,
          border: Border.all(
            color: isSelected ? color : colors.border,
            width: isSelected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(dimens.radiusSm),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16, color: isSelected ? color : colors.textSecondary),
            SizedBox(width: dimens.xs),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isSelected ? color : colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The appointment lifecycle chip (D7-17) — the same
/// `(fg, lightTint, icon, label) -> StatusPill` shape as [PriorityChip], over
/// the 07-UI-SPEC Color table. Phase 7 introduces **no new colour token**.
///
/// Seven statuses over five hues: `cancelled`, `pending` and `waitlist` share
/// the slate register and are told apart by glyph and label — the same pattern
/// §2.6 and the Phase-6 Contraindicated/Major precedent sanction, and what makes
/// the set colour-blind-safe.
///
/// Pass [marker] to render an additive marker **beside** the status (never
/// instead of it). [markerValue] supplies the interpolated name / time for the
/// markers whose label takes one (see [AppointmentMarker.takesValue]).
class AppointmentStatusChip extends StatelessWidget {
  const AppointmentStatusChip({
    super.key,
    required this.status,
    this.marker,
    this.markerValue,
  });

  final AppointmentStatus status;

  /// Optional additive marker rendered beside the status pill.
  final AppointmentMarker? marker;

  /// The value interpolated into [marker]'s label when it takes one.
  final String? markerValue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    // `booked` is the one brand-semantic pairing in the set: `primary` on
    // `accentSoft`. MEASURED AA-clean in all 3 themes x light+dark (worst 4.66,
    // Teal.Navy.Gold light) by `scripts/wcag_audit.py` on 2026-07-27, so the
    // UI-SPEC's prescribed `labNormal` fallback is NOT applied. The auditor now
    // generates this pairing, so a token change that breaks it fails the gate.
    final (fg, bg, icon, label) = switch (status) {
      AppointmentStatus.booked => (
          colors.primary,
          colors.accentSoft,
          Symbols.event_available,
          l10n.appointmentStatusBooked,
        ),
      AppointmentStatus.arrived => (
          colors.labAbnormal,
          colors.labAbnormalBg,
          Symbols.how_to_reg,
          l10n.appointmentStatusArrived,
        ),
      AppointmentStatus.fulfilled => (
          colors.labNormal,
          colors.labNormalBg,
          Symbols.check_circle,
          l10n.appointmentStatusFulfilled,
        ),
      AppointmentStatus.cancelled => (
          colors.other,
          colors.otherBg,
          Symbols.event_busy,
          l10n.appointmentStatusCancelled,
        ),
      AppointmentStatus.noshow => (
          colors.labCritical,
          colors.labCriticalBg,
          Symbols.person_off,
          l10n.appointmentStatusNoshow,
        ),
      AppointmentStatus.pending => (
          colors.pending,
          colors.pendingBg,
          Symbols.schedule_send,
          l10n.appointmentStatusPending,
        ),
      AppointmentStatus.waitlist => (
          colors.pending,
          colors.pendingBg,
          Symbols.hourglass_top,
          l10n.appointmentStatusWaitlist,
        ),
    };

    final pill = StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
    final m = marker;
    if (m == null) return pill;

    return Wrap(
      spacing: dimens.xs,
      runSpacing: dimens.xs / 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pill,
        AppointmentMarkerChip(marker: m, value: markerValue),
      ],
    );
  }
}

/// An additive appointment marker, rendered in its measured register.
///
/// - [AppointmentMarkerRegister.pill] (`overbooked`, `hoursChanged`) -> a
///   [StatusPill] on the status hue the UI-SPEC assigns.
/// - [AppointmentMarkerRegister.inline] (`forDependent`, `movedFrom`,
///   `movedTo`) -> an icon + `textSecondary` text row sitting on `surface`.
///   These are **not** tinted pills: `textSecondary` on `accentSoft` measures
///   4.34 / 4.40 / 4.25 in light across the three themes, all below the AA 4.5
///   floor (see [AppointmentMarker.register]).
class AppointmentMarkerChip extends StatelessWidget {
  const AppointmentMarkerChip({super.key, required this.marker, this.value});

  final AppointmentMarker marker;

  /// The interpolated name / time for markers where
  /// [AppointmentMarker.takesValue] is true.
  ///
  /// `null` is a **legitimate, intentional** call — not an error. Some surfaces
  /// must not disclose the value: a masked list row carries no dependent name,
  /// and a row rendered for a caller with no read on the linked appointment
  /// carries no previous time. Those render the generic label ("For a
  /// dependent" / "Moved to a new time") — every one of which is a TRUE
  /// statement, never a placeholder or a broken "For " fragment.
  final String? value;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final v = value;

    final (fg, bg, icon, label) = switch (marker) {
      AppointmentMarker.overbooked => (
          colors.labAbnormal,
          colors.labAbnormalBg,
          Symbols.layers,
          l10n.appointmentMarkerOverbooked,
        ),
      AppointmentMarker.hoursChanged => (
          colors.pending,
          colors.pendingBg,
          Symbols.edit_calendar,
          l10n.appointmentMarkerHoursChanged,
        ),
      AppointmentMarker.forDependent => (
          colors.textSecondary,
          colors.accentSoft,
          Symbols.family_restroom,
          v == null
              ? l10n.appointmentMarkerForDependentGeneric
              : l10n.appointmentMarkerForDependent(v),
        ),
      AppointmentMarker.movedFrom => (
          colors.textSecondary,
          colors.accentSoft,
          Symbols.event_repeat,
          v == null
              ? l10n.appointmentMarkerMovedFromGeneric
              : l10n.appointmentMarkerMovedFrom(v),
        ),
      AppointmentMarker.movedTo => (
          colors.textSecondary,
          colors.accentSoft,
          Symbols.event_repeat,
          v == null
              ? l10n.appointmentMarkerMovedToGeneric
              : l10n.appointmentMarkerMovedTo(v),
        ),
    };

    switch (marker.register) {
      case AppointmentMarkerRegister.pill:
        return StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
      case AppointmentMarkerRegister.inline:
        // Icon + text directly on `surface` — no tint behind the TEXT. The
        // `accentSoft` tile the UI-SPEC names sits behind the ICON only.
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsetsDirectional.all(dimens.xs / 2),
              decoration: BoxDecoration(
                color: statusTintBg(context, fg: fg, lightTint: bg),
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Icon(icon, size: 14, color: fg),
            ),
            SizedBox(width: dimens.xs),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: fg),
              ),
            ),
          ],
        );
    }
  }
}
