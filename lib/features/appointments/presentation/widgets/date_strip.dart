import 'package:flutter/material.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';

/// The 14-day rolling date strip (UI-SPEC surface 4 · component contract).
///
/// ## The one binding gate finding this widget exists to honour
///
/// **An unavailable square is dimmed with the `textSecondary` TOKEN, never with
/// `opacity`.** 07-DESIGN-GATE finding #2 caught exactly that in the founder's
/// own mockup: opacity multiplies against whatever is behind it and drifts per
/// surface, while `textSecondary` is AA-guarded by
/// `test/core/theme/text_secondary_contrast_test.dart`. There is no `Opacity`
/// and no `withValues(alpha:)` on any label below.
///
/// ## Why an unavailable day is non-selectable rather than selectable-and-empty
///
/// The spec's words are "dimmed, non-selectable, and semantically labelled —
/// never a silently-dead tap". A square that accepts the tap and then shows an
/// empty list has spent the patient's attention to tell them nothing; the
/// `Semantics` label says "no times" up front, which is also the only way a
/// screen-reader user learns it, since dimming is a visual-only signal.
///
/// ## What a "day" is here
///
/// Every entry in [days] is a `DateTime.utc(y, m, d)` **identity token** for a
/// FACILITY-local calendar date — never an instant. It is formatted with
/// `AppDateFormat` directly from those y/m/d fields and never converted through a
/// zone, because converting a date is the classic off-by-one (Time contract § 3
/// rule 3).
///
/// ## The fixed 76×56 box is a FLOOR, not a cap
///
/// Both dimensions are multiplied by [_scale] so the square grows with the
/// user's font size instead of clipping its own content. See the `SizedBox`
/// comments below for the measurements.
class DateStrip extends StatelessWidget {
  const DateStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.today,
    required this.unavailable,
    required this.onSelected,
  });

  /// The calendar days to render, ascending.
  final List<DateTime> days;

  /// The currently selected day, or null before one is chosen.
  final DateTime? selected;

  /// The FACILITY's own today — the square that carries the dot marker.
  final DateTime today;

  /// Days with no free time. Rendered dimmed, non-selectable and labelled.
  final Set<DateTime> unavailable;

  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    if (days.isEmpty) return const SizedBox.shrink();

    // The month sits ONCE in the strip header, so each square carries only the
    // weekday letter over the day number (the locked format, Time contract § 4).
    final monthLabel = AppDateFormat.of('MMMM yyyy').format(_plain(days.first));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: dimens.md,
            end: dimens.md,
            bottom: dimens.sm,
          ),
          child: Text(monthLabel, style: theme.textTheme.titleMedium),
        ),
        SizedBox(
          // 76dp is a FLOOR that grows with the user's font size, not a cap.
          //
          // A horizontal `ListView` passes a TIGHT cross-axis constraint down, so
          // every `_DateSquare` gets exactly this height with no room to grow.
          // The square's content is 15.96 + 2 + 24 + 2 + 6 ≈ 50dp at scale 1.0
          // inside 76 - 16 (vertical padding) - 2 (border) = 58dp — 8dp of
          // headroom, which is gone by scale 1.3 (a stock Pixel "Font size" step)
          // and clips the weekday and the today dot outright by scale 2.0. That is
          // a WCAG 1.4.4 AA failure on a screen this project mandates AA for.
          //
          // Scaling the BOX is the fix; a `ConstrainedBox(minHeight:)` is not —
          // a horizontal ListView needs a BOUNDED cross-axis extent, and inside
          // this Column removing the bound throws at layout.
          height: 76 * _scale(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
            itemCount: days.length,
            separatorBuilder: (_, _) => SizedBox(width: dimens.sm),
            itemBuilder: (context, index) {
              final day = days[index];
              final isSelected = selected != null && _sameDay(day, selected!);
              final isToday = _sameDay(day, today);
              final isUnavailable = unavailable.contains(day);
              return _DateSquare(
                day: day,
                isSelected: isSelected,
                isToday: isToday,
                isUnavailable: isUnavailable,
                onTap: isUnavailable ? null : () => onSelected(day),
                semanticLabel: _semanticLabel(
                  l10n,
                  day,
                  isUnavailable,
                  isToday,
                ),
                colors: colors,
                dimens: dimens,
              );
            },
          ),
        ),
      ],
    );
  }

  String _semanticLabel(
    AppLocalizations l10n,
    DateTime day,
    bool isUnavailable,
    bool isToday,
  ) {
    final long = AppDateFormat.of('EEEE, d MMMM').format(_plain(day));
    final base = isUnavailable
        ? l10n.bookDateNoneSemantic(long)
        : l10n.bookDateAvailableSemantic(long);
    // Today is announced as well as dotted: the dot is shape-and-colour, which a
    // screen reader cannot see at all.
    return isToday ? l10n.bookDateTodaySemantic(base) : base;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// The identity token's y/m/d as a plain local `DateTime`, purely so
  /// `AppDateFormat` has something to read. No zone is involved and none is
  /// applied — the value never travels anywhere.
  static DateTime _plain(DateTime day) =>
      DateTime(day.year, day.month, day.day);
}

/// The strip's text-scale multiplier for its fixed box, clamped to [max].
///
/// Clamped at both ends on purpose: never below 1.0, so the square keeps its
/// ≥48dp target and the strip's proportions at default settings; and never above
/// [max], so an accessibility scale cannot turn a 14-day strip into a wall. The
/// height cap of 1.6 leaves room for content up to roughly scale 2.2 (the box
/// grows faster than the text inside it, because the padding and the dot do not
/// scale), which covers the stock Android "Largest" setting with headroom.
double _scale(BuildContext context, {double max = 1.6}) =>
    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, max);

class _DateSquare extends StatelessWidget {
  const _DateSquare({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.isUnavailable,
    required this.onTap,
    required this.semanticLabel,
    required this.colors,
    required this.dimens,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool isUnavailable;
  final VoidCallback? onTap;
  final String semanticLabel;
  final WumiColors colors;
  final WumiDimens dimens;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plain = DateStrip._plain(day);

    // Selected = `primary` fill + `onPrimary` label (a locked, measured pairing).
    // Unavailable = the AA-guarded `textSecondary` token. Never opacity.
    final Color foreground = isSelected
        ? scheme.onPrimary
        : isUnavailable
        ? colors.textSecondary
        : scheme.onSurface;

    return Semantics(
      button: !isUnavailable,
      enabled: !isUnavailable,
      selected: isSelected,
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox(
        // ≥48dp on both axes (UI-SPEC Spacing names the date square explicitly),
        // and — like the strip's height — a FLOOR that grows with the font size
        // so a scaled day number is not squeezed. Capped tighter than the height
        // (1.3): the width only has to hold "Mon" and two digits, and a 14-day
        // horizontal strip whose squares grow as fast as its height would put
        // barely two days on screen.
        width: 56 * _scale(context, max: 1.3),
        child: Material(
          color: isSelected ? colors.primary : scheme.surface,
          borderRadius: BorderRadius.circular(dimens.radiusSm),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(dimens.radiusSm),
                border: Border.all(
                  color: isSelected ? colors.primary : colors.border,
                ),
              ),
              padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    AppDateFormat.of('E').format(plain),
                    // One line, always. "Mon" fits the square at every scale the
                    // strip allows, so this never truncates — it is insurance
                    // against a locale whose abbreviation wraps and takes the
                    // fixed-height box with it. Lossless either way: the FULL
                    // date is in the Semantics label above.
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                  SizedBox(height: dimens.xs / 2),
                  Text(
                    AppDateFormat.of('d').format(plain),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: foreground,
                    ),
                  ),
                  SizedBox(height: dimens.xs / 2),
                  // Today's marker is colour AND shape (a dot that is present or
                  // absent), never colour alone — and it is announced too.
                  SizedBox(
                    height: 6,
                    width: 6,
                    child: isToday
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? scheme.onPrimary
                                  : colors.primary,
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
