import 'package:flutter/material.dart';

import '../theme/app_theme_extension.dart';

/// **THE** shared "nothing here" panel — a centred glyph, a title, an optional
/// explanatory body, and an optional single next-step action.
///
/// ## Why this is shared, and what it replaced
///
/// The same composition had been re-typed as a private class in five screens —
/// `_EmptyState` (book appointment), `_RailEmpty` (patient appointments),
/// `_DayEmpty` and `_Message` (provider schedule), `_AvailabilityMessage`
/// (manage availability) — and, exactly as the `_StatusChip`-eight-times lesson
/// predicts (DF-71, memory `reusable-widgets-shared`, ENGINEERING.md §2 principle 8),
/// the copies had already DRIFTED: a 40dp glyph against everyone else's 48, `sm`
/// / `xs` gaps against everyone else's `md` / `sm`, and a full-weight
/// `FilledButton` against everyone else's `FilledButton.tonal`. Three visually
/// different answers to one question, and a fix to any of them reaching only a
/// fifth of the app.
///
/// This is the ONE answer. Where the copies disagreed the MAJORITY reading wins,
/// because it is the one the founder has actually seen most: a **48dp** glyph in
/// `textSecondary`, `md` above the title and `sm` above the body, and a
/// **tonal** action — the same weight `_ErrorState` already uses, which keeps
/// "there is nothing here" quieter than the screen's own primary action.
///
/// ## What it deliberately does NOT do
///
/// * **It does not scroll.** It is a `Column`, so it composes both as a whole
///   screen body and as a child of a step's own `ListView`; a vertical
///   scrollable nested in another is handed unbounded height and throws at
///   layout. Whole-body callers wrap it in their own scroll view.
/// * **It does not choose its own copy.** No `switch` over a state enum lives
///   here — which icon/title/body a given empty means is the CALLER's knowledge,
///   and three distinct empties that read alike is the M-007 defect this project
///   already fixed once.
/// * **Nothing truncates.** No `maxLines`, no `TextOverflow` — the title and
///   body wrap.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  /// The centred glyph, rendered at 48dp in `textSecondary`.
  final IconData icon;

  /// The one-line statement of what is not here (`titleMedium`, centred).
  final String title;

  /// Optional explanation of WHY, or what to do next (`bodyMedium`,
  /// `textSecondary`, centred).
  final String? body;

  /// The single next step, or null when there genuinely is none. A tonal button
  /// with a ≥48dp target (QUAL-01).
  final ({String label, VoidCallback onPressed})? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final action = this.action;

    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xl),
      child: Column(
        children: [
          Icon(icon, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (body != null) ...[
            SizedBox(height: dimens.sm),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
          if (action != null) ...[
            SizedBox(height: dimens.md),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton.tonal(
                onPressed: action.onPressed,
                child: Text(action.label),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
