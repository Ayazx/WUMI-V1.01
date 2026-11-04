import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';

/// THE appointment confirm sheet — Treatment **A · Calm Clinical**, `radiusLg`.
///
/// Extracted from `appointment_detail_screen.dart` by 07-13, because the
/// no-show confirmation needs the identical sheet and a second copy of it is
/// precisely what ENGINEERING.md §2 principle 8 / ledger **M-006** forbid (a widget
/// used in more than one place MUST be one shared widget). Cancel, reschedule
/// and no-show now share one implementation, so a fix to the overflow guard or
/// the destructive styling lands everywhere at once.
///
/// Returns `true` ONLY on the confirm tap; a scrim tap or a back gesture
/// returns null, which every caller treats as "do nothing".
///
/// [dismissLabel] is always an EXPLICIT safe wording ("Keep it" · "Not yet"),
/// never "Cancel"/"OK": on a screen whose destructive action is itself called
/// Cancel, "Cancel" means both things at once (UI-SPEC destructive-confirmation
/// table).
Future<bool?> showAppointmentConfirmSheet({
  required BuildContext context,
  required String title,
  required String body,
  required String confirmLabel,
  required String dismissLabel,
  required bool destructive,
  String? footnote,
}) {
  final colors = context.wumiColors;
  final dimens = context.wumiDimens;
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    // isScrollControlled + a scrolling body: the reschedule sheet's reassurance
    // copy is three lines and OVERFLOWED by 19px at the default test viewport —
    // i.e. it clips on a small phone, hiding part of the explanation the
    // confirmation exists to give. Caught by a widget test, not by eyeballing a
    // large emulator.
    isScrollControlled: true,
    useSafeArea: true,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.vertical(
        top: Radius.circular(dimens.radiusLg),
      ),
    ),
    builder: (sheetContext) => SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.lg,
        0,
        dimens.lg,
        dimens.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(sheetContext).textTheme.titleMedium),
          SizedBox(height: dimens.sm),
          Text(
            body,
            style: Theme.of(sheetContext)
                .textTheme
                .bodyLarge
                ?.copyWith(color: colors.textSecondary),
          ),
          if (footnote != null) ...[
            SizedBox(height: dimens.sm),
            Text(
              footnote,
              style: Theme.of(sheetContext)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ],
          SizedBox(height: dimens.lg),
          SizedBox(
            height: 52,
            child: destructive
                ? FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.labCritical,
                    ),
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    child: Text(confirmLabel),
                  )
                : FilledButton(
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    child: Text(confirmLabel),
                  ),
          ),
          SizedBox(height: dimens.sm),
          SizedBox(
            height: 48,
            child: TextButton(
              onPressed: () => Navigator.of(sheetContext).pop(false),
              child: Text(dismissLabel),
            ),
          ),
        ],
      ),
    ),
  );
}
