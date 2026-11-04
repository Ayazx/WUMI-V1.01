import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';

// Regression (bug found on-device 2026-07-13): the client auto-flag mirror required
// BOTH a low AND a high bound, so one-sided clinical ranges (the whole lipid panel)
// never flagged — a triglyceride of 200 (>150) showed "Pending". Fixed in
// autoInterpretation + mirrored server-side in migration 0089. See the incident log.

void main() {
  String? interp(
    num? v, {
    num? low,
    num? high,
    String unit = 'mg/dL',
    String rangeUnit = 'mg/dL',
    LabValueType type = LabValueType.quantity,
  }) =>
      autoInterpretation(
        valueType: type,
        value: v,
        rangeLow: low,
        rangeHigh: high,
        valueUnit: unit,
        rangeUnit: rangeUnit,
      );

  group('autoInterpretation — one-sided reference ranges', () {
    test('upper-bound-only range flags High / Normal (triglycerides <150)', () {
      expect(interp(200, high: 150), 'H'); // the bug: was null → "Pending"
      expect(interp(100, high: 150), 'N');
      expect(interp(150, high: 150), 'N'); // boundary is inclusive-normal
    });

    test('lower-bound-only range flags Low / Normal (HDL ≥40)', () {
      expect(interp(30, low: 40), 'L');
      expect(interp(50, low: 40), 'N');
      expect(interp(40, low: 40), 'N');
    });

    test('two-sided ranges still work (no regression)', () {
      expect(interp(20, low: 5, high: 15), 'H');
      expect(interp(2, low: 5, high: 15), 'L');
      expect(interp(10, low: 5, high: 15), 'N');
    });

    test('no bound / unit mismatch / non-quantity short-circuit to null', () {
      expect(interp(200), isNull); // no bound at all
      expect(interp(200, high: 150, rangeUnit: 'mmol/L'), isNull); // unit mismatch
      expect(interp(null, high: 150), isNull); // no value
      expect(interp(200, high: 150, type: LabValueType.string), isNull); // non-quantity
    });
  });
}
