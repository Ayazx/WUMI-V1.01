import 'package:freezed_annotation/freezed_annotation.dart';

part 'trend_series.freezed.dart';

/// The user-selectable time window for a trend detail chart (UI-SPEC §4 range
/// control). Purely a CLIENT-SIDE filter over the already-loaded series — the
/// series RPC returns the full history and the notifier windows it, so changing
/// the range never re-queries the DB (mirrors the timeline's client-side layout).
///
/// - [week] — last 7 days.
/// - [month] — last 30 days (**DEFAULT**).
/// - [threeMonths] — last ~90 days.
/// - [year] — last 365 days.
enum TrendRange {
  week(days: 7),
  month(days: 30),
  threeMonths(days: 90),
  year(days: 365);

  const TrendRange({required this.days});

  /// The window length in days, used to filter the loaded points.
  final int days;
}

/// One chartable metric summary, as returned by ONE element of the
/// `public.api_get_my_trends` jsonb array (Plan 03-05 …0052). A distinct
/// `(code_code, value_unit)` with ≥2 quantity readings for the caller's own
/// patient. Numerics are PLAINTEXT (a vital is a number, never encrypted). This
/// is a READ-ONLY projection over the consent-scoped record (PAT-03).
@freezed
abstract class TrendSummary with _$TrendSummary {
  const TrendSummary._();

  const factory TrendSummary({
    /// The metric's code (`code_code`, e.g. LOINC 8867-4). The grid card key and
    /// the `:metric` route param; also the `p_code` for the series RPC.
    required String codeCode,

    /// The already-resolved human label (`code_display`, e.g. "Heart rate").
    required String codeDisplay,

    /// The unit the readings are in (`value_unit`, e.g. "beats/min"). Part of the
    /// grouping key (Pitfall 5 — same-unit only) and the series `p_unit`.
    required String valueUnit,

    /// How many readings back this metric (`reading_count`, always ≥2 here — the
    /// projection filters `HAVING count(*) >= 2`).
    required int readingCount,

    /// The most-recent reading value (`latest_value`) — the card headline.
    required double latestValue,

    /// When the most-recent reading occurred (`latest_at`). Nullable defensively.
    DateTime? latestAt,

    /// The seeded normal-band LOWER bound (`normal_low`) from
    /// `public.reference_ranges`, or null when this metric has no seeded band
    /// (e.g. body weight is trend-only — it still charts, just without a band).
    double? normalLow,

    /// The seeded normal-band UPPER bound (`normal_high`), nullable (see above).
    double? normalHigh,

    /// The metric's ordered readings (`recent_points`, ascending time) so the
    /// grid card + the Home tiles draw a real dot-free sparkline from the SAME
    /// round-trip — never a stub number (ENGINEERING.md §2). Empty only defensively.
    @Default(<TrendPoint>[]) List<TrendPoint> recentPoints,
  }) = _TrendSummary;

  /// True iff the LATEST reading falls outside the seeded normal band — drives
  /// the grid card's D3-33 out-of-range status chip. When no band is seeded
  /// (either bound null) a metric is NEVER flagged out of range (we don't invent
  /// a normal range we weren't given).
  bool get latestOutOfBand {
    final low = normalLow, high = normalHigh;
    if (low == null || high == null) return false;
    return latestValue < low || latestValue > high;
  }

  /// A lightweight [TrendSeries] built from [recentPoints] + this metric's band,
  /// so the grid card / Home tile can render a dot-free [TrendChart] sparkline
  /// without loading the full detail series.
  TrendSeries get sparkSeries => TrendSeries(
        codeCode: codeCode,
        valueUnit: valueUnit,
        points: recentPoints,
        normalLow: normalLow,
        normalHigh: normalHigh,
      );

  /// Parses ONE element of the `api_get_my_trends` jsonb array. Numerics arrive
  /// as JSON numbers (Postgres numeric → num); [_toDouble] tolerates int/double.
  /// A malformed row (missing the required `code_code`/`value_unit`/counts, or a
  /// non-numeric where a number is required) throws — a broken projection row
  /// must fail loudly, never render a bogus card (contract-drift discipline,
  /// mirrors `TimelineEntry.fromJson`).
  factory TrendSummary.fromJson(Map<String, dynamic> json) {
    final code = json['code_code'];
    final unit = json['value_unit'];
    if (code is! String || unit is! String) {
      throw StateError(
        'Malformed api_get_my_trends row: code_code/value_unit missing or '
        'non-string (code_code=$code, value_unit=$unit)',
      );
    }
    return TrendSummary(
      codeCode: code,
      codeDisplay: (json['code_display'] as String?) ?? code,
      valueUnit: unit,
      readingCount: (json['reading_count'] as num?)?.toInt() ?? 0,
      latestValue: _toDouble(json['latest_value']) ?? 0,
      latestAt: json['latest_at'] != null
          ? DateTime.parse(json['latest_at'] as String)
          : null,
      normalLow: _toDouble(json['normal_low']),
      normalHigh: _toDouble(json['normal_high']),
      recentPoints: (json['recent_points'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(TrendPoint.fromJson)
          .toList(growable: false),
    );
  }
}

/// One point of a trend series (`occurred_at`, `value`) — a single reading.
@freezed
abstract class TrendPoint with _$TrendPoint {
  const TrendPoint._();

  const factory TrendPoint({
    /// When this reading occurred (`occurred_at`). Nullable defensively; a
    /// null-timestamp point is dropped by the chart (it can't be placed on the
    /// time axis) rather than crashing the series.
    DateTime? occurredAt,

    /// The numeric reading (`value`).
    required double value,
  }) = _TrendPoint;

  factory TrendPoint.fromJson(Map<String, dynamic> json) {
    return TrendPoint(
      occurredAt: json['occurred_at'] != null
          ? DateTime.parse(json['occurred_at'] as String)
          : null,
      value: _toDouble(json['value']) ?? 0,
    );
  }
}

/// The full ordered series for one metric, as returned by
/// `public.api_get_my_trend_series` (Plan 03-05 …0052): the ordered points, the
/// band bounds, and the low/avg/high aggregates for the detail chart's stats.
@freezed
abstract class TrendSeries with _$TrendSeries {
  const TrendSeries._();

  const factory TrendSeries({
    /// The metric code (`code_code`) this series is for.
    required String codeCode,

    /// The unit (`value_unit`) — for axis/stat labels.
    required String valueUnit,

    /// The ordered readings (ascending time — the chart plots left→right).
    required List<TrendPoint> points,

    /// The band bounds (`normal_low`/`normal_high`) — nullable (band-less
    /// metrics still return a series). Drive the reference band + out-of-range.
    double? normalLow,
    double? normalHigh,

    /// The series aggregates (`low`/`avg`/`high`) for the stats row. Nullable
    /// when the series is empty.
    double? low,
    double? avg,
    double? high,
  }) = _TrendSeries;

  /// Only the points that can be placed on the time axis (non-null timestamp),
  /// still time-ordered — the actual chart input.
  List<TrendPoint> get plottablePoints =>
      points.where((p) => p.occurredAt != null).toList(growable: false);

  factory TrendSeries.fromJson(Map<String, dynamic> json) {
    final rawPoints = (json['points'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(TrendPoint.fromJson)
        .toList(growable: false);
    return TrendSeries(
      codeCode: (json['code_code'] as String?) ?? '',
      valueUnit: (json['value_unit'] as String?) ?? '',
      points: rawPoints,
      normalLow: _toDouble(json['normal_low']),
      normalHigh: _toDouble(json['normal_high']),
      low: _toDouble(json['low']),
      avg: _toDouble(json['avg']),
      high: _toDouble(json['high']),
    );
  }
}

/// Tolerant numeric parse: Postgres `numeric` round-trips as a JSON number
/// (`int` or `double` in Dart), and occasionally as a string for very large
/// values — accept all three, return null for a genuine absence.
double? _toDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}
