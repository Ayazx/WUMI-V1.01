import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/analytics/analytics_models.dart';
import 'package:wumi_health/features/analytics/analytics_providers.dart';
import 'package:wumi_health/features/analytics/widgets/patient_health_insights_card.dart';
import 'package:wumi_health/features/analytics/widgets/role_analytics_panel.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/presentation/widgets/consent_scoping_controls.dart';
import 'package:wumi_health/features/lab/presentation/widgets/lab_tat_sla_badge.dart';
import 'package:wumi_health/features/pharmacist/widgets/safety_hold_override_sheet.dart';
import 'package:wumi_health/features/timeline/data/timeline_repository.dart';
import 'package:wumi_health/features/timeline/presentation/widgets/longitudinal_category_filter_bar.dart';

Map<String, dynamic> _sampleRoleJson() => {
      'organization_id': 'org-1',
      'role_view': 'lab',
      'window_days': 14,
      'timezone': 'Asia/Karachi',
      'kpis': [
        {
          'key': 'orders_received',
          'label': 'Orders received',
          'value': 42,
          'unit': 'count',
          'delta_pct': 12.5,
        },
        {
          'key': 'sla_compliance',
          'label': 'Within SLA',
          'value': 94.2,
          'unit': '%',
          'delta_pct': 3.1,
        },
        {
          'key': 'avg_tat',
          'label': 'Median TAT',
          'value': 38,
          'unit': 'min',
          'delta_pct': -5.0,
        },
        {
          'key': 'critical_open',
          'label': 'Critical open',
          'value': 1,
          'unit': 'count',
          'delta_pct': null,
        },
      ],
      'daily_series': [
        {'date': '2026-11-26', 'primary': 8, 'secondary': 7, 'revenue': 12000},
        {'date': '2026-11-27', 'primary': 11, 'secondary': 10, 'revenue': 15500},
        {'date': '2026-11-28', 'primary': 9, 'secondary': 9, 'revenue': 14200},
        {'date': '2026-11-29', 'primary': 14, 'secondary': 13, 'revenue': 19800},
      ],
      'breakdowns': {
        'lab_priorities': [
          {
            'priority': 'stat',
            'total': 6,
            'within_sla': 6,
            'avg_tat_minutes': 29.5,
          },
          {
            'priority': 'urgent',
            'total': 12,
            'within_sla': 11,
            'avg_tat_minutes': 74.0,
          },
          {
            'priority': 'routine',
            'total': 24,
            'within_sla': 23,
            'avg_tat_minutes': 210.0,
          },
        ],
        'top_lab_panels': [
          {'code': '58410-2', 'display': 'CBC Panel', 'count': 18},
        ],
      },
      'governance': {
        'active_consents': 34,
        'audited_reads': 112,
        'break_glass_total': 2,
        'break_glass_unreviewed': 1,
        'open_incidents': 0,
        'write_frozen': false,
      },
    };

Map<String, dynamic> _samplePatientJson() => {
      'patient_id': 'pat-1',
      'window_days': 90,
      'summary': {
        'encounters_count': 4,
        'active_medications_count': 2,
        'released_lab_reports_count': 5,
        'upcoming_appointments_count': 1,
        'active_consents_count': 3,
        'audited_reads_30d': 9,
      },
      'vitals': {
        'systolic_bp': {
          'unit': 'mmHg',
          'latest': 118,
          'previous': 122,
          'delta': -4,
          'min': 114,
          'max': 126,
          'avg': 119.5,
          'ref_low': 90,
          'ref_high': 120,
          'points': [
            {'ts': '2026-11-01T08:00:00Z', 'value': 122},
            {'ts': '2026-11-15T08:00:00Z', 'value': 120},
            {'ts': '2026-11-29T08:00:00Z', 'value': 118},
          ],
        },
        'diastolic_bp': {
          'unit': 'mmHg',
          'latest': 76,
          'previous': 79,
          'delta': -3,
          'min': 72,
          'max': 82,
          'avg': 77.0,
          'ref_low': 60,
          'ref_high': 80,
          'points': [
            {'ts': '2026-11-01T08:00:00Z', 'value': 79},
            {'ts': '2026-11-15T08:00:00Z', 'value': 78},
            {'ts': '2026-11-29T08:00:00Z', 'value': 76},
          ],
        },
        'heart_rate': {
          'unit': 'beats/min',
          'latest': 72,
          'ref_low': 60,
          'ref_high': 100,
          'points': [
            {'ts': '2026-11-01T08:00:00Z', 'value': 75},
            {'ts': '2026-11-29T08:00:00Z', 'value': 72},
          ],
        },
        'spo2': {
          'unit': '%',
          'latest': 98,
          'ref_low': 95,
          'ref_high': 100,
          'points': [
            {'ts': '2026-11-01T08:00:00Z', 'value': 98},
            {'ts': '2026-11-29T08:00:00Z', 'value': 99},
          ],
        },
      },
      'lab_trends': [
        {
          'code': '4548-4',
          'display': 'HbA1c',
          'unit': '%',
          'ref_low': 4.0,
          'ref_high': 5.6,
          'points': [
            {'ts': '2026-10-01T08:00:00Z', 'value': 6.1, 'interpretation': 'H'},
          ],
        },
      ],
      'privacy_pulse': {
        'posture': 'private',
        'active_facility_grants': 2,
        'active_provider_grants': 1,
        'pending_requests': 0,
        'break_glass_events_90d': 0,
      },
    };

Map<String, dynamic> _samplePlatformJson() => {
      'window_days': 30,
      'timezone': 'Asia/Karachi',
      'organizations': {
        'total': 18,
        'verified': 14,
        'pending': 3,
        'rejected': 1,
        'suspended': 0,
      },
      'facilities_by_type': [
        {'type': 'clinic', 'total': 10, 'active': 9},
        {'type': 'lab', 'total': 5, 'active': 4},
        {'type': 'pharmacy', 'total': 3, 'active': 3},
      ],
      'network_daily_activity': [
        {
          'date': '2026-11-28',
          'encounters': 42,
          'labs': 28,
          'dispenses': 35,
          'rails_gmv': 185000,
        },
        {
          'date': '2026-11-29',
          'encounters': 51,
          'labs': 31,
          'dispenses': 44,
          'rails_gmv': 210000,
        },
      ],
      'network_totals': {
        'encounters': 910,
        'lab_reports': 540,
        'dispenses': 720,
      },
      'rails_gmv_total': 4250000,
      'rails_fee_total': 106250,
      'total_settlement_batches': 24,
      'open_incidents': 1,
      'unreviewed_break_glass': 2,
    };

void main() {
  group('Analytics JSON model parsing', () {
    test('RoleAnalyticsData parses complete and empty JSON safely', () {
      final parsed = RoleAnalyticsData.fromJson(_sampleRoleJson());
      expect(parsed.organizationId, 'org-1');
      expect(parsed.roleView, 'lab');
      expect(parsed.windowDays, 14);
      expect(parsed.kpis, hasLength(4));
      expect(parsed.kpis.first.formattedValue(), '42');
      expect(parsed.kpis[1].formattedValue(), '94.2%');
      expect(parsed.dailySeries, hasLength(4));
      expect(parsed.breakdowns.labPriorities, hasLength(3));
      expect(parsed.governance.breakGlassUnreviewed, 1);

      final empty = RoleAnalyticsData.fromJson(const {});
      expect(empty.isEmpty, isTrue);
      expect(empty.windowDays, 14);
    });

    test('PatientHealthAnalyticsData parses vitals, lab trends, privacy pulse',
        () {
      final parsed = PatientHealthAnalyticsData.fromJson(_samplePatientJson());
      expect(parsed.patientId, 'pat-1');
      expect(parsed.summary.encountersCount, 4);
      expect(parsed.summary.auditedReads30d, 9);
      expect(parsed.vital('systolic_bp')?.latest, 118);
      expect(parsed.vital('diastolic_bp')?.latest, 76);
      expect(parsed.labTrends.single.display, 'HbA1c');
      expect(parsed.privacyPulse.totalActiveGrants, 3);
      expect(parsed.privacyPulse.posture, 'private');
    });

    test('PlatformAnalyticsData parses organizations, totals, and rails GMV',
        () {
      final parsed = PlatformAnalyticsData.fromJson(_samplePlatformJson());
      expect(parsed.organizations.verified, 14);
      expect(parsed.facilitiesByType, hasLength(3));
      expect(parsed.networkDailyActivity, hasLength(2));
      expect(parsed.networkTotals.encounters, 910);
      expect(parsed.railsGmvTotal, 4250000);
      expect(parsed.unreviewedBreakGlass, 2);
    });

    test('LongitudinalTimelineEvent detects critical labs cleanly', () {
      final event = LongitudinalTimelineEvent.fromJson({
        'id': 'ev-1',
        'event_type': 'diagnostic_report',
        'category': 'labs',
        'title': 'Serum Potassium',
        'details': {'has_critical': true, 'interpretation': 'HH'},
      });
      expect(event.isCriticalLab, isTrue);
    });
  });

  group('Analytics & Parity widgets at 360x640 (zero overflow)', () {
    testWidgets('RoleAnalyticsPanel renders LineChart + BarChart without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final data = RoleAnalyticsData.fromJson(_sampleRoleJson());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roleAnalyticsProvider.overrideWith((ref, query) async => data),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: RoleAnalyticsPanel(
                  facilityId: 'org-1',
                  roleView: 'lab',
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Lab turnaround & volume'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.text('7D'), findsOneWidget);
      expect(find.text('30D'), findsOneWidget);

      await tester.tap(find.text('30D'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'PatientHealthInsightsCard switches BP/HR/SpO2 and 30D/90D without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final data = PatientHealthAnalyticsData.fromJson(_samplePatientJson());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            patientHealthAnalyticsProvider
                .overrideWith((ref, query) async => data),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: PatientHealthInsightsCard(),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Health insights'), findsOneWidget);
      expect(find.text('118/76 mmHg'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      await tester.tap(find.text('HR'));
      await tester.pumpAndSettle();
      expect(find.text('72 beats/min'), findsOneWidget);

      await tester.tap(find.text('SpO2'));
      await tester.pumpAndSettle();
      expect(find.text('98 %'), findsOneWidget);

      await tester.tap(find.text('30D'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Parity UI controls (SLA badge, critical badge, consent scoping, safety override) render cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LabTatSlaBadge(
                    priority: 'stat',
                    orderedAt: DateTime(2026, 12, 1, 10, 0),
                    now: DateTime(2026, 12, 1, 10, 40),
                  ),
                  const SizedBox(height: 8),
                  const CriticalLabBadge(),
                  const SizedBox(height: 8),
                  LongitudinalCategoryFilterBar(
                    selectedCategories: const {'labs'},
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 8),
                  ConsentAccessLevelPicker(
                    value: ConsentAccessLevel.readOnly,
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 8),
                  RevokeAllConsentsBanner(onRevokeAll: () {}),
                  const SizedBox(height: 8),
                  SafetyHoldOverrideSheet(
                    onSubmit: ({
                      required codedReason,
                      required rationale,
                      required stepupPassword,
                    }) async {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('SLA 20m left'), findsOneWidget);
      expect(find.text('Critical lab'), findsOneWidget);
      expect(find.text('Read only'), findsOneWidget);
      expect(find.text('Revoke all'), findsOneWidget);
      expect(find.text('Override medication safety hold'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
