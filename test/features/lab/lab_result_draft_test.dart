import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';

// Plan 05-09 Task 1 — proves the CLIENT interpretation mirror + the draftable DTOs
// at the pure-logic layer (no Supabase). The two load-bearing correctness contracts:
//   • C11 canonical critical marker — labCritical ONLY for LL/HH or overridden-'A',
//     never a bare 'A' (identical to …0082/…0085).
//   • D5-11 footguns unit guard — the auto-flag SHORT-CIRCUITS when the reference
//     range unit != the value unit (never compares mg/dL vs mmol/L).

void main() {
  group('autoInterpretation (server mirror + unit guard, D5-11)', () {
    test('unit-matched quantity flags Low / Normal / High', () {
      String? f(num v) => autoInterpretation(
            valueType: LabValueType.quantity,
            value: v,
            rangeLow: 13.5,
            rangeHigh: 17.5,
            valueUnit: 'g/dL',
            rangeUnit: 'g/dL',
          );
      expect(f(12.0), 'L'); // below range
      expect(f(15.0), 'N'); // in range
      expect(f(18.2), 'H'); // above range
    });

    test('SHORT-CIRCUITS to null on a UNIT MISMATCH (no auto-flag) — the D5-11 guard',
        () {
      // A value in mg/dL against a range in mmol/L must NOT be auto-flagged.
      final interp = autoInterpretation(
        valueType: LabValueType.quantity,
        value: 90,
        rangeLow: 3.5,
        rangeHigh: 5.1,
        valueUnit: 'mg/dL',
        rangeUnit: 'mmol/L',
      );
      expect(interp, isNull);
      expect(interpretationToFlag(interp, overridden: false), LabFlag.none);
    });

    test('short-circuits when the range is missing or the type is non-quantity', () {
      expect(
        autoInterpretation(
          valueType: LabValueType.quantity,
          value: 5,
          valueUnit: 'g/dL',
          rangeUnit: 'g/dL',
        ),
        isNull, // no range
      );
      expect(
        autoInterpretation(
          valueType: LabValueType.codeable,
          value: 5,
          rangeLow: 1,
          rangeHigh: 10,
          valueUnit: 'g/dL',
          rangeUnit: 'g/dL',
        ),
        isNull, // non-quantity
      );
    });
  });

  group('interpretationToFlag — the C11 canonical critical marker', () {
    test('a bare (non-overridden) A is ABNORMAL, never Critical', () {
      expect(interpretationToFlag('A', overridden: false), LabFlag.abnormal);
    });

    test('an OVERRIDDEN A is Critical (overridden AND A ⇒ critical)', () {
      expect(interpretationToFlag('A', overridden: true), LabFlag.critical);
    });

    test('LL / HH are always Critical (directional panic)', () {
      expect(interpretationToFlag('LL', overridden: false), LabFlag.critical);
      expect(interpretationToFlag('HH', overridden: false), LabFlag.critical);
    });

    test('N / L / H / null map to normal / low / high / none', () {
      expect(interpretationToFlag('N', overridden: false), LabFlag.normal);
      expect(interpretationToFlag('L', overridden: false), LabFlag.low);
      expect(interpretationToFlag('H', overridden: false), LabFlag.high);
      expect(interpretationToFlag(null, overridden: false), LabFlag.none);
    });
  });

  group('AnalyteRow', () {
    test('hasValue is per value_type — boolean=false IS a value (footguns)', () {
      const base = AnalyteRow(
          codeSystem: 'http://loinc.org', codeCode: '718-7', display: 'Hgb');
      expect(base.hasValue, isFalse);
      expect(base.withQuantity(15).hasValue, isTrue);
      // false is data, not empty — a boolean-typed row with `false` counts.
      expect(
          base.withValueType(LabValueType.boolean).withBoolean(false).hasValue,
          isTrue);
      expect(
          const AnalyteRow(
                  codeSystem: 's', codeCode: 'c', display: 'd', valueType: LabValueType.string)
              .withStringValue('   ')
              .hasValue,
          isFalse); // a blank string is not a value
    });

    test('withQuantity computes the auto-flag when units match; override wins', () {
      const hgb = AnalyteRow(
        codeSystem: 'http://loinc.org',
        codeCode: '718-7',
        display: 'Hemoglobin',
        unit: 'g/dL',
        rangeLow: 13.5,
        rangeHigh: 17.5,
        rangeUnit: 'g/dL',
      );
      expect(hgb.withQuantity(12.0).flag, LabFlag.low);
      // A manual Critical override maps to overridden-'A' ⇒ critical (C11).
      expect(hgb.withQuantity(15).withOverride('A').flag, LabFlag.critical);
      // Overriding back to Normal is preserved (not auto-recomputed to Low).
      final overridden = hgb.withOverride('N').withQuantity(12.0);
      expect(overridden.flag, LabFlag.normal);
      expect(overridden.interpretationOverridden, isTrue);
    });

    test('switching the value type clears the value slots', () {
      final coded = const AnalyteRow(
              codeSystem: 's', codeCode: 'c', display: 'd')
          .withQuantity(5)
          .withValueType(LabValueType.codeable);
      expect(coded.valueQuantity, isNull);
      expect(coded.valueType, LabValueType.codeable);
    });
  });

  group('LabResultDraft', () {
    test('valuedCount + canPublish gate (≥1 value OR ≥1 attachment)', () {
      final draft = LabResultDraft(
        orderId: 'o1',
        diagnosticReportId: 'r1',
        serviceRequestId: 'o1',
        testLabel: 'CBC panel',
        priority: OrderPriority.urgent,
        rows: [
          const AnalyteRow(codeSystem: 's', codeCode: '718-7', display: 'Hgb')
              .withQuantity(15),
          const AnalyteRow(codeSystem: 's', codeCode: '4544-3', display: 'Hct'),
        ],
      );
      expect(draft.valuedCount, 1);
      expect(draft.canPublish, isTrue);

      final blank = draft.copyWith(rows: const []);
      expect(blank.canPublish, isFalse); // no value, no attachment → blocked
      expect(
        blank.copyWith(
            attachments: [const LabAttachment(id: 'a', fileName: 'r.pdf')]).canPublish,
        isTrue, // a file alone satisfies the gate
      );
    });

    test('replaceRow updates in place by key', () {
      const draft = LabResultDraft(
        orderId: 'o1',
        diagnosticReportId: 'r1',
        serviceRequestId: 'o1',
        testLabel: 'CBC',
        rows: [
          AnalyteRow(codeSystem: 's', codeCode: '718-7', display: 'Hgb'),
        ],
      );
      final updated =
          draft.replaceRow(draft.rows.first.withQuantity(15));
      expect(updated.rowFor('s|718-7')!.valueQuantity, 15);
    });
  });

  group('CodedAnswer.fromValueSetRow', () {
    test('parses an analyte_value_sets row; falls back to code for a blank display',
        () {
      final a = CodedAnswer.fromValueSetRow(const {
        'answer_system': 'urn:wumi:lab-answer',
        'answer_code': 'reactive',
        'answer_display': 'Reactive',
      });
      expect(a.display, 'Reactive');
      final blank = CodedAnswer.fromValueSetRow(const {
        'answer_system': 'urn:wumi:lab-answer',
        'answer_code': 'non-reactive',
        'answer_display': '',
      });
      expect(blank.display, 'non-reactive'); // falls back to the code, never blank
    });
  });
}
