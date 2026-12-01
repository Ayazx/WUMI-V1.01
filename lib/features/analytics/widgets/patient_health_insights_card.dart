import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../analytics_models.dart';
import '../analytics_providers.dart';

enum _VitalTab { bp, hr, spo2 }

/// Reusable patient longitudinal health telemetry card powered by
/// `api_get_patient_health_analytics` and `fl_chart`.
///
/// Features:
/// - Interactive BP / HR / SpO2 vital trend switcher with reference band and
///   interactive `LineTouchTooltipData`.
/// - Summary KPI row (`Visits`, `Meds`, `Labs`, `Upcoming`) with tabular figures.
/// - Privacy pulse chip (`Private`/`Open` posture, active grants, 30d reads).
/// - `30D / 90D` lookback toggle.
/// - 100% theme-token driven (zero raw hex literals) & overflow-safe at 360x640.
class PatientHealthInsightsCard extends ConsumerStatefulWidget {
  const PatientHealthInsightsCard({
    super.key,
    this.patientId,
    this.initialDays = 90,
    this.silentOnError = false,
  });

  /// Patient ID, or null to read the signed-in patient's own telemetry.
  final String? patientId;

  /// Initial lookback window (`30` or `90`).
  final int initialDays;

  /// When true (e.g. embedded in `PatientHomeScreen`), suppresses un-mocked or
  /// offline errors silently so home rendering stays calm.
  final bool silentOnError;

  @override
  ConsumerState<PatientHealthInsightsCard> createState() =>
      _PatientHealthInsightsCardState();
}

class _PatientHealthInsightsCardState
    extends ConsumerState<PatientHealthInsightsCard> {
  late int _days;
  _VitalTab _vitalTab = _VitalTab.bp;

  @override
  void initState() {
    super.initState();
    _days = widget.initialDays == 30 ? 30 : 90;
  }

  @override
  Widget build(BuildContext context) {
    final query = (patientId: widget.patientId, days: _days);
    final asyncData = ref.watch(patientHealthAnalyticsProvider(query));

    return asyncData.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : const _PatientInsightsSkeleton(),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : _PatientInsightsError(
              onRetry: () =>
                  ref.invalidate(patientHealthAnalyticsProvider(query)),
            ),
      data: (data) => WumiAnimatedEntrance(
        child: _PatientInsightsBody(
          data: data,
          days: _days,
          vitalTab: _vitalTab,
          onDaysChanged: (d) => setState(() => _days = d),
          onVitalTabChanged: (t) => setState(() => _vitalTab = t),
        ),
      ),
    );
  }
}

class _PatientInsightsBody extends StatelessWidget {
  const _PatientInsightsBody({
    required this.data,
    required this.days,
    required this.vitalTab,
    required this.onDaysChanged,
    required this.onVitalTabChanged,
  });

  final PatientHealthAnalyticsData data;
  final int days;
  final _VitalTab vitalTab;
  final ValueChanged<int> onDaysChanged;
  final ValueChanged<_VitalTab> onVitalTabChanged;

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
    final normalColor = wumi?.labNormal ?? scheme.primary;

    final primarySeries = switch (vitalTab) {
      _VitalTab.bp => data.vital('systolic_bp'),
      _VitalTab.hr => data.vital('heart_rate'),
      _VitalTab.spo2 => data.vital('spo2'),
    };
    final secondarySeries =
        vitalTab == _VitalTab.bp ? data.vital('diastolic_bp') : null;

    final postureLabel =
        data.privacyPulse.posture == 'open' ? 'Open sharing' : 'Private vault';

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
                    Icon(Symbols.monitoring, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Flexible(
                      child: Text(
                        'Health insights',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  segments: const [
                    ButtonSegment<int>(value: 30, label: Text('30D')),
                    ButtonSegment<int>(value: 90, label: Text('90D')),
                  ],
                  selected: {days},
                  onSelectionChanged: (set) => onDaysChanged(set.first),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            // Privacy pulse chip
            Wrap(
              spacing: dimens.xs,
              runSpacing: dimens.xs,
              children: [
                _PrivacyPulseChip(
                  icon: data.privacyPulse.posture == 'open'
                      ? Symbols.public
                      : Symbols.verified_user,
                  label:
                      '$postureLabel · ${data.privacyPulse.totalActiveGrants} grants · ${data.summary.auditedReads30d} reads',
                  fg: normalColor,
                  bg: normalColor.withValues(alpha: 0.12),
                ),
              ],
            ),
            SizedBox(height: dimens.md),
            // Summary KPI strip
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _SummaryMiniTile(
                      label: 'Visits',
                      value: '${data.summary.encountersCount}',
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: _SummaryMiniTile(
                      label: 'Meds',
                      value: '${data.summary.activeMedicationsCount}',
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: _SummaryMiniTile(
                      label: 'Labs',
                      value: '${data.summary.releasedLabReportsCount}',
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: _SummaryMiniTile(
                      label: 'Upcoming',
                      value: '${data.summary.upcomingAppointmentsCount}',
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: dimens.md),
            // Vital trend switcher
            Wrap(
              spacing: dimens.xs,
              runSpacing: dimens.xs,
              children: [
                ChoiceChip(
                  label: const Text('BP'),
                  selected: vitalTab == _VitalTab.bp,
                  onSelected: (_) => onVitalTabChanged(_VitalTab.bp),
                ),
                ChoiceChip(
                  label: const Text('HR'),
                  selected: vitalTab == _VitalTab.hr,
                  onSelected: (_) => onVitalTabChanged(_VitalTab.hr),
                ),
                ChoiceChip(
                  label: const Text('SpO2'),
                  selected: vitalTab == _VitalTab.spo2,
                  onSelected: (_) => onVitalTabChanged(_VitalTab.spo2),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            _VitalReadingHeader(
              tab: vitalTab,
              primary: primarySeries,
              secondary: secondarySeries,
            ),
            SizedBox(height: dimens.sm),
            _VitalTrendChart(
              primary: primarySeries,
              secondary: secondarySeries,
              primaryColor: primary,
              secondaryColor: accent,
              normalColor: normalColor,
              borderColor: border,
              textSecondary: textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMiniTile extends StatelessWidget {
  const _SummaryMiniTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.xs,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: primary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          SizedBox(height: dimens.xs / 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: textSecondary),
          ),
        ],
      ),
    );
  }
}

class _VitalReadingHeader extends StatelessWidget {
  const _VitalReadingHeader({
    required this.tab,
    required this.primary,
    required this.secondary,
  });

  final _VitalTab tab;
  final VitalSeries? primary;
  final VitalSeries? secondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final label = switch (tab) {
      _VitalTab.bp => 'Blood pressure',
      _VitalTab.hr => 'Heart rate',
      _VitalTab.spo2 => 'Oxygen saturation',
    };

    final latestText = switch (tab) {
      _VitalTab.bp => (primary?.latest != null && secondary?.latest != null)
          ? '${primary!.latest!.toStringAsFixed(0)}/${secondary!.latest!.toStringAsFixed(0)} ${primary!.unit}'
          : (primary?.latest != null
              ? '${primary!.latest!.toStringAsFixed(0)} ${primary!.unit}'
              : 'No readings'),
      _ => primary?.latest != null
          ? '${primary!.latest!.toStringAsFixed(0)} ${primary!.unit}'
          : 'No readings',
    };

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: textSecondary),
        ),
        Text(
          latestText,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}

class _VitalTrendChart extends StatelessWidget {
  const _VitalTrendChart({
    required this.primary,
    required this.secondary,
    required this.primaryColor,
    required this.secondaryColor,
    required this.normalColor,
    required this.borderColor,
    required this.textSecondary,
  });

  final VitalSeries? primary;
  final VitalSeries? secondary;
  final Color primaryColor;
  final Color secondaryColor;
  final Color normalColor;
  final Color borderColor;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final pts = primary?.points ?? const <VitalPoint>[];
    if (pts.isEmpty) {
      return Container(
        height: 112,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Text(
          'No readings in this window yet.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: textSecondary),
        ),
      );
    }

    final primarySpots = <FlSpot>[
      for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].value),
    ];
    final secPts = secondary?.points ?? const <VitalPoint>[];
    final secondarySpots = <FlSpot>[
      for (var i = 0; i < secPts.length; i++)
        FlSpot(i.toDouble(), secPts[i].value),
    ];

    double minY = pts.first.value;
    double maxY = pts.first.value;
    for (final p in pts) {
      minY = math.min(minY, p.value);
      maxY = math.max(maxY, p.value);
    }
    for (final p in secPts) {
      minY = math.min(minY, p.value);
      maxY = math.max(maxY, p.value);
    }
    final pad = math.max(4.0, (maxY - minY) * 0.2);

    return SizedBox(
      height: 144,
      child: LineChart(
        LineChartData(
          minY: math.max(0, minY - pad),
          maxY: maxY + pad,
          clipData: const FlClipData.all(),
          rangeAnnotations: RangeAnnotations(
            horizontalRangeAnnotations: [
              if (primary?.refLow != null && primary?.refHigh != null)
                HorizontalRangeAnnotation(
                  y1: primary!.refLow!,
                  y2: primary!.refHigh!,
                  color: normalColor.withValues(alpha: 0.12),
                ),
            ],
          ),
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
            bottomTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 34,
                getTitlesWidget: (v, _) => Text(
                  v.toStringAsFixed(0),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              getTooltipItems: (touched) => [
                for (final s in touched)
                  LineTooltipItem(
                    '${s.y.toStringAsFixed(0)} ${primary?.unit ?? ''}',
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
              isCurved: primarySpots.length > 2,
              preventCurveOverShooting: true,
              color: primaryColor,
              barWidth: 2.5,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    primaryColor.withValues(alpha: 0.22),
                    primaryColor.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            if (secondarySpots.isNotEmpty)
              LineChartBarData(
                spots: secondarySpots,
                isCurved: secondarySpots.length > 2,
                preventCurveOverShooting: true,
                color: secondaryColor,
                barWidth: 2,
                dashArray: const [4, 3],
                dotData: const FlDotData(show: true),
              ),
          ],
        ),
        duration: disableAnim ? Duration.zero : WumiMotion.chart,
        curve: WumiMotion.outExpo,
      ),
    );
  }
}

class _PrivacyPulseChip extends StatelessWidget {
  const _PrivacyPulseChip({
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
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PatientInsightsSkeleton extends StatelessWidget {
  const _PatientInsightsSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: wumi?.border ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Container(
          height: 112,
          decoration: BoxDecoration(
            color: wumi?.accentSoft ?? scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(dimens.radiusMd),
          ),
        ),
      ),
    );
  }
}

class _PatientInsightsError extends StatelessWidget {
  const _PatientInsightsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: wumi?.border ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Health insights unavailable right now.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: wumi?.textSecondary ?? scheme.onSurfaceVariant,
                    ),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
