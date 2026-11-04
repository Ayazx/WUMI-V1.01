import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import 'advisory_notice_card.dart';

/// WHY a staff member is booking over a window the published grid does not
/// offer. Two genuinely different cases, and the founder approved splitting them.
///
/// My first mockup conflated them; the founder accepted the split at the design
/// gate (07-DESIGN-GATE finding 5). They are different paths and the receptionist
/// needs to know which one they are on:
enum OverbookCase {
  /// Another patient already holds this exact window. The `…0114` EXCLUDE
  /// constraint is what would refuse it.
  slotOccupied,

  /// The practitioner publishes no hours at this time at all — a closed day, a
  /// holiday override, or simply outside the template. `authz.is_bookable_window`
  /// is what would refuse it.
  outsideOpenTimes,
}

/// The CODED reasons, in the UI-SPEC's own order.
///
/// ## Why a coded picker and not a typed box (D6-44, the shipped precedent)
///
/// A mandatory free-text box is slower to fill, produces data nobody can search,
/// and — measured on the Phase-6 surface that tried it — gets filled with ".".
/// A short curated list plus an OPTIONAL note is the project pattern, and the
/// founder re-confirmed it at the gate.
///
/// The token is what reaches `api_book_appointment`'s `p_overbook_reason` and
/// therefore what lands in the audit log, so it is a STABLE identifier and never
/// the localized label — a reason recorded in English today must still be
/// findable after the app ships in Urdu.
enum OverbookReason {
  emergency('emergency'),
  travelledFar('travelled_far'),
  doctorApproved('doctor_approved'),
  sameDayFollowUp('same_day_follow_up'),
  clinicRequested('clinic_requested'),
  other('other');

  const OverbookReason(this.wireValue);

  /// The token stored on the appointment row and written to `authz.audit_log`.
  final String wireValue;
}

/// What the sheet returns on Confirm.
class OverbookDecision {
  const OverbookDecision({required this.reason, this.note});

  final OverbookReason reason;

  /// The OPTIONAL free-text addition. Null when the staff member typed nothing,
  /// which is the common and entirely acceptable case.
  final String? note;

  /// What `p_overbook_reason` receives: the coded token, plus the note when
  /// there is one.
  ///
  /// The token comes FIRST and is always present, so the column stays queryable
  /// (`… LIKE 'emergency%'`) no matter what free text follows — the whole point
  /// of choosing a coded picker over a typed box.
  String get wireValue {
    final trimmed = note?.trim();
    if (trimmed == null || trimmed.isEmpty) return reason.wireValue;
    return '${reason.wireValue}: $trimmed';
  }
}

/// A stored `appointments.overbook_reason`, decoded back into its coded reason
/// and optional note — the exact inverse of [OverbookDecision.wireValue].
///
/// Lives here, beside the writer, so the two halves of the format cannot drift:
/// a change to `wireValue` that is not mirrored here fails this file's tests
/// rather than silently rendering a raw token to a clinician.
class RecordedOverbookReason {
  const RecordedOverbookReason({required this.reason, this.note});

  final OverbookReason reason;

  /// The free-text half, when the staff member typed one.
  final String? note;

  /// Decodes a stored column value, or null when there is nothing recorded.
  ///
  /// An UNRECOGNISED token degrades to [OverbookReason.other] carrying the
  /// WHOLE stored string as the note. Rows written before the coded picker
  /// (07-13's free-text era — `supabase/tests/…` still seeds one) and rows
  /// written by a future client therefore still show a clinician the recorded
  /// words. Dropping them because the token moved on would lose the only
  /// record of WHY someone was fitted in.
  static RecordedOverbookReason? tryParse(String? stored) {
    final trimmed = stored?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;

    final split = trimmed.indexOf(':');
    final token = split == -1 ? trimmed : trimmed.substring(0, split);
    final rest = split == -1 ? '' : trimmed.substring(split + 1).trim();

    for (final reason in OverbookReason.values) {
      if (reason.wireValue == token) {
        return RecordedOverbookReason(
          reason: reason,
          note: rest.isEmpty ? null : rest,
        );
      }
    }
    return RecordedOverbookReason(
      reason: OverbookReason.other,
      note: trimmed,
    );
  }
}

/// The localized label for a coded reason, as the PICKER states it.
///
/// Shared rather than copied: the sheet offers these as choices and the staff
/// rail reads them back, and a second private copy is exactly the duplication
/// `priority_chip.dart` documents as the reason DF-90 existed.
String overbookReasonLabel(AppLocalizations l10n, OverbookReason reason) =>
    switch (reason) {
      OverbookReason.emergency => l10n.overbookReasonEmergency,
      OverbookReason.travelledFar => l10n.overbookReasonTravelledFar,
      OverbookReason.doctorApproved => l10n.overbookReasonDoctorApproved,
      OverbookReason.sameDayFollowUp => l10n.overbookReasonSameDayFollowUp,
      OverbookReason.clinicRequested => l10n.overbookReasonClinicRequested,
      OverbookReason.other => l10n.overbookReasonOther,
    };

/// The same reason as a RECORDED fact rather than an offered choice.
///
/// Differs from [overbookReasonLabel] in exactly one arm: `other` is offered as
/// "Other (add a note)" — an instruction — which is wrong on a read-only rail
/// where there is nothing to add.
String recordedOverbookReasonLabel(
  AppLocalizations l10n,
  OverbookReason reason,
) => reason == OverbookReason.other
    ? l10n.overbookReasonOtherRecorded
    : overbookReasonLabel(l10n, reason);

/// Opens the force-overbook capture (UI-SPEC surface 12, D7-05). Returns null
/// if the staff member backed out.
Future<OverbookDecision?> showOverbookReasonSheet({
  required BuildContext context,
  required OverbookCase overbookCase,
  required String whenLine,
}) {
  final dimens = context.wumiDimens;
  return showModalBottomSheet<OverbookDecision>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(dimens.radiusLg)),
    ),
    builder: (sheetContext) => _OverbookReasonSheet(
      overbookCase: overbookCase,
      whenLine: whenLine,
    ),
  );
}

class _OverbookReasonSheet extends StatefulWidget {
  const _OverbookReasonSheet({
    required this.overbookCase,
    required this.whenLine,
  });

  final OverbookCase overbookCase;

  /// The window being booked over, already rendered in the FACILITY's zone by
  /// the shared formatter. This widget never formats a time itself.
  final String whenLine;

  @override
  State<_OverbookReasonSheet> createState() => _OverbookReasonSheetState();
}

class _OverbookReasonSheetState extends State<_OverbookReasonSheet> {
  OverbookReason? _reason;
  final TextEditingController _note = TextEditingController();

  /// Set when the staff member taps Confirm while it is still gated. The
  /// Phase-6 gated-CTA pattern: a disabled primary action must SAY why, never
  /// silently do nothing.
  bool _showGateReason = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _canConfirm => _reason != null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final (title, body, pill) = switch (widget.overbookCase) {
      OverbookCase.slotOccupied => (
          l10n.overbookOccupiedTitle,
          l10n.overbookOccupiedBody(widget.whenLine),
          l10n.overbookOccupiedPill,
        ),
      OverbookCase.outsideOpenTimes => (
          l10n.overbookClosedTitle,
          l10n.overbookClosedBody(widget.whenLine),
          l10n.overbookClosedPill,
        ),
    };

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
            // The SHARED advisory card (M-006). Plain `surface` + a 1px status
            // border + the shared pill — never a 0.14 tint wash, which the
            // design gate MEASURED at 4.19:1 and which fails AA.
            AdvisoryNoticeCard(
              title: title,
              body: body,
              pillLabel: pill,
              pillIcon: Symbols.event_busy,
              // Recorded in the audit log, and the card says so. An action that
              // is written down should say it is being written down.
              footnote: l10n.overbookAuditNote,
            ),
            SizedBox(height: dimens.md),
            Text(l10n.overbookPickerHeader, style: theme.textTheme.titleMedium),
            SizedBox(height: dimens.sm),
            // A hand-built single-select row rather than `RadioListTile`:
            // its `groupValue`/`onChanged` pair is deprecated in this Flutter
            // (it wants a `RadioGroup` ancestor), and the replacement would add
            // an inherited widget for six options. This keeps the ≥48dp target
            // explicit and the selection state in one place.
            for (final reason in OverbookReason.values)
              _ReasonOption(
                label: overbookReasonLabel(l10n, reason),
                selected: _reason == reason,
                onTap: () => setState(() {
                  _reason = reason;
                  _showGateReason = false;
                }),
              ),
            SizedBox(height: dimens.sm),
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.overbookNoteLabel,
              ),
            ),
            if (_showGateReason) ...[
              SizedBox(height: dimens.sm),
              Text(
                l10n.overbookGateReason,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.labCritical),
              ),
            ],
            SizedBox(height: dimens.md),
            // The disabled Confirm still has to ANSWER a tap. A bare
            // `onPressed: null` swallows the gesture entirely, which reads as a
            // broken button — so the gate is wrapped in a tappable region that
            // reveals the reason, and the button itself carries the disabled
            // styling. This is the Phase-6 gated-CTA pattern.
            Semantics(
              button: true,
              enabled: _canConfirm,
              label: l10n.overbookConfirmCta,
              hint: _canConfirm ? null : l10n.overbookGateReason,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _canConfirm
                    ? null
                    : () => setState(() => _showGateReason = true),
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    // `primary`, NEVER errorRed. Overbooking is AUTHORISED, not
                    // destructive — the staff member is exercising a right the
                    // server grants them, and styling it as damage would be a
                    // lie about what is happening (UI-SPEC surface 12).
                    onPressed: !_canConfirm
                        ? null
                        : () => Navigator.of(context).pop(
                              OverbookDecision(
                                reason: _reason!,
                                note: _note.text.trim().isEmpty
                                    ? null
                                    : _note.text.trim(),
                              ),
                            ),
                    child: Text(l10n.overbookConfirmCta),
                  ),
                ),
              ),
            ),
            SizedBox(height: dimens.sm),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.overbookDismiss),
            ),
          ],
        ),
      ),
    );
  }

}

/// One coded reason, as a ≥48dp single-select row.
///
/// The selected state is carried by the ICON SHAPE as well as by colour
/// (`radio_button_checked` vs `radio_button_unchecked`), so it survives WCAG
/// 1.4.1 — colour is never the only signal.
class _ReasonOption extends StatelessWidget {
  const _ReasonOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.xs,
            vertical: dimens.xs,
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Symbols.radio_button_checked
                    : Symbols.radio_button_unchecked,
                size: 22,
                color: selected ? colors.primary : colors.textSecondary,
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
