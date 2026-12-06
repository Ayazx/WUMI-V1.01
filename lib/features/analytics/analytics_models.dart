import 'package:flutter/foundation.dart';

double _toDouble(Object? v, [double fallback = 0.0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

double? _toNullableDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

int _toInt(Object? v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.round() ?? fallback;
  return fallback;
}

String _toString(Object? v, [String fallback = '']) {
  if (v is String) return v;
  if (v == null) return fallback;
  return v.toString();
}

Map<String, dynamic> _asMap(Object? v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) {
    return v.map((k, val) => MapEntry(k.toString(), val));
  }
  return const <String, dynamic>{};
}

List<dynamic> _asList(Object? v) => v is List ? v : const <dynamic>[];

@immutable
class AnalyticsKpi {
  const AnalyticsKpi({
    required this.key,
    required this.label,
    required this.value,
    required this.unit,
    this.deltaPct,
    this.hasValue = true,
    this.detail = '',
  });

  final String key;
  final String label;
  final double value;
  final String unit;
  final double? deltaPct;
  final bool hasValue;
  final String detail;

  factory AnalyticsKpi.fromJson(Map<String, dynamic> json) => AnalyticsKpi(
        key: _toString(json['key']),
        label: _toString(json['label']),
        value: _toDouble(json['value']),
        unit: _toString(json['unit'], 'count'),
        deltaPct: _toNullableDouble(json['delta_pct']),
        hasValue: _toNullableDouble(json['value']) != null,
        detail: _toString(json['detail']),
      );

  String formattedValue() {
    if (!hasValue) return 'No data';
    if (unit == '%') {
      return '${value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1)}%';
    }
    if (unit == 'PKR' || unit == 'currency') {
      if (value.abs() >= 1000000) {
        return 'PKR ${(value / 1000000).toStringAsFixed(1)}M';
      }
      if (value.abs() >= 1000) {
        return 'PKR ${(value / 1000).toStringAsFixed(1)}k';
      }
      return 'PKR ${value.toStringAsFixed(0)}';
    }
    if (unit == 'min' || unit == 'minutes') {
      return '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}m';
    }
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(1);
  }
}

@immutable
class DailySeriesPoint {
  const DailySeriesPoint({
    required this.date,
    required this.primary,
    required this.secondary,
    required this.revenue,
  });

  final String date;
  final double primary;
  final double secondary;
  final double revenue;

  factory DailySeriesPoint.fromJson(Map<String, dynamic> json) =>
      DailySeriesPoint(
        date: _toString(json['date']),
        primary: _toDouble(json['primary']),
        secondary: _toDouble(json['secondary']),
        revenue: _toDouble(json['revenue']),
      );

  String get shortLabel {
    final parts = date.split('-');
    if (parts.length == 3) {
      return '${parts[1]}/${parts[2]}';
    }
    return date;
  }
}

@immutable
class PaymentMethodBreakdown {
  const PaymentMethodBreakdown({
    required this.label,
    required this.count,
    required this.amount,
  });

  final String label;
  final int count;
  final double amount;

  factory PaymentMethodBreakdown.fromJson(Map<String, dynamic> json) =>
      PaymentMethodBreakdown(
        label: _toString(json['label']),
        count: _toInt(json['count']),
        amount: _toDouble(json['amount']),
      );
}

@immutable
class CodedCountBreakdown {
  const CodedCountBreakdown({
    required this.code,
    required this.display,
    required this.count,
  });

  final String code;
  final String display;
  final int count;

  factory CodedCountBreakdown.fromJson(Map<String, dynamic> json) =>
      CodedCountBreakdown(
        code: _toString(json['code']),
        display: _toString(json['display'], _toString(json['code'])),
        count: _toInt(json['count']),
      );
}

@immutable
class LabPriorityBreakdown {
  const LabPriorityBreakdown({
    required this.priority,
    required this.total,
    required this.withinSla,
    required this.avgTatMinutes,
  });

  final String priority;
  final int total;
  final int withinSla;
  final double avgTatMinutes;

  factory LabPriorityBreakdown.fromJson(Map<String, dynamic> json) =>
      LabPriorityBreakdown(
        priority: _toString(json['priority'], 'routine'),
        total: _toInt(json['total']),
        withinSla: _toInt(json['within_sla']),
        avgTatMinutes: _toDouble(json['avg_tat_minutes']),
      );
}

@immutable
class PharmacySafetySummary {
  const PharmacySafetySummary({
    this.cleanDispenses = 0,
    this.majorOverrides = 0,
    this.contraindicatedBlocks = 0,
    this.activeHolds = 0,
  });

  final int cleanDispenses;
  final int majorOverrides;
  final int contraindicatedBlocks;
  final int activeHolds;

  factory PharmacySafetySummary.fromJson(Map<String, dynamic> json) =>
      PharmacySafetySummary(
        cleanDispenses: _toInt(json['clean_dispenses']),
        majorOverrides: _toInt(json['major_overrides']),
        contraindicatedBlocks: _toInt(json['contraindicated_blocks']),
        activeHolds: _toInt(json['active_holds']),
      );
}

@immutable
class HourlyQueuePoint {
  const HourlyQueuePoint({required this.hour, required this.count});

  final int hour;
  final int count;

  factory HourlyQueuePoint.fromJson(Map<String, dynamic> json) =>
      HourlyQueuePoint(
        hour: _toInt(json['hour']),
        count: _toInt(json['count']),
      );
}

@immutable
class SettlementSummary {
  const SettlementSummary({
    this.settled = 0,
    this.reconciled = 0,
    this.unbatchedAccrued = 0,
    this.railsTakeTotal = 0,
    this.takeRate = 0.025,
  });

  final double settled;
  final double reconciled;
  final double unbatchedAccrued;
  final double railsTakeTotal;
  final double takeRate;

  factory SettlementSummary.fromJson(Map<String, dynamic> json) =>
      SettlementSummary(
        settled: _toDouble(json['settled']),
        reconciled: _toDouble(json['reconciled']),
        unbatchedAccrued: _toDouble(json['unbatched_accrued']),
        railsTakeTotal: _toDouble(json['rails_take_total']),
        takeRate: _toDouble(json['take_rate'], 0.025),
      );
}

@immutable
class RoleAnalyticsBreakdowns {
  const RoleAnalyticsBreakdowns({
    this.paymentMethods = const [],
    this.topDiagnoses = const [],
    this.labPriorities = const [],
    this.topLabPanels = const [],
    this.pharmacySafety = const PharmacySafetySummary(),
    this.topMedications = const [],
    this.hourlyQueue = const [],
    this.settlementSummary = const SettlementSummary(),
  });

  final List<PaymentMethodBreakdown> paymentMethods;
  final List<CodedCountBreakdown> topDiagnoses;
  final List<LabPriorityBreakdown> labPriorities;
  final List<CodedCountBreakdown> topLabPanels;
  final PharmacySafetySummary pharmacySafety;
  final List<CodedCountBreakdown> topMedications;
  final List<HourlyQueuePoint> hourlyQueue;
  final SettlementSummary settlementSummary;

  factory RoleAnalyticsBreakdowns.fromJson(Map<String, dynamic> json) =>
      RoleAnalyticsBreakdowns(
        paymentMethods: _asList(json['payment_methods'])
            .map((e) => PaymentMethodBreakdown.fromJson(_asMap(e)))
            .toList(growable: false),
        topDiagnoses: _asList(json['top_diagnoses'])
            .map((e) => CodedCountBreakdown.fromJson(_asMap(e)))
            .toList(growable: false),
        labPriorities: _asList(json['lab_priorities'])
            .map((e) => LabPriorityBreakdown.fromJson(_asMap(e)))
            .toList(growable: false),
        topLabPanels: _asList(json['top_lab_panels'])
            .map((e) => CodedCountBreakdown.fromJson(_asMap(e)))
            .toList(growable: false),
        pharmacySafety:
            PharmacySafetySummary.fromJson(_asMap(json['pharmacy_safety'])),
        topMedications: _asList(json['top_medications'])
            .map((e) => CodedCountBreakdown.fromJson(_asMap(e)))
            .toList(growable: false),
        hourlyQueue: _asList(json['hourly_queue'])
            .map((e) => HourlyQueuePoint.fromJson(_asMap(e)))
            .toList(growable: false),
        settlementSummary:
            SettlementSummary.fromJson(_asMap(json['settlement_summary'])),
      );
}

@immutable
class RoleGovernancePosture {
  const RoleGovernancePosture({
    this.activeConsents = 0,
    this.auditedReads = 0,
    this.breakGlassTotal = 0,
    this.breakGlassUnreviewed = 0,
    this.openIncidents = 0,
    this.writeFrozen = false,
  });

  final int activeConsents;
  final int auditedReads;
  final int breakGlassTotal;
  final int breakGlassUnreviewed;
  final int openIncidents;
  final bool writeFrozen;

  factory RoleGovernancePosture.fromJson(Map<String, dynamic> json) =>
      RoleGovernancePosture(
        activeConsents: _toInt(json['active_consents']),
        auditedReads: _toInt(json['audited_reads']),
        breakGlassTotal: _toInt(json['break_glass_total']),
        breakGlassUnreviewed: _toInt(json['break_glass_unreviewed']),
        openIncidents: _toInt(json['open_incidents']),
        writeFrozen: json['write_frozen'] == true,
      );
}

/// Strongly typed payload for `public.api_get_role_analytics`.
@immutable
class RoleAnalyticsData {
  const RoleAnalyticsData({
    required this.organizationId,
    required this.roleView,
    required this.windowDays,
    required this.timezone,
    required this.kpis,
    required this.dailySeries,
    required this.breakdowns,
    required this.governance,
  });

  final String organizationId;
  final String roleView;
  final int windowDays;
  final String timezone;
  final List<AnalyticsKpi> kpis;
  final List<DailySeriesPoint> dailySeries;
  final RoleAnalyticsBreakdowns breakdowns;
  final RoleGovernancePosture governance;

  bool get isEmpty => kpis.isEmpty && dailySeries.isEmpty;

  factory RoleAnalyticsData.fromJson(Map<String, dynamic> json) =>
      RoleAnalyticsData(
        organizationId: _toString(json['organization_id']),
        roleView: _toString(json['role_view'], 'clinic'),
        windowDays: _toInt(json['window_days'], 14),
        timezone: _toString(json['timezone'], 'Asia/Karachi'),
        kpis: _asList(json['kpis'])
            .map((e) => AnalyticsKpi.fromJson(_asMap(e)))
            .toList(growable: false),
        dailySeries: _asList(json['daily_series'])
            .map((e) => DailySeriesPoint.fromJson(_asMap(e)))
            .toList(growable: false),
        breakdowns:
            RoleAnalyticsBreakdowns.fromJson(_asMap(json['breakdowns'])),
        governance: RoleGovernancePosture.fromJson(_asMap(json['governance'])),
      );
}

@immutable
class VitalPoint {
  const VitalPoint({required this.ts, required this.value});

  final DateTime? ts;
  final double value;

  factory VitalPoint.fromJson(Map<String, dynamic> json) => VitalPoint(
        ts: DateTime.tryParse(_toString(json['ts'])),
        value: _toDouble(json['value']),
      );
}

@immutable
class VitalSeries {
  const VitalSeries({
    required this.vitalKey,
    required this.unit,
    this.latest,
    this.previous,
    this.delta,
    this.min,
    this.max,
    this.avg,
    this.refLow,
    this.refHigh,
    this.points = const [],
  });

  final String vitalKey;
  final String unit;
  final double? latest;
  final double? previous;
  final double? delta;
  final double? min;
  final double? max;
  final double? avg;
  final double? refLow;
  final double? refHigh;
  final List<VitalPoint> points;

  factory VitalSeries.fromJson(String key, Map<String, dynamic> json) =>
      VitalSeries(
        vitalKey: key,
        unit: _toString(json['unit']),
        latest: _toNullableDouble(json['latest']),
        previous: _toNullableDouble(json['previous']),
        delta: _toNullableDouble(json['delta']),
        min: _toNullableDouble(json['min']),
        max: _toNullableDouble(json['max']),
        avg: _toNullableDouble(json['avg']),
        refLow: _toNullableDouble(json['ref_low']),
        refHigh: _toNullableDouble(json['ref_high']),
        points: _asList(json['points'])
            .map((e) => VitalPoint.fromJson(_asMap(e)))
            .toList(growable: false),
      );
}

@immutable
class LabTrendPoint {
  const LabTrendPoint({
    required this.ts,
    required this.value,
    this.interpretation,
  });

  final DateTime? ts;
  final double value;
  final String? interpretation;

  factory LabTrendPoint.fromJson(Map<String, dynamic> json) => LabTrendPoint(
        ts: DateTime.tryParse(_toString(json['ts'])),
        value: _toDouble(json['value']),
        interpretation: json['interpretation'] as String?,
      );
}

@immutable
class LabTrendSeries {
  const LabTrendSeries({
    required this.code,
    required this.display,
    this.unit,
    this.refLow,
    this.refHigh,
    this.points = const [],
  });

  final String code;
  final String display;
  final String? unit;
  final double? refLow;
  final double? refHigh;
  final List<LabTrendPoint> points;

  factory LabTrendSeries.fromJson(Map<String, dynamic> json) => LabTrendSeries(
        code: _toString(json['code']),
        display: _toString(json['display'], _toString(json['code'])),
        unit: json['unit'] as String?,
        refLow: _toNullableDouble(json['ref_low']),
        refHigh: _toNullableDouble(json['ref_high']),
        points: _asList(json['points'])
            .map((e) => LabTrendPoint.fromJson(_asMap(e)))
            .toList(growable: false),
      );
}

@immutable
class PatientHealthSummary {
  const PatientHealthSummary({
    this.encountersCount = 0,
    this.activeMedicationsCount = 0,
    this.releasedLabReportsCount = 0,
    this.upcomingAppointmentsCount = 0,
    this.activeConsentsCount = 0,
    this.auditedReads30d = 0,
  });

  final int encountersCount;
  final int activeMedicationsCount;
  final int releasedLabReportsCount;
  final int upcomingAppointmentsCount;
  final int activeConsentsCount;
  final int auditedReads30d;

  factory PatientHealthSummary.fromJson(Map<String, dynamic> json) =>
      PatientHealthSummary(
        encountersCount: _toInt(json['encounters_count']),
        activeMedicationsCount: _toInt(json['active_medications_count']),
        releasedLabReportsCount: _toInt(json['released_lab_reports_count']),
        upcomingAppointmentsCount: _toInt(json['upcoming_appointments_count']),
        activeConsentsCount: _toInt(json['active_consents_count']),
        auditedReads30d: _toInt(json['audited_reads_30d']),
      );
}

@immutable
class PatientPrivacyPulse {
  const PatientPrivacyPulse({
    this.posture = 'private',
    this.activeFacilityGrants = 0,
    this.activeProviderGrants = 0,
    this.pendingRequests = 0,
    this.breakGlassEvents90d = 0,
  });

  final String posture;
  final int activeFacilityGrants;
  final int activeProviderGrants;
  final int pendingRequests;
  final int breakGlassEvents90d;

  int get totalActiveGrants => activeFacilityGrants + activeProviderGrants;

  factory PatientPrivacyPulse.fromJson(Map<String, dynamic> json) =>
      PatientPrivacyPulse(
        posture: _toString(json['posture'], 'private'),
        activeFacilityGrants: _toInt(json['active_facility_grants']),
        activeProviderGrants: _toInt(json['active_provider_grants']),
        pendingRequests: _toInt(json['pending_requests']),
        breakGlassEvents90d: _toInt(json['break_glass_events_90d']),
      );
}

/// Strongly typed payload for `public.api_get_patient_health_analytics`.
@immutable
class PatientHealthAnalyticsData {
  const PatientHealthAnalyticsData({
    required this.patientId,
    required this.windowDays,
    required this.summary,
    required this.vitals,
    required this.labTrends,
    required this.privacyPulse,
  });

  final String patientId;
  final int windowDays;
  final PatientHealthSummary summary;
  final Map<String, VitalSeries> vitals;
  final List<LabTrendSeries> labTrends;
  final PatientPrivacyPulse privacyPulse;

  VitalSeries? vital(String key) => vitals[key];

  factory PatientHealthAnalyticsData.fromJson(Map<String, dynamic> json) {
    final rawVitals = _asMap(json['vitals']);
    final parsedVitals = <String, VitalSeries>{};
    for (final entry in rawVitals.entries) {
      parsedVitals[entry.key] =
          VitalSeries.fromJson(entry.key, _asMap(entry.value));
    }

    return PatientHealthAnalyticsData(
      patientId: _toString(json['patient_id']),
      windowDays: _toInt(json['window_days'], 90),
      summary: PatientHealthSummary.fromJson(_asMap(json['summary'])),
      vitals: Map.unmodifiable(parsedVitals),
      labTrends: _asList(json['lab_trends'])
          .map((e) => LabTrendSeries.fromJson(_asMap(e)))
          .toList(growable: false),
      privacyPulse:
          PatientPrivacyPulse.fromJson(_asMap(json['privacy_pulse'])),
    );
  }
}

@immutable
class PlatformOrganizationsSummary {
  const PlatformOrganizationsSummary({
    this.total = 0,
    this.verified = 0,
    this.pending = 0,
    this.rejected = 0,
    this.suspended = 0,
  });

  final int total;
  final int verified;
  final int pending;
  final int rejected;
  final int suspended;

  factory PlatformOrganizationsSummary.fromJson(Map<String, dynamic> json) =>
      PlatformOrganizationsSummary(
        total: _toInt(json['total']),
        verified: _toInt(json['verified']),
        pending: _toInt(json['pending']),
        rejected: _toInt(json['rejected']),
        suspended: _toInt(json['suspended']),
      );
}

@immutable
class FacilityTypeCount {
  const FacilityTypeCount({
    required this.type,
    required this.total,
    required this.active,
  });

  final String type;
  final int total;
  final int active;

  factory FacilityTypeCount.fromJson(Map<String, dynamic> json) =>
      FacilityTypeCount(
        type: _toString(json['type'], 'clinic'),
        total: _toInt(json['total']),
        active: _toInt(json['active']),
      );
}

@immutable
class PlatformDailyActivityPoint {
  const PlatformDailyActivityPoint({
    required this.date,
    required this.encounters,
    required this.labs,
    required this.dispenses,
    required this.railsGmv,
  });

  final String date;
  final int encounters;
  final int labs;
  final int dispenses;
  final double railsGmv;

  factory PlatformDailyActivityPoint.fromJson(Map<String, dynamic> json) =>
      PlatformDailyActivityPoint(
        date: _toString(json['date']),
        encounters: _toInt(json['encounters']),
        labs: _toInt(json['labs']),
        dispenses: _toInt(json['dispenses']),
        railsGmv: _toDouble(json['rails_gmv']),
      );

  String get shortLabel {
    final parts = date.split('-');
    if (parts.length == 3) return '${parts[1]}/${parts[2]}';
    return date;
  }
}

@immutable
class PlatformNetworkTotals {
  const PlatformNetworkTotals({
    this.encounters = 0,
    this.labReports = 0,
    this.dispenses = 0,
  });

  final int encounters;
  final int labReports;
  final int dispenses;

  factory PlatformNetworkTotals.fromJson(Map<String, dynamic> json) =>
      PlatformNetworkTotals(
        encounters: _toInt(json['encounters']),
        labReports: _toInt(json['lab_reports']),
        dispenses: _toInt(json['dispenses']),
      );
}

/// Strongly typed payload for `public.api_get_platform_analytics`.
@immutable
class PlatformAnalyticsData {
  const PlatformAnalyticsData({
    required this.windowDays,
    required this.timezone,
    required this.organizations,
    required this.facilitiesByType,
    required this.networkDailyActivity,
    required this.networkTotals,
    required this.railsGmvTotal,
    required this.railsFeeTotal,
    required this.totalSettlementBatches,
    required this.openIncidents,
    required this.unreviewedBreakGlass,
  });

  final int windowDays;
  final String timezone;
  final PlatformOrganizationsSummary organizations;
  final List<FacilityTypeCount> facilitiesByType;
  final List<PlatformDailyActivityPoint> networkDailyActivity;
  final PlatformNetworkTotals networkTotals;
  final double railsGmvTotal;
  final double railsFeeTotal;
  final int totalSettlementBatches;
  final int? openIncidents;
  final int? unreviewedBreakGlass;

  factory PlatformAnalyticsData.fromJson(Map<String, dynamic> json) =>
      PlatformAnalyticsData(
        windowDays: _toInt(json['window_days'], 30),
        timezone: _toString(json['timezone'], 'Asia/Karachi'),
        organizations: PlatformOrganizationsSummary.fromJson(
          _asMap(json['organizations']),
        ),
        facilitiesByType: _asList(json['facilities_by_type'])
            .map((e) => FacilityTypeCount.fromJson(_asMap(e)))
            .toList(growable: false),
        networkDailyActivity: _asList(json['network_daily_activity'])
            .map((e) => PlatformDailyActivityPoint.fromJson(_asMap(e)))
            .toList(growable: false),
        networkTotals: PlatformNetworkTotals.fromJson(
          _asMap(json['network_totals']),
        ),
        railsGmvTotal: _toDouble(json['rails_gmv_total']),
        railsFeeTotal: _toDouble(json['rails_fee_total']),
        totalSettlementBatches: _toInt(json['total_settlement_batches']),
        openIncidents: int.tryParse('${json['open_incidents']}'),
        unreviewedBreakGlass: int.tryParse('${json['unreviewed_break_glass']}'),
      );
}
