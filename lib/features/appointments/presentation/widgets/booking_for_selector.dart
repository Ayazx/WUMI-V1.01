import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/provider_search.dart';

/// The D7-08 "Booking for…" control (UI-SPEC surface 5).
///
/// ## The DF-76 honesty rule, implemented rather than cited
///
/// With no active relationships this renders a **static, non-tappable label**
/// with **no chevron** — not a dropdown holding a single option. A control that
/// looks like a choice and is not one costs the patient a tap to learn nothing,
/// and it advertises access ("you can book for someone") that this account does
/// not have.
///
/// An INACTIVE relationship is not listed at all — never listed-and-disabled, for
/// the same reason. That filtering happens server-side in
/// `api_list_booking_subjects`, which asks `authz.has_patient_access` rather than
/// re-implementing the rule.
///
/// ## Why it never shows a spinner
///
/// UI-SPEC surface 5: *"the control shows 'Booking for: You' immediately — never
/// a spinner in a control this small."* While [subjects] is still loading the
/// control renders the self label, because that option is true for every patient
/// regardless of what the read returns. If the read then FAILS, the control keeps
/// saying that and adds a quiet retry line — a failure to load dependents does
/// not make booking for yourself untrue.
class BookingForSelector extends StatelessWidget {
  const BookingForSelector({
    super.key,
    required this.subjects,
    required this.selected,
    required this.onSelected,
    this.failed = false,
    this.onRetry,
  }) : assert(
         !failed || onRetry != null,
         'A caller that can report `failed: true` must supply `onRetry` — the '
         'failure line is the only recovery path and its copy commands a tap.',
       );

  /// The options, or null while the read is in flight / after it failed.
  final List<BookingSubject>? subjects;

  /// The chosen subject, or null when it is the caller themselves (or unknown).
  final BookingSubject? selected;

  final ValueChanged<BookingSubject> onSelected;

  /// True when the subject read failed. The control still renders; only the
  /// quiet retry line is added.
  final bool failed;

  /// Re-runs the subject read. REQUIRED whenever [failed] can be true (asserted
  /// in the constructor) — the retry line is the only recovery path from a
  /// failed dependent read, and its copy ends "Tap to retry."
  final VoidCallback? onRetry;

  /// The label for [subject], falling back to the relationship word when the
  /// patient record carries no name. Never a fabricated name.
  static String labelFor(AppLocalizations l10n, BookingSubject subject) {
    if (subject.isSelf) return l10n.bookingForYou;
    final name = subject.label;
    final relationship = subject.relationship;
    if (name != null && relationship != null) {
      return l10n.bookingForOption(name, relationship);
    }
    if (name != null) return name;
    if (relationship != null) {
      return l10n.bookingForUnnamedDependent(relationship);
    }
    return l10n.bookingForUnnamedDependent('');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final options = subjects ?? const <BookingSubject>[];
    // "Live" means there is a genuine CHOICE — at least one dependent alongside
    // the self row. One option is not a choice.
    final isLive = options.length > 1;

    final currentLabel = selected == null
        ? l10n.bookingForYou
        : labelFor(l10n, selected!);

    final Widget control = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Icon(Symbols.family_restroom, size: 20, color: colors.textSecondary),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              isLive
                  ? l10n.bookingForLabel(currentLabel)
                  : l10n.bookingForStatic,
              style: theme.textTheme.bodyLarge,
            ),
          ),
          // The chevron is the affordance. It is ABSENT when there is nothing to
          // choose — that absence is the honesty, so it must not be drawn
          // disabled-but-present.
          if (isLive)
            Icon(Symbols.expand_more, size: 20, color: colors.textSecondary),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isLive)
          Semantics(
            button: true,
            label: l10n.bookingForLabel(currentLabel),
            excludeSemantics: true,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(dimens.radiusMd),
                onTap: () => _pick(context, l10n, options),
                child: control,
              ),
            ),
          )
        else
          Semantics(label: l10n.bookingForStatic, child: control),
        if (failed && onRetry != null) ...[
          SizedBox(height: dimens.xs),
          // The failure is stated where it happened and is recoverable in place.
          // It never blocks: booking for yourself is still true.
          //
          // A `TextButton.icon`, NOT the bare InkWell over caption text this used
          // to be. That version was ~24dp tall (a bodySmall line box + `xs` of
          // padding either side) — half the project's own 48dp QUAL-01 / WCAG
          // 2.5.5 floor, which this same file honours 50 lines up on the control
          // itself — and it carried no button semantics at all, so a screen
          // reader announced the sole recovery affordance for a failed read as
          // plain text. `TextButton` brings the padded ≥48dp target and the
          // button role for free, and it matches the affordance register the rest
          // of this feature uses.
          //
          // Gated on `onRetry != null` as well as `failed`: the copy ends "Tap to
          // retry.", so rendering it without a callback would instruct a tap that
          // does nothing. The constructor asserts the pair, so a caller that can
          // fail cannot silently drop the recovery path either.
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
              ),
              icon: const Icon(Symbols.refresh, size: 18),
              // `bodySmall` carries its OWN colour token, which would win over
              // the button's `foregroundColor` and leave a secondary icon beside
              // a primary label. Re-apply `textSecondary` so the quiet caption
              // register the bare Text had is preserved exactly.
              label: Text(
                l10n.bookingForError,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pick(
    BuildContext context,
    AppLocalizations l10n,
    List<BookingSubject> options,
  ) async {
    final dimens = context.wumiDimens;
    final chosen = await showModalBottomSheet<BookingSubject>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusLg),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                dimens.md,
                0,
                dimens.md,
                dimens.sm,
              ),
              child: Text(
                l10n.bookingForSheetTitle,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            for (final option in options)
              ListTile(
                minTileHeight: 48,
                leading: Icon(
                  option.isSelf ? Symbols.person : Symbols.family_restroom,
                ),
                title: Text(labelFor(l10n, option)),
                selected: option.patientId == selected?.patientId,
                onTap: () => Navigator.of(sheetContext).pop(option),
              ),
            SizedBox(height: dimens.md),
          ],
        ),
      ),
    );
    if (chosen != null) onSelected(chosen);
  }
}
