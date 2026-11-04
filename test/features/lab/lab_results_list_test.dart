import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/lab/domain/lab_results_list.dart';

void main() {
  group('LabResultsFilter.statusFilter → RPC group key', () {
    test('maps each chip to the api_get_lab_results group key (all = null)', () {
      expect(LabResultsFilter.all.statusFilter, isNull);
      expect(LabResultsFilter.draft.statusFilter, 'draft');
      expect(LabResultsFilter.preliminary.statusFilter, 'preliminary');
      expect(LabResultsFilter.finalized.statusFilter, 'final');
    });
  });

  group('LabReportRow.statusGroup (raw FHIR status → display bucket)', () {
    LabReportRow row(String? status) => LabReportRow(id: 'r', status: status);

    test('registered / partial → draft (the resumable bucket)', () {
      expect(row('registered').statusGroup, LabReportStatusGroup.draft);
      expect(row('partial').statusGroup, LabReportStatusGroup.draft);
    });

    test('preliminary → preliminary', () {
      expect(row('preliminary').statusGroup, LabReportStatusGroup.preliminary);
    });

    test('final / amended / corrected / appended → finalized', () {
      for (final s in ['final', 'amended', 'corrected', 'appended']) {
        expect(row(s).statusGroup, LabReportStatusGroup.finalized,
            reason: 'status "$s" should map to finalized');
      }
    });

    test('unknown / null / terminal → draft (neutral fallback, never crashes)', () {
      expect(row(null).statusGroup, LabReportStatusGroup.draft);
      expect(row('unknown').statusGroup, LabReportStatusGroup.draft);
      expect(row('cancelled').statusGroup, LabReportStatusGroup.draft);
    });

    test('isDraft is true ONLY for the draft bucket (drafts resume, finals do not)', () {
      expect(row('registered').isDraft, isTrue);
      expect(row('final').isDraft, isFalse);
      expect(row('preliminary').isDraft, isFalse);
    });
  });

  group('LabResultsList.fromRows (defensive parse)', () {
    test('parses a jsonb array of report rows', () {
      final list = LabResultsList.fromRows([
        {
          'id': 'a',
          'service_request_id': 'o1',
          'patient_app_id': 'WUMI-123',
          'status': 'registered',
          'code_display': 'Complete Blood Count',
        },
        {
          'id': 'b',
          'service_request_id': 'o2',
          'patient_app_id': 'WUMI-456',
          'status': 'final',
          'code_display': 'Lipid Panel',
        },
      ]);
      expect(list.reports, hasLength(2));
      expect(list.reports.first.testLabel, 'Complete Blood Count');
      expect(list.reports.first.isDraft, isTrue);
      expect(list.reports[1].isDraft, isFalse);
    });

    test('non-list / null input → empty list (never a crash)', () {
      expect(LabResultsList.fromRows(null).isEmpty, isTrue);
      expect(LabResultsList.fromRows('nonsense').isEmpty, isTrue);
      expect(LabResultsList.fromRows(const {}).isEmpty, isTrue);
    });

    test('testLabel / appIdLabel fall back to a dash, never blank', () {
      final r = LabReportRow.fromJson({'id': 'x'});
      expect(r.testLabel, '—');
      expect(r.appIdLabel, '—');
    });
  });

  group('LabResultsList.search (client-side, over the loaded page)', () {
    final list = LabResultsList.fromRows([
      {'id': 'a', 'patient_app_id': 'WUMI-111', 'status': 'registered', 'code_display': 'Complete Blood Count', 'updated_at': '2026-07-10T09:00:00Z'},
      {'id': 'b', 'patient_app_id': 'WUMI-222', 'status': 'final', 'code_display': 'Lipid Panel', 'issued_at': '2026-07-12T09:00:00Z'},
    ]);

    test('empty query returns every report', () {
      expect(list.search('').length, 2);
      expect(list.search('   ').length, 2);
    });

    test('matches by test label (case-insensitive)', () {
      expect(list.search('blood').single.id, 'a');
      expect(list.search('LIPID').single.id, 'b');
    });

    test('matches by App-ID', () {
      expect(list.search('WUMI-222').single.id, 'b');
    });

    test('matches by ISO date', () {
      expect(list.search('2026-07-12').single.id, 'b');
    });

    test('a non-matching query returns nothing', () {
      expect(list.search('zzz-nope').isEmpty, isTrue);
    });
  });
}
