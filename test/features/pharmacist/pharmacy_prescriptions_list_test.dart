import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/pharmacist/domain/pharmacy_prescriptions_list.dart';

// Plan 06-12 — the RX-04 Prescriptions-tab (my-work) domain (D6-24). Proves the
// four filter chips map to the …0106 lanes, the status chip disambiguates an
// on-hold row inside the pending lane, the partial-fill / open-ended row shapes are
// honest, the parse never crashes, and the client search matches App-ID/drug/date.

void main() {
  group('PharmacyPrescriptionsFilter.lane → RPC lane key', () {
    test('maps each chip to the api_get_pharmacy_prescriptions lane', () {
      expect(PharmacyPrescriptionsFilter.pending.lane, 'pending');
      expect(
          PharmacyPrescriptionsFilter.partiallyFilled.lane, 'partially_filled');
      expect(PharmacyPrescriptionsFilter.dispensed.lane, 'dispensed');
      expect(PharmacyPrescriptionsFilter.declined.lane, 'declined');
    });
  });

  group('PharmacyPrescriptionRow.statusGroup (lane + raw status → chip)', () {
    PharmacyPrescriptionRow row(String lane, {String? status}) =>
        PharmacyPrescriptionRow(id: 'r', lane: lane, status: status);

    test('dispensed / declined / partially_filled lanes map directly', () {
      expect(row('dispensed').statusGroup,
          PharmacyPrescriptionStatusGroup.dispensed);
      expect(row('declined').statusGroup,
          PharmacyPrescriptionStatusGroup.declined);
      expect(row('partially_filled').statusGroup,
          PharmacyPrescriptionStatusGroup.partiallyFilled);
    });

    test('pending lane: an ACTIVE script is Pending (slate)', () {
      expect(row('pending', status: 'active').statusGroup,
          PharmacyPrescriptionStatusGroup.pending);
    });

    test('pending lane: an ON-HOLD script shows On hold (amber), not Pending', () {
      // The lane collapses on-hold into pending (…0106), but the row is honest — the
      // pharmacist must see WHY it is not dispensable (awaiting stock/patient, D6-03).
      expect(row('pending', status: 'on-hold').statusGroup,
          PharmacyPrescriptionStatusGroup.onHold);
    });

    test('an unknown/absent lane falls back to pending (never crashes)', () {
      expect(row('who-knows').statusGroup,
          PharmacyPrescriptionStatusGroup.pending);
    });
  });

  group('PharmacyPrescriptionRow — resume + open-ended + labels', () {
    test('ONLY a partially-filled row resumes (D6-12)', () {
      expect(
          const PharmacyPrescriptionRow(id: 'r', lane: 'partially_filled')
              .isResumable,
          isTrue);
      for (final lane in ['pending', 'dispensed', 'declined']) {
        expect(PharmacyPrescriptionRow(id: 'r', lane: lane).isResumable, isFalse,
            reason: 'lane "$lane" must not resume');
      }
    });

    test('isOpenEnded is true only when there is no fixed per-fill quantity (D6-16)',
        () {
      expect(const PharmacyPrescriptionRow(id: 'r').isOpenEnded, isTrue);
      expect(
          const PharmacyPrescriptionRow(id: 'r', dispenseQuantity: 14)
              .isOpenEnded,
          isFalse);
    });

    test('drugLabel / appIdLabel fall back to a dash, never blank', () {
      final r = PharmacyPrescriptionRow.fromJson({'id': 'x'});
      expect(r.drugLabel, '—');
      expect(r.appIdLabel, '—');
    });

    test('effectiveDate prefers accepted (claim) over authored', () {
      final r = PharmacyPrescriptionRow.fromJson({
        'id': 'x',
        'authored_on': '2026-07-10T09:00:00Z',
        'accepted_at': '2026-07-12T09:00:00Z',
      });
      expect(r.effectiveDate, DateTime.parse('2026-07-12T09:00:00Z'));
    });
  });

  group('PharmacyPrescriptionsList.fromRows (defensive parse)', () {
    test('parses a jsonb array of my-work rows', () {
      final list = PharmacyPrescriptionsList.fromRows([
        {
          'id': 'a',
          'patient_app_id': 'WMH-1230001',
          'lane': 'partially_filled',
          'status': 'active',
          'medication_code_display': 'Ciprofloxacin 500 mg',
          'dispense_quantity': 14,
          'dispense_unit': 'tablet',
          'dispensed_so_far': 8,
        },
        {
          'id': 'b',
          'patient_app_id': 'WMH-4560002',
          'lane': 'dispensed',
          'status': 'completed',
          'medication_code_display': 'Metformin 500 mg',
          'dispense_count': 2,
        },
      ]);
      expect(list.rows, hasLength(2));
      expect(list.rows.first.drugLabel, 'Ciprofloxacin 500 mg');
      expect(list.rows.first.isResumable, isTrue);
      expect(list.rows.first.dispensedSoFar, 8);
      expect(list.rows[1].isOpenEnded, isTrue); // no dispense_quantity
      expect(list.rows[1].dispenseCount, 2);
    });

    test('non-list / null input → empty list (never a crash)', () {
      expect(PharmacyPrescriptionsList.fromRows(null).isEmpty, isTrue);
      expect(PharmacyPrescriptionsList.fromRows('nonsense').isEmpty, isTrue);
      expect(PharmacyPrescriptionsList.fromRows(const {}).isEmpty, isTrue);
    });
  });

  group('PharmacyPrescriptionsList.search (client-side, over the loaded page)', () {
    final list = PharmacyPrescriptionsList.fromRows([
      {
        'id': 'a',
        'patient_app_id': 'WMH-1110001',
        'lane': 'pending',
        'medication_code_display': 'Ciprofloxacin 500 mg',
        'accepted_at': '2026-07-10T09:00:00Z',
      },
      {
        'id': 'b',
        'patient_app_id': 'WMH-2220002',
        'lane': 'dispensed',
        'medication_code_display': 'Metformin 500 mg',
        'accepted_at': '2026-07-12T09:00:00Z',
      },
    ]);

    test('empty query returns every row', () {
      expect(list.search('').length, 2);
      expect(list.search('   ').length, 2);
    });

    test('matches by drug label (case-insensitive)', () {
      expect(list.search('cipro').single.id, 'a');
      expect(list.search('METFORMIN').single.id, 'b');
    });

    test('matches by App-ID', () {
      expect(list.search('WMH-2220002').single.id, 'b');
    });

    test('matches by ISO date', () {
      expect(list.search('2026-07-12').single.id, 'b');
    });

    test('a non-matching query returns nothing', () {
      expect(list.search('zzz-nope').isEmpty, isTrue);
    });
  });
}
