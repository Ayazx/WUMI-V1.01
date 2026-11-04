import '../../../core/l10n/app_date_format.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/trend_series.dart';
import '../providers/trends_provider.dart';
import 'trend_chart.dart';

/// The Health-tab **Trends hub** (PAT-03, UI-SPEC §4) — the founder-locked
/// **"Sky Glass"** layout: ONE scrolling screen with a vitals grid on top,
/// scrolling into the featured metric's full detail (a big gradient-area chart
/// with a dot on every reading, out-of-range points marked by SHAPE, a seeded
/// reference band, tap-a-point-for-value, a 1W/1M/3M/1Y range control, low/avg/
/// high stats, and a Readings list).
///
/// Glass scope (UI-SPEC §Glass scope): the frosted `BackdropFilter` cards are
/// used ONLY on THIS page; every other surface stays solid Warm-Depth. The glass
/// degrades to a semi-opaque fallback under reduced-motion / low-end (a modest
/// blur sigma otherwise). The top bar is a calm blended surface — NEVER the
/// bright dark-mode cyan (the app-bar rule).
class TrendsHubScreen extends ConsumerWidget {
  const TrendsHubScreen({super.key, this.initialMetricCode});

  /// When set (the `:metric` deep-link), the hub features that metric once its
  /// grid loads (falls back to the first metric if the code is unknown).
  final String? initialMetricCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final asyncState = ref.watch(trendsProvider);

    // Sky-Glass gradient ends, derived from theme tokens (never raw hex) — a calm
    // soft-sky wash (UI-SPEC §4), NOT the bold cyan Vault hero. Reduced-motion /
    // low-end degrades to a flat token surface (QUAL-02 perf rule).
    final Color gStart;
    final Color gEnd;
    if (isDark) {
      gStart = AppColorTokens.skyDarkPrimaryDark;
      gEnd = AppColorTokens.skyDarkBackground;
    } else {
      gStart = colors.primary.withValues(alpha: 0.08);
      gEnd = AppColorTokens.skyBackground;
    }
    final background = reduceMotion
        ? BoxDecoration(
            color: isDark
                ? AppColorTokens.skyDarkBackground
                : AppColorTokens.skyBackground,
          )
        : BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [gStart, gEnd],
            ),
          );

    // Feature the deep-linked metric once the grid is available (post-frame so
    // we don't mutate the notifier during build).
    if (initialMetricCode != null && asyncState.hasValue) {
      final state = asyncState.value!;
      if (state.selectedMetric?.codeCode != initialMetricCode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ref
              .read(trendsProvider.notifier)
              .selectMetricByCode(
                initialMetricCode!,
                errorMessage: l10n.trendsSeriesError,
              );
        });
      }
    }

    return Scaffold(
      // A calm blended top — no cyan slab (the app-bar rule). Transparent bar
      // over the gradient background.
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(l10n.trendsTitle),
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: background,
        child: SafeArea(
          child: asyncState.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => _TrendsError(l10n: l10n, ref: ref),
            data: (state) =>
                _TrendsBody(state: state, reduceMotion: reduceMotion),
          ),
        ),
      ),
    );
  }
}

/// The error state (UI-SPEC §4): the specific load-error copy + a Retry button.
class _TrendsError extends StatelessWidget {
  const _TrendsError({required this.l10n, required this.ref});

  final AppLocalizations l10n;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.trendsLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.invalidate(trendsProvider),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.trendsRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendsBody extends StatelessWidget {
  const _TrendsBody({required this.state, required this.reduceMotion});

  final TrendsState state;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    // Insufficient-data state (no metric has ≥2 same-unit readings yet).
    if (!state.hasMetrics) {
      return _TrendsEmpty(l10n: l10n);
    }

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trendsVitalsHeading,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          _VitalsGrid(state: state, reduceMotion: reduceMotion),
          SizedBox(height: dimens.lg),
          if (state.selectedMetric != null)
            _FeaturedDetail(state: state, reduceMotion: reduceMotion),
        ],
      ),
    );
  }
}

/// The first-run insufficient-data state (UI-SPEC §4 Copywriting, verbatim).
class _TrendsEmpty extends StatelessWidget {
  const _TrendsEmpty({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.monitoring, size: 64, color: colors.primary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.trendsEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              l10n.trendsEmptyBody,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A frosted-glass card SCOPED to the trends hub (UI-SPEC §Glass scope). Under
/// reduced-motion / low-end it drops the `BackdropFilter` and renders a
/// semi-opaque surface instead (a modest blur sigma otherwise) — AA preserved.
class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child, required this.reduceMotion});

  final Widget child;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colorScheme = Theme.of(context).colorScheme;
    final colors = context.wumiColors;

    final radius = BorderRadius.circular(dimens.radiusLg);
    final border = Border.all(color: colors.border.withValues(alpha: 0.6));

    if (reduceMotion) {
      // Flat semi-opaque fallback (no blur) — legible + cheap on low-end.
      return Container(
        decoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.92),
          borderRadius: radius,
          border: border,
        ),
        child: _inkSurface(child),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            color: colorScheme.surface.withValues(alpha: 0.72),
            borderRadius: radius,
            border: border,
          ),
          child: _inkSurface(child),
        ),
      ),
    );
  }

  /// The card's own ink surface — required in BOTH branches.
  ///
  /// `_VitalCard` puts an [InkWell] directly inside this Container, and there is
  /// no [Material] anywhere in the chain above it (`_GlassCard` → `ClipRRect` →
  /// `BackdropFilter` → `Container`; neither the `GridView` nor the
  /// `SingleChildScrollView` introduces one). The nearest Material ancestor was
  /// therefore the Scaffold's, and `_RenderInkFeatures` paints its splashes
  /// BEFORE its child — so the ripple landed underneath the body's opaque
  /// gradient Container and was never visible at all. A transparency Material
  /// here gives the ink a host on TOP of the glass fill without painting any
  /// colour of its own. Same pattern as `timeline_screen`'s `_EntryRow`.
  Widget _inkSurface(Widget child) =>
      Material(type: MaterialType.transparency, child: child);
}

/// The vitals grid (UI-SPEC §4): each card = a dot-free sparkline + latest value
/// + unit + a D3-33 out-of-range status chip when the latest reading is out of
/// band. Tapping a card features that metric's full detail below.
class _VitalsGrid extends ConsumerWidget {
  const _VitalsGrid({required this.state, required this.reduceMotion});

  final TrendsState state;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dimens = context.wumiDimens;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.zero,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        mainAxisSpacing: dimens.sm,
        crossAxisSpacing: dimens.sm,
        // 1.25, not the original 1.5: the metric NAME now wraps to a second
        // line instead of ellipsizing (a metric name is analyte identity, and
        // the founder rule is that identity is never truncated), and the tile
        // has to be tall enough to hold that line or the card's flex sparkline
        // is squeezed past zero into a vertical RenderFlex overflow.
        // Worked at the 360dp reference width: cross extent 328 → 2 columns →
        // tile 160 wide; at 1.25 that is 128 tall, minus the glass border (2)
        // and the card's `md` padding (32) = 94dp of content. Two lines of
        // labelLarge (19.1 each) + xs + the value row (27.5) + xs = 73.6,
        // leaving the sparkline ~20dp. At 1.5 the same content needed 73.6 of
        // 72.67 and overflowed.
        childAspectRatio: 1.25,
      ),
      itemCount: state.summaries.length,
      itemBuilder: (context, i) {
        final metric = state.summaries[i];
        return _VitalCard(
          metric: metric,
          selected: metric.codeCode == state.selectedMetric?.codeCode,
          reduceMotion: reduceMotion,
        );
      },
    );
  }
}

class _VitalCard extends ConsumerWidget {
  const _VitalCard({
    required this.metric,
    required this.selected,
    required this.reduceMotion,
  });

  final TrendSummary metric;
  final bool selected;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return _GlassCard(
      reduceMotion: reduceMotion,
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        onTap: () => ref
            .read(trendsProvider.notifier)
            .selectMetric(metric, errorMessage: l10n.trendsSeriesError),
        child: Container(
          padding: EdgeInsetsDirectional.all(dimens.md),
          decoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(dimens.radiusLg),
                  border: Border.all(color: colors.primary, width: 2),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    // Two lines, wrapping at spaces. The out-of-range marker
                    // used to be a WORDED chip here — an intrinsic-width,
                    // non-flex sibling measured before this Expanded, which on
                    // a 160dp tile left the name ~28dp: "Systolic blood
                    // pressure" rendered as "Sy…" on exactly the cards a
                    // patient most needs to identify. `maxLines: 2` is the
                    // no-overflow guard for the tile's fixed main-axis extent
                    // (see `_VitalsGrid`'s childAspectRatio), not the intended
                    // degradation — with the marker down to a 16dp glyph the
                    // column now holds ~110dp per line, enough for every
                    // seeded metric name.
                    child: Text(
                      metric.codeDisplay,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  if (metric.latestOutOfBand) ...[
                    SizedBox(width: dimens.xs),
                    // Icon-only, deliberately: the worded pill cost ~98dp of a
                    // ~126dp content box. The warning triangle is a SHAPE, so
                    // WCAG 1.4.1 is satisfied without colour alone, and the
                    // wording survives for both screen readers (Semantics) and
                    // sighted users (long-press tooltip). `excludeFromSemantics`
                    // keeps the tooltip from announcing the label a second time.
                    Semantics(
                      label: l10n.trendsOutOfRange,
                      child: Tooltip(
                        message: l10n.trendsOutOfRange,
                        excludeFromSemantics: true,
                        child: Icon(
                          Symbols.warning,
                          size: 16,
                          color: colors.labAbnormal,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: dimens.xs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  // The VALUE stays non-flex so the number itself can never be
                  // clipped or shrunk; the UNIT yields instead. Without this
                  // neither Text could degrade at all, so a wide value+unit
                  // pair (a 320dp handset, or Android's font-size setting,
                  // which this app never clamps) painted a RenderFlex stripe
                  // over a clinical reading rather than ellipsizing.
                  Text(
                    _formatValue(metric.latestValue),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Flexible(
                    child: Text(
                      metric.valueUnit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: dimens.xs),
              // A real DOT-FREE sparkline from the metric's own recent readings
              // (loaded in the same api_get_my_trends round-trip — never a stub).
              // Dots appear only in the opened detail (UI-SPEC §4).
              Expanded(
                child: TrendChart(
                  series: metric.sparkSeries,
                  dots: false,
                  height: double.infinity,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The out-of-range marker used to be a private `_OutOfRangeChip` here: the
// shared `StatusPill`'s tree line for line, minus the `Flexible`/ellipsis and
// minus the mode-adaptive tint — it painted `labAbnormal.withValues(alpha:
// 0.16)` in BOTH modes, which is the pre-DF-71 pattern the project measured at
// ~4.2:1 against a 4.5 AA floor. It was also the intrinsic-width block that
// starved the metric name beside it, so both defects are one fix.
//
// The WORDED pill did not disappear — it moved DOWN, to `_FeaturedDetail`,
// where a full card width holds it comfortably, and it is now the shared
// `StatusPill` rather than a per-file copy. The 160dp grid tile keeps the same
// meaning as a 16dp warning glyph with the wording on its tooltip + semantics
// label, because at that width the words and the analyte name cannot both fit
// and the analyte name is the one the founder rule says never yields.

/// The featured metric's full detail (UI-SPEC §4): the big chart (dot on every
/// reading, band, out-of-range shape, tap-value), a range control, low/avg/high
/// stats, and a Readings list. Its own loading/error states (the grid stays up).
class _FeaturedDetail extends ConsumerWidget {
  const _FeaturedDetail({required this.state, required this.reduceMotion});

  final TrendsState state;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final metric = state.selectedMetric!;

    return _GlassCard(
      reduceMotion: reduceMotion,
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              metric.codeDisplay,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              metric.valueUnit,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            // The WORDED out-of-range status (UI-SPEC §4), on the surface that
            // actually has room for it: the detail card is the full body width,
            // where the pill costs nothing that the metric name needs. The
            // shared `StatusPill` — not a per-file copy — so the D3-33 fg/tint
            // PAIR and the mode-adaptive dark treatment come from one place.
            if (metric.latestOutOfBand) ...[
              SizedBox(height: dimens.sm),
              StatusPill(
                label: l10n.trendsOutOfRange,
                fg: colors.labAbnormal,
                lightTint: colors.labAbnormalBg,
                icon: Symbols.warning,
              ),
            ],
            SizedBox(height: dimens.md),

            if (state.seriesLoading)
              Padding(
                padding: EdgeInsetsDirectional.all(dimens.xl),
                child: const Center(child: CircularProgressIndicator()),
              )
            else if (state.seriesError != null)
              _DetailInline(
                message: state.seriesError!,
                icon: Symbols.error,
                onRetry: () => ref
                    .read(trendsProvider.notifier)
                    .selectMetric(metric, errorMessage: l10n.trendsSeriesError),
                retryLabel: l10n.trendsRetry,
              )
            else if (state.series != null)
              _DetailChart(series: _windowed(state), range: state.range)
            else
              const SizedBox.shrink(),

            SizedBox(height: dimens.md),
            _RangeControl(range: state.range),
            if (state.series != null) ...[
              SizedBox(height: dimens.md),
              _StatsRow(series: state.series!),
              SizedBox(height: dimens.md),
              _ReadingsList(series: _windowed(state)),
            ],
          ],
        ),
      ),
    );
  }

  /// The series windowed to the active range (client-side — UI-SPEC §4 range
  /// control changes the view, never re-queries). If windowing would leave < 2
  /// points the full series is kept (a range that hides the trend is unhelpful).
  TrendSeries _windowed(TrendsState state) {
    final series = state.series!;
    final cutoff = DateTime.now().subtract(Duration(days: state.range.days));
    final kept = series.points
        .where((p) => p.occurredAt == null || !p.occurredAt!.isBefore(cutoff))
        .toList(growable: false);
    if (kept.length < 2) return series;
    return TrendSeries(
      codeCode: series.codeCode,
      valueUnit: series.valueUnit,
      points: kept,
      normalLow: series.normalLow,
      normalHigh: series.normalHigh,
      low: series.low,
      avg: series.avg,
      high: series.high,
    );
  }
}

/// The detail chart or its own insufficient-data note (a windowed series may
/// still be too sparse to plot).
class _DetailChart extends StatelessWidget {
  const _DetailChart({required this.series, required this.range});

  final TrendSeries series;
  final TrendRange range;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    if (series.plottablePoints.length < 2) {
      return Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: dimens.lg),
        child: Text(
          l10n.trendsEmptyBody,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
      );
    }
    return TrendChart(series: series, dots: true);
  }
}

/// The 1W/1M/3M/1Y range control (UI-SPEC §4) — selected segment = `primary`.
class _RangeControl extends ConsumerWidget {
  const _RangeControl({required this.range});

  final TrendRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    String label(TrendRange r) => switch (r) {
      TrendRange.week => l10n.trendsRangeWeek,
      TrendRange.month => l10n.trendsRangeMonth,
      TrendRange.threeMonths => l10n.trendsRangeThreeMonths,
      TrendRange.year => l10n.trendsRangeYear,
    };

    return Semantics(
      label: l10n.trendsRangeLabel,
      child: SegmentedButton<TrendRange>(
        showSelectedIcon: false,
        segments: [
          for (final r in TrendRange.values)
            ButtonSegment(value: r, label: Text(label(r))),
        ],
        selected: {range},
        onSelectionChanged: (sel) =>
            ref.read(trendsProvider.notifier).setRange(sel.first),
      ),
    );
  }
}

/// The low / avg / high stats row (UI-SPEC §4). Icon + label + value; the values
/// are the full-series aggregates the RPC computed.
class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Row(
      children: [
        Expanded(
          child: _Stat(
            label: l10n.trendsStatLow,
            value: series.low,
            unit: series.valueUnit,
          ),
        ),
        SizedBox(width: dimens.sm),
        Expanded(
          child: _Stat(
            label: l10n.trendsStatAvg,
            value: series.avg,
            unit: series.valueUnit,
          ),
        ),
        SizedBox(width: dimens.sm),
        Expanded(
          child: _Stat(
            label: l10n.trendsStatHigh,
            value: series.high,
            unit: series.valueUnit,
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.unit});

  final String label;
  final double? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.sm),
      decoration: BoxDecoration(
        color: colors.accentSoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.xs / 2),
          Text(
            value == null ? '—' : _formatValue(value!),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The Readings list (UI-SPEC §4): every reading as value · date, newest first.
class _ReadingsList extends StatelessWidget {
  const _ReadingsList({required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final fmt = AppDateFormat.of('d MMM yyyy');

    // Newest first for the list (the chart plots oldest→newest; the list reads
    // most-recent first, matching the timeline).
    final rows = series.points.reversed.toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.trendsReadingsHeading,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        for (final p in rows)
          Padding(
            padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xs),
            child: Row(
              children: [
                Icon(Symbols.circle, size: 8, color: colors.primary),
                SizedBox(width: dimens.sm),
                Text(
                  '${_formatValue(p.value)} ${series.valueUnit}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const Spacer(),
                Text(
                  p.occurredAt == null
                      ? l10n.trendsNoDate
                      : fmt.format(p.occurredAt!),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DetailInline extends StatelessWidget {
  const _DetailInline({
    required this.message,
    required this.icon,
    required this.onRetry,
    required this.retryLabel,
  });

  final String message;
  final IconData icon;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: colors.labCritical),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.labCritical),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Symbols.refresh),
          label: Text(retryLabel),
        ),
      ],
    );
  }
}

String _formatValue(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
