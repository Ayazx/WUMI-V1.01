import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../domain/trend_series.dart';

/// A reusable fl_chart trend line/area chart (UI-SPEC §4 "Sky Glass" chart
/// style, RESEARCH.md §Code Examples recipe VERBATIM):
///
/// - a `HorizontalRangeAnnotation` reference band (from the series' seeded
///   `normalLow`/`normalHigh`) behind the line — DECORATIVE context;
/// - a smooth gradient-area fill (primary → transparent, ~30% at top);
/// - per-point markers via `FlDotData.getDotPainter`: an out-of-range reading is
///   a distinct **SHAPE** (a square) + hue, an in-range reading a circle — shape
///   carries the meaning, never colour alone (D3-33 / WCAG 1.4.1);
/// - `LineTouchData(handleBuiltInTouches:true)` so tapping a point shows its
///   value + date (UI-SPEC §4 tap-a-point).
///
/// [dots] gates the markers: the grid sparklines render **dot-free** (dots only
/// in the opened detail — UI-SPEC §4 S4). An accessible data-table alternative
/// is provided via [Semantics] so the chart is not the only way to read the data.
///
/// Marker/band colours resolve from the theme's clinical-status semantic tokens
/// (`context.wumiColors.labNormal/labAbnormal/labCritical`) — NEVER a raw hex.
/// (The D3-33 hue finalization — the amber for `labAbnormal` — is owned by Plan
/// 03-09, which mirrors the values into `app_color_tokens.dart`; until then
/// `labAbnormal` is the muted placeholder, but the out-of-range SHAPE already
/// distinguishes those points, so this chart is correct and simply gains a
/// stronger hue when Plan 09 lands — no change needed here.)
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.series,
    this.dots = true,
    this.height,
  });

  final TrendSeries series;

  /// When false the chart is a dot-free sparkline (grid / Home). When true a dot
  /// is drawn on EVERY reading (the featured detail).
  final bool dots;

  /// Optional fixed height; defaults to a sparkline height when [dots] is false.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final points = series.plottablePoints;

    // Fewer than 2 plottable points is not a trend — render nothing chartable
    // (callers gate on the insufficient-data copy; this is a defensive guard).
    if (points.length < 2) {
      return SizedBox(height: height ?? (dots ? 220 : 48));
    }

    final refLow = series.normalLow;
    final refHigh = series.normalHigh;

    // Time is the X axis (ms since epoch); the reading value is the Y axis.
    final spots = <FlSpot>[
      for (final p in points)
        FlSpot(
          p.occurredAt!.millisecondsSinceEpoch.toDouble(),
          p.value,
        ),
    ];

    final normalHue = colors.labNormal;
    final abnormalHue = colors.labAbnormal;
    // A ~12% tint of the normal hue for the reference band (decorative).
    final normalTint = normalHue.withValues(alpha: 0.12);

    bool outOfRange(double y) {
      if (refLow == null || refHigh == null) return false;
      return y < refLow || y > refHigh;
    }

    final chart = LineChart(
      LineChartData(
        // Clip EVERYTHING (line, area, dots, and the reference band) to the plot
        // rect. fl_chart defaults to `FlClipData.none()`, so on the 44px Home
        // sparkline — whose Y-axis auto-scales tight to the data — the seeded
        // normal-range `HorizontalRangeAnnotation` spans many multiples of the
        // plot and bleeds a mint tint DOWNWARD behind the Quick-actions grid
        // (DF-61, founder on-device 2026-07-10). Clipping keeps the band inside
        // the chart everywhere it renders, with no visual regression.
        clipData: const FlClipData.all(),
        // Seeded normal-range band behind the line (D3-20). Only drawn when the
        // metric actually has a seeded band (band-less metrics chart plain).
        rangeAnnotations: RangeAnnotations(
          horizontalRangeAnnotations: [
            if (refLow != null && refHigh != null)
              HorizontalRangeAnnotation(
                y1: refLow,
                y2: refHigh,
                color: normalTint,
              ),
          ],
        ),
        titlesData: const FlTitlesData(show: false),
        gridData: FlGridData(
          show: dots,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: colors.border,
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          // Tap a point → its value + date (D3-20). Grid sparklines disable
          // touch so a tap falls through to the card's own tap handler.
          enabled: dots,
          handleBuiltInTouches: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touchedSpots) => [
              for (final ts in touchedSpots)
                LineTooltipItem(
                  '${_formatValue(ts.y)} ${series.valueUnit}\n'
                  '${AppDateFormat.of('d MMM yyyy').format(
                    DateTime.fromMillisecondsSinceEpoch(ts.x.toInt()),
                  )}',
                  Theme.of(context).textTheme.labelSmall!.copyWith(
                        color: Theme.of(context).colorScheme.onInverseSurface,
                      ),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            barWidth: 2.75,
            color: colors.primary,
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.primary.withValues(alpha: 0.30),
                  colors.primary.withValues(alpha: 0.0),
                ],
              ),
            ),
            dotData: FlDotData(
              show: dots,
              getDotPainter: (spot, pct, bar, i) {
                final oor = outOfRange(spot.y);
                // Out-of-range = a distinct SHAPE (square) + hue; in-range = a
                // white-ringed circle. The SHAPE is what conveys meaning (D3-33
                // / WCAG 1.4.1) — the hue is secondary reinforcement.
                return oor
                    ? FlDotSquarePainter(
                        size: 8,
                        color: abnormalHue,
                        strokeColor: abnormalHue,
                        strokeWidth: 0,
                      )
                    : FlDotCirclePainter(
                        radius: 3,
                        color: normalHue,
                        strokeColor: Colors.white,
                        strokeWidth: 2,
                      );
              },
            ),
          ),
        ],
      ),
    );

    return Semantics(
      // A11y (UI-SPEC §4): an accessible summary / data-table alternative to the
      // chart so it is not the only way to read the trend (QUAL-01). Screen
      // readers get the value+date list; the chart is decorative to them.
      label: _accessibleSummary(context, points),
      child: ExcludeSemantics(
        // Hard-clip at the Flutter render level (DF-61). `clipData: FlClipData.all()`
        // above is the fl_chart-idiomatic clip, but on-device it did NOT contain the
        // `HorizontalRangeAnnotation` band on the 44px Home sparkline — the mint band
        // still bled downward behind the Quick-actions grid (founder 2026-07-10). A
        // ClipRect confines ALL of the chart's painting to the SizedBox, regardless of
        // fl_chart's internal clipping.
        child: SizedBox(
          height: height ?? (dots ? 220 : 48),
          child: ClipRect(child: chart),
        ),
      ),
    );
  }

  String _accessibleSummary(BuildContext context, List<TrendPoint> points) {
    final fmt = AppDateFormat.of('d MMM yyyy');
    final readings = points
        .map((p) =>
            '${_formatValue(p.value)} ${series.valueUnit} on ${fmt.format(p.occurredAt!)}')
        .join('; ');
    return 'Trend readings: $readings';
  }

  static String _formatValue(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}
