import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/auth/active_facility_provider.dart';
import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../analytics_models.dart';
import '../analytics_providers.dart';

/// Reusable interactive operational analytics dashboard powered by
/// `api_get_role_analytics` and `fl_chart`.
///
/// 100% theme-token driven (`ColorScheme` + `WumiColors`). Supports `7D / 14D /
/// 30D` window switching, interactive `LineChart` + `BarChart` tooltips,
/// responsive 2-column KPI grid with tabular figures, and reduced-motion-safe
/// [WumiAnimatedEntrance].
class RoleAnalyticsPanel extends ConsumerStatefulWidget {
  const RoleAnalyticsPanel({
    super.key,
    this.facilityId,
    required this.roleView,
    this.title,
    this.initialDays = 14,
    this.silentOnError = false,
  });

  /// Concrete facility ID. When omitted, automatically resolves from
  /// [activeFacilityProvider] (rendering nothing if no facility is selected).
  final String? facilityId;

  /// One of `clinic`, `doctor`, `lab`, `pharmacy`, `front_desk`.
  final String roleView;

  /// Optional custom heading.
  final String? title;

  /// Initial lookback window (`7`, `14`, or `30`).
  final int initialDays;

  /// When true (e.g. embedded in a role home screen), swallows transient or
  /// un-mocked test provider errors cleanly instead of rendering an error box.
  final bool silentOnError;

  @override
  ConsumerState<RoleAnalyticsPanel> createState() => _RoleAnalyticsPanelState();
}

class _RoleAnalyticsPanelState extends ConsumerState<RoleAnalyticsPanel> {
  late int _days;

  @override
  void initState() {
    super.initState();
    _days = const [7, 14, 30].contains(widget.initialDays)
        ? widget.initialDays
        : 14;
  }

  String get _defaultTitle => switch (widget.roleView) {
        'doctor' => 'Clinical activity',
        'lab' => 'Lab turnaround & volume',
        'pharmacy' => 'Dispense & safety analytics',
        'front_desk' => 'Queue & intake analytics',
        _ => 'Facility analytics',
      };

  @override
  Widget build(BuildContext context) {
    final resolvedFacilityId = widget.facilityId ?? _tryActiveFacilityId(ref);
    if (resolvedFacilityId == null || resolvedFacilityId.isEmpty) {
      return const SizedBox.shrink();
    }

    final query = (
      facilityId: resolvedFacilityId,
      roleView: widget.roleView,
      days: _days,
    );
    final asyncData = ref.watch(roleAnalyticsProvider(query));

    return asyncData.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : _AnalyticsSkeletonCard(title: widget.title ?? _defaultTitle),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : _AnalyticsMessageCard(
              title: widget.title ?? _defaultTitle,
              message: 'Analytics unavailable right now.',
              onRetry: () => ref.invalidate(roleAnalyticsProvider(query)),
            ),
      data: (data) => WumiAnimatedEntrance(
        child: _RoleAnalyticsCardBody(
          title: widget.title ?? _defaultTitle,
          days: _days,
          onDaysChanged: (d) => setState(() => _days = d),
          data: data,
        ),
      ),
    );
  }

  String? _tryActiveFacilityId(WidgetRef ref) {
    try {
      return ref.watch(activeFacilityProvider)?.organizationId;
    } catch (_) {
      return null;
    }
  }
}

class _RoleAnalyticsCardBody extends StatelessWidget {
  const _RoleAnalyticsCardBody({
    required this.title,
    required this.days,
    required this.onDaysChanged,
    required this.data,
  });

  final String title;
  final int days;
  final ValueChanged<int> onDaysChanged;
  final RoleAnalyticsData data;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final accent = wumi?.accent ?? scheme.secondary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final barItems = _buildBreakdownBars(data);

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: dimens.sm,
              runSpacing: dimens.sm,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.analytics, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Flexible(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                _WindowSegmentedControl(
                  options: const [7, 14, 30],
                  selected: days,
                  onChanged: onDaysChanged,
                ),
              ],
            ),
            SizedBox(height: dimens.md),
            if (data.isEmpty)
              Text(
                'No recorded activity in the last $days days.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: textSecondary),
              )
            else ...[
              if (data.kpis.isNotEmpty) ...[
                _KpiGrid(kpis: data.kpis.take(4).toList(growable: false)),
                SizedBox(height: dimens.md),
              ],
              if (data.dailySeries.isNotEmpty) ...[
                Text(
                  'Daily trend ($days days)',
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: textSecondary),
                ),
                SizedBox(height: dimens.sm),
                _DailyTrendLineChart(
                  points: data.dailySeries,
                  primaryColor: primary,
                  secondaryColor: accent,
                  borderColor: border,
                  textSecondary: textSecondary,
                ),
              ],
              if (barItems.isNotEmpty) ...[
                SizedBox(height: dimens.md),
                Text(
                  _breakdownHeading(data.roleView),
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: textSecondary),
                ),
                SizedBox(height: dimens.sm),
                _BreakdownBarChart(
                  items: barItems,
                  barColor: primary,
                  borderColor: border,
                  textSecondary: textSecondary,
                ),
              ],
              if (data.governance.breakGlassUnreviewed > 0 ||
                  data.governance.openIncidents > 0 ||
                  data.governance.writeFrozen) ...[
                SizedBox(height: dimens.sm),
                Wrap(
                  spacing: dimens.xs,
                  runSpacing: dimens.xs,
                  children: [
                    if (data.governance.breakGlassUnreviewed > 0)
                      _MetricPill(
                        icon: Symbols.gpp_maybe,
                        label:
                            '${data.governance.breakGlassUnreviewed} unreviewed break-glass',
                        fg: wumi?.labAbnormal ?? scheme.tertiary,
                        bg: (wumi?.labAbnormal ?? scheme.tertiary)
                            .withValues(alpha: 0.14),
                      ),
                    if (data.governance.openIncidents > 0)
                      _MetricPill(
                        icon: Symbols.warning,
                        label: '${data.governance.openIncidents} open incidents',
                        fg: wumi?.labCritical ?? scheme.error,
                        bg: (wumi?.labCritical ?? scheme.error)
                            .withValues(alpha: 0.14),
                      ),
                    if (data.governance.writeFrozen)
                      _MetricPill(
                        icon: Symbols.lock,
                        label: 'Write freeze active',
                        fg: wumi?.labCritical ?? scheme.error,
                        bg: (wumi?.labCritical ?? scheme.error)
                            .withValues(alpha: 0.14),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  static String _breakdownHeading(String roleView) => switch (roleView) {
        'lab' => 'Orders by priority',
        'pharmacy' => 'Safety disposition',
        'front_desk' => 'Hourly queue load',
        'doctor' => 'Top diagnoses',
        _ => 'Activity breakdown',
      };

  static List<_BarItem> _buildBreakdownBars(RoleAnalyticsData data) {
    if (data.breakdowns.labPriorities.isNotEmpty) {
      return [
        for (final p in data.breakdowns.labPriorities.take(5))
          _BarItem(label: p.priority.toUpperCase(), value: p.total.toDouble()),
      ];
    }
    if (data.roleView == 'pharmacy') {
      final ps = data.breakdowns.pharmacySafety;
      final total = ps.cleanDispenses +
          ps.majorOverrides +
          ps.contraindicatedBlocks +
          ps.activeHolds;
      if (total > 0) {
        return [
          _BarItem(label: 'Clean', value: ps.cleanDispenses.toDouble()),
          _BarItem(label: 'Override', value: ps.majorOverrides.toDouble()),
          _BarItem(label: 'Blocked', value: ps.contraindicatedBlocks.toDouble()),
          _BarItem(label: 'Holds', value: ps.activeHolds.toDouble()),
        ];
      }
    }
    if (data.breakdowns.topDiagnoses.isNotEmpty) {
      return [
        for (final d in data.breakdowns.topDiagnoses.take(5))
          _BarItem(
            label: d.code.isNotEmpty ? d.code : d.display,
            value: d.count.toDouble(),
          ),
      ];
    }
    if (data.breakdowns.paymentMethods.isNotEmpty) {
      return [
        for (final pm in data.breakdowns.paymentMethods.take(5))
          _BarItem(label: pm.label, value: pm.count.toDouble()),
      ];
    }
    if (data.breakdowns.hourlyQueue.isNotEmpty) {
      return [
        for (final h in data.breakdowns.hourlyQueue.take(6))
          _BarItem(label: '${h.hour}h', value: h.count.toDouble()),
      ];
    }
    if (data.dailySeries.isNotEmpty) {
      final tail = data.dailySeries.length > 6
          ? data.dailySeries.sublist(data.dailySeries.length - 6)
          : data.dailySeries;
      return [
        for (final pt in tail)
          _BarItem(label: pt.shortLabel, value: pt.primary),
      ];
    }
    return const [];
  }
}

/// Super-admin platform-wide analytics panel powered by
/// `api_get_platform_analytics` and `fl_chart`.
class PlatformAnalyticsPanel extends ConsumerStatefulWidget {
  const PlatformAnalyticsPanel({
    super.key,
    this.title = 'Network analytics',
    this.initialDays = 30,
    this.silentOnError = false,
  });

  final String title;
  final int initialDays;
  final bool silentOnError;

  @override
  ConsumerState<PlatformAnalyticsPanel> createState() =>
      _PlatformAnalyticsPanelState();
}

class _PlatformAnalyticsPanelState
    extends ConsumerState<PlatformAnalyticsPanel> {
  late int _days;

  @override
  void initState() {
    super.initState();
    _days = const [7, 14, 30].contains(widget.initialDays)
        ? widget.initialDays
        : 30;
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(platformAnalyticsProvider(_days));
    return asyncData.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : _AnalyticsSkeletonCard(title: widget.title),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : _AnalyticsMessageCard(
              title: widget.title,
              message: 'Platform telemetry unavailable right now.',
              onRetry: () => ref.invalidate(platformAnalyticsProvider(_days)),
            ),
      data: (data) {
        final scheme = Theme.of(context).colorScheme;
        final wumi = Theme.of(context).extension<WumiColors>();
        final dimens =
            Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
        final primary = wumi?.primary ?? scheme.primary;
        final accent = wumi?.accent ?? scheme.secondary;
        final border = wumi?.border ?? scheme.outlineVariant;
        final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

        final kpis = [
          AnalyticsKpi(
            key: 'verified_orgs',
            label: 'Verified orgs',
            value: data.organizations.verified.toDouble(),
            unit: 'count',
          ),
          AnalyticsKpi(
            key: 'encounters',
            label: 'Encounters',
            value: data.networkTotals.encounters.toDouble(),
            unit: 'count',
          ),
          AnalyticsKpi(
            key: 'labs',
            label: 'Lab reports',
            value: data.networkTotals.labReports.toDouble(),
            unit: 'count',
          ),
          AnalyticsKpi(
            key: 'rails_gmv',
            label: 'Rails GMV',
            value: data.railsGmvTotal,
            unit: 'PKR',
          ),
        ];

        final linePoints = [
          for (final d in data.networkDailyActivity)
            DailySeriesPoint(
              date: d.date,
              primary: d.encounters.toDouble(),
              secondary: (d.labs + d.dispenses).toDouble(),
              revenue: d.railsGmv,
            ),
        ];

        final facilityBars = [
          for (final f in data.facilitiesByType.take(5))
            _BarItem(label: f.type, value: f.active.toDouble()),
        ];

        return WumiAnimatedEntrance(
          child: Card(
            margin: EdgeInsetsDirectional.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              side: BorderSide(color: border),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: dimens.sm,
                    runSpacing: dimens.sm,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Symbols.hub, size: 20, color: primary),
                          SizedBox(width: dimens.xs),
                          Flexible(
                            child: Text(
                              widget.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      _WindowSegmentedControl(
                        options: const [7, 14, 30],
                        selected: _days,
                        onChanged: (d) => setState(() => _days = d),
                      ),
                    ],
                  ),
                  SizedBox(height: dimens.md),
                  _KpiGrid(kpis: kpis),
                  if (linePoints.isNotEmpty) ...[
                    SizedBox(height: dimens.md),
                    Text(
                      'Network throughput ($_days days)',
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(color: textSecondary),
                    ),
                    SizedBox(height: dimens.sm),
                    _DailyTrendLineChart(
                      points: linePoints,
                      primaryColor: primary,
                      secondaryColor: accent,
                      borderColor: border,
                      textSecondary: textSecondary,
                    ),
                  ],
                  if (facilityBars.isNotEmpty) ...[
                    SizedBox(height: dimens.md),
                    Text(
                      'Active facilities by type',
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(color: textSecondary),
                    ),
                    SizedBox(height: dimens.sm),
                    _BreakdownBarChart(
                      items: facilityBars,
                      barColor: primary,
                      borderColor: border,
                      textSecondary: textSecondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WindowSegmentedControl extends StatelessWidget {
  const _WindowSegmentedControl({
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<int> options;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      segments: [
        for (final d in options)
          ButtonSegment<int>(
            value: d,
            label: Text('${d}D'),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (set) => onChanged(set.first),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpis});

  final List<AnalyticsKpi> kpis;

  @override
  Widget build(BuildContext context) {
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final rows = <Widget>[];
    for (var i = 0; i < kpis.length; i += 2) {
      if (i > 0) rows.add(SizedBox(height: dimens.sm));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _KpiTile(kpi: kpis[i])),
              SizedBox(width: dimens.sm),
              if (i + 1 < kpis.length)
                Expanded(child: _KpiTile(kpi: kpis[i + 1]))
              else
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.kpi});

  final AnalyticsKpi kpi;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final positive = wumi?.labNormal ?? scheme.primary;
    final negative = wumi?.labCritical ?? scheme.error;

    final delta = kpi.deltaPct;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.sm + 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            kpi.label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: textSecondary),
          ),
          SizedBox(height: dimens.xs),
          Text(
            kpi.formattedValue(),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: primary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          if (kpi.detail.isNotEmpty) ...[
            SizedBox(height: dimens.xs / 2),
            Text(
              kpi.detail,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: textSecondary),
            ),
          ],
          if (delta != null) ...[
            SizedBox(height: dimens.xs / 2),
            Text(
              '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}%',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: delta >= 0 ? positive : negative,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DailyTrendLineChart extends StatelessWidget {
  const _DailyTrendLineChart({
    required this.points,
    required this.primaryColor,
    required this.secondaryColor,
    required this.borderColor,
    required this.textSecondary,
  });

  final List<DailySeriesPoint> points;
  final Color primaryColor;
  final Color secondaryColor;
  final Color borderColor;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final primarySpots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].primary),
    ];
    final hasSecondary = points.any((p) => p.secondary > 0);
    final secondarySpots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].secondary),
    ];

    double maxY = 1;
    for (final p in points) {
      maxY = math.max(maxY, math.max(p.primary, p.secondary));
    }

    return SizedBox(
      height: 156,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: (maxY * 1.2).ceilToDouble(),
          clipData: const FlClipData.all(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: borderColor, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                getTitlesWidget: (value, _) => Text(
                  value.toInt().toString(),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: math.max(1, (points.length / 4).ceil()).toDouble(),
                getTitlesWidget: (value, _) {
                  final idx = value.round();
                  if (idx < 0 || idx >= points.length) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      points[idx].shortLabel,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: textSecondary),
                    ),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (touched) => [
                for (final spot in touched)
                  LineTooltipItem(
                    '${points[spot.x.round().clamp(0, points.length - 1)].shortLabel}: ${spot.y.toStringAsFixed(0)}',
                    Theme.of(context).textTheme.labelSmall!.copyWith(
                          color: scheme.onInverseSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: primarySpots,
              isCurved: points.length > 2,
              preventCurveOverShooting: true,
              color: primaryColor,
              barWidth: 2.5,
              dotData: FlDotData(show: points.length <= 10),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    primaryColor.withValues(alpha: 0.24),
                    primaryColor.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            if (hasSecondary)
              LineChartBarData(
                spots: secondarySpots,
                isCurved: points.length > 2,
                preventCurveOverShooting: true,
                color: secondaryColor,
                barWidth: 2,
                dashArray: const [4, 3],
                dotData: const FlDotData(show: false),
              ),
          ],
        ),
        duration: disableAnim ? Duration.zero : WumiMotion.chart,
        curve: WumiMotion.outExpo,
      ),
    );
  }
}

class _BarItem {
  const _BarItem({required this.label, required this.value});

  final String label;
  final double value;
}

class _BreakdownBarChart extends StatelessWidget {
  const _BreakdownBarChart({
    required this.items,
    required this.barColor,
    required this.borderColor,
    required this.textSecondary,
  });

  final List<_BarItem> items;
  final Color barColor;
  final Color borderColor;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    double maxY = 1;
    for (final i in items) {
      maxY = math.max(maxY, i.value);
    }

    return SizedBox(
      height: 128,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: (maxY * 1.25).ceilToDouble(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: borderColor, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final idx = value.round();
                  if (idx < 0 || idx >= items.length) {
                    return const SizedBox.shrink();
                  }
                  final label = items[idx].label;
                  final compact =
                      label.length > 7 ? '${label.substring(0, 6)}…' : label;
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      compact,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: textSecondary),
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItem: (group, _, rod, __) {
                final item = items[group.x.clamp(0, items.length - 1)];
                return BarTooltipItem(
                  '${item.label}: ${rod.toY.toStringAsFixed(0)}',
                  Theme.of(context).textTheme.labelSmall!.copyWith(
                        color: scheme.onInverseSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                );
              },
            ),
          ),
          barGroups: [
            for (var i = 0; i < items.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: items[i].value,
                    width: 16,
                    color: barColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                  ),
                ],
              ),
          ],
        ),
        duration: disableAnim ? Duration.zero : WumiMotion.chart,
        curve: WumiMotion.outExpo,
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.icon,
    required this.label,
    required this.fg,
    required this.bg,
  });

  final IconData icon;
  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          SizedBox(width: dimens.xs),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnalyticsSkeletonCard extends StatelessWidget {
  const _AnalyticsSkeletonCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final border = wumi?.border ?? scheme.outlineVariant;
    final soft = wumi?.accentSoft ?? scheme.surfaceContainerHighest;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.md),
            Container(
              height: 96,
              decoration: BoxDecoration(
                color: soft,
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnalyticsMessageCard extends StatelessWidget {
  const _AnalyticsMessageCard({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  SizedBox(height: dimens.xs),
                  Text(
                    message,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: textSecondary),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
