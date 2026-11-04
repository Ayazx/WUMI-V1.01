import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/trends_repository.dart';
import '../domain/trend_series.dart';

part 'trends_provider.g.dart';

/// The injectable [TrendsRepository] (PAT-03). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
TrendsRepository trendsRepository(Ref ref) =>
    TrendsRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the trends hub (UI-SPEC §4).
///
/// [summaries] is the chartable-metric grid (from `api_get_my_trends`);
/// [selectedMetric] is the metric whose full detail is featured below the grid
/// (defaults to the first summary); [series] is that metric's loaded series
/// (from `api_get_my_trend_series`); [range] is the active detail time window
/// (client-side filter). [seriesLoading] pulses while a metric's series loads;
/// [seriesError] carries a localized series-load failure (the grid stays up).
class TrendsState {
  const TrendsState({
    this.summaries = const [],
    this.selectedMetric,
    this.series,
    this.range = TrendRange.month,
    this.seriesLoading = false,
    this.seriesError,
  });

  final List<TrendSummary> summaries;

  /// The featured metric (its `(codeCode, valueUnit)` identify the series).
  final TrendSummary? selectedMetric;

  /// The featured metric's full series (null until it loads).
  final TrendSeries? series;

  /// The active detail range control selection.
  final TrendRange range;

  final bool seriesLoading;
  final String? seriesError;

  /// True when there is at least one chartable metric to feature.
  bool get hasMetrics => summaries.isNotEmpty;

  TrendsState copyWith({
    List<TrendSummary>? summaries,
    TrendSummary? selectedMetric,
    TrendSeries? series,
    bool clearSeries = false,
    TrendRange? range,
    bool? seriesLoading,
    String? seriesError,
    bool clearSeriesError = false,
  }) {
    return TrendsState(
      summaries: summaries ?? this.summaries,
      selectedMetric: selectedMetric ?? this.selectedMetric,
      series: clearSeries ? null : (series ?? this.series),
      range: range ?? this.range,
      seriesLoading: seriesLoading ?? false,
      seriesError: clearSeriesError ? null : (seriesError ?? this.seriesError),
    );
  }
}

/// Drives the trends hub (UI-SPEC §4, PAT-03): loads the chartable-metric grid
/// via [TrendsRepository], auto-features the first metric (loading its series),
/// and exposes [selectMetric] (feature a different card) + [setRange] (change
/// the detail window — client-side). The trends surface is a READ-ONLY
/// projection; there is no write path here (D3-34 online-first).
@riverpod
class TrendsNotifier extends _$TrendsNotifier {
  @override
  Future<TrendsState> build() async {
    // Pass every named argument explicitly so the mock call shape is identical
    // across load paths — one `any(named:)` stub then covers them all.
    final summaries = await ref
        .watch(trendsRepositoryProvider)
        .loadTrends(errorMessage: _kUnsetError);

    if (summaries.isEmpty) {
      return const TrendsState();
    }

    // Auto-feature the first metric and eagerly load its series so the detail
    // renders on first paint (the grid + a live featured chart, UI-SPEC §4).
    final first = summaries.first;
    final series = await _tryLoadSeries(first);
    return TrendsState(
      summaries: summaries,
      selectedMetric: first,
      series: series,
    );
  }

  /// Features [metric] (its card was tapped / it was deep-linked) and loads its
  /// series, keeping the grid visible (a `seriesLoading` pulse). [errorMessage]
  /// is the localized string surfaced if the series load fails.
  Future<void> selectMetric(
    TrendSummary metric, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        selectedMetric: metric,
        clearSeries: true,
        seriesLoading: true,
        clearSeriesError: true,
      ),
    );
    try {
      final series = await ref.read(trendsRepositoryProvider).loadSeries(
            code: metric.codeCode,
            unit: metric.valueUnit,
            errorMessage: errorMessage,
          );
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(selectedMetric: metric, series: series));
    } on TrendsException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(selectedMetric: metric, seriesError: e.message),
      );
    }
  }

  /// Selects a metric BY code (used by the deep-link `:metric` route). If the
  /// code matches a loaded summary it features it; otherwise the current
  /// featured metric is kept (an unknown deep-link never blanks the hub).
  Future<void> selectMetricByCode(
    String codeCode, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null) return;
    for (final s in current.summaries) {
      if (s.codeCode == codeCode) {
        await selectMetric(s, errorMessage: errorMessage);
        return;
      }
    }
  }

  /// Changes the detail-chart [range] window. Purely client-side (the series RPC
  /// already returned the full history) — no re-query, so the chart never
  /// blanks; mirrors the timeline's client-side layout switch.
  void setRange(TrendRange range) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(range: range));
  }

  /// Loads a metric's series, swallowing a [TrendsException] to null so a failed
  /// series on FIRST build still shows the grid (the detail area then renders
  /// its own error/empty). Used only by [build]; [selectMetric] surfaces the
  /// error into `seriesError` instead.
  Future<TrendSeries?> _tryLoadSeries(TrendSummary metric) async {
    try {
      return await ref.read(trendsRepositoryProvider).loadSeries(
            code: metric.codeCode,
            unit: metric.valueUnit,
            errorMessage: _kUnsetError,
          );
    } on TrendsException {
      return null;
    }
  }

  /// A sentinel passed where the localized error string is not yet available
  /// (the initial [build], before a BuildContext exists). The UI re-surfaces its
  /// own localized copy for the states that render; this string is never shown.
  static const String _kUnsetError = 'trends_unset_error';
}
