// ─────────────────────────────────────────────────────────────────────────────
// DF-114 (`…0123`) — the cache key for the AUDITED patient-label read.
//
// This is three lines of pure function with a security-adjacent consequence, so
// it gets its own tiny suite rather than being trusted by inspection.
//
// `api_get_appointment_patient_labels` writes ONE `authz.audit_log` READ row per
// CALL, and `schedulePatientLabelsProvider` is a Riverpod family keyed on this
// string. So the key IS the number of audited reads: two keys that describe the
// same set of appointments mean two rows in a patient's access trail for one
// glance at a schedule, and a key that collides across different sets would show
// one patient's name against another's row.
//
// The two properties below are exactly those two failure modes, and each
// assertion is written so that removing the corresponding line of the
// implementation turns it RED (order-insensitivity fails without the sort;
// dedup fails without the toSet).
// ─────────────────────────────────────────────────────────────────────────────
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/appointments/providers/provider_schedule_provider.dart';

void main() {
  group('scheduleLabelKey', () {
    test('is ORDER-INSENSITIVE — the same day reached two ways is ONE key', () {
      // The schedule renders rows sorted by start time; the week view and a
      // realtime reconcile can hand the same ids in a different order. Without
      // the sort each order is a separate family entry and a separate AUDITED
      // read of the same patients.
      final ascending = scheduleLabelKey(<String>['aaa', 'bbb', 'ccc']);
      final descending = scheduleLabelKey(<String>['ccc', 'bbb', 'aaa']);
      final shuffled = scheduleLabelKey(<String>['bbb', 'ccc', 'aaa']);

      expect(ascending, descending);
      expect(ascending, shuffled);
      expect(ascending, 'aaa,bbb,ccc');
    });

    test('DEDUPLICATES — a repeated id does not change the key', () {
      expect(
        scheduleLabelKey(<String>['aaa', 'bbb', 'aaa']),
        scheduleLabelKey(<String>['bbb', 'aaa']),
      );
    });

    test('DISCRIMINATES — a different id set is a different key', () {
      // The inverse property, and the one that matters for correctness rather
      // than cost: if two different sets collapsed to one key, the cached map
      // would be served for appointments it does not describe.
      expect(
        scheduleLabelKey(<String>['aaa', 'bbb']) ==
            scheduleLabelKey(<String>['aaa', 'ccc']),
        isFalse,
      );
      expect(
        scheduleLabelKey(<String>['aaa']) ==
            scheduleLabelKey(<String>['aaa', 'bbb']),
        isFalse,
      );
    });

    test('an EMPTY set is the empty key — the provider short-circuits on it '
        'rather than calling an audited read with nothing to label', () {
      expect(scheduleLabelKey(const <String>[]), '');
    });
  });
}
