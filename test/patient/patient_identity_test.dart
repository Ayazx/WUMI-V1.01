// PatientIdentity model — unit assertion that it holds a LIST of identifiers so a CNIC AND a
// passport can coexist on one patient (H5, founder-confirmed 2026-06-30). Mirrors the
// `patient_identifiers` child-table shape proven at the DB level in
// `supabase/tests/identity_test.sql` (tests 3/5/6) — this file proves the Flutter-side model
// shape only, no DB/network access.

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';

void main() {
  group('PatientIdentity model (multi-identifier, H5)', () {
    test('a PatientIdentity can hold BOTH a CNIC and a passport identifier at once', () {
      const identity = PatientIdentity(
        id: '11111111-1111-1111-1111-111111111111',
        appId: 'WMH-ABCDEFGN',
        cardToken: 'opaque-token-value',
        identifiers: [
          PatientIdentifier(
            type: PatientIdentifierType.cnic,
            system: 'urn:pk:nadra:cnic',
            displayValue: '12345-1234567-1',
          ),
          PatientIdentifier(
            type: PatientIdentifierType.passport,
            system: 'urn:pk:passport',
            displayValue: 'AB1234567',
          ),
        ],
      );

      expect(identity.identifiers, hasLength(2));
      expect(
        identity.identifiers.map((i) => i.type),
        containsAll(<PatientIdentifierType>[
          PatientIdentifierType.cnic,
          PatientIdentifierType.passport,
        ]),
      );
    });

    test('a PatientIdentity with no identifier yet has an EMPTY list (D2-02 "none-yet" case, '
        'not a sentinel "none" entry)', () {
      const identity = PatientIdentity(
        id: '22222222-2222-2222-2222-222222222222',
        appId: 'WMH-1234567B',
        cardToken: 'opaque-token-value-2',
        identifiers: [],
      );

      expect(identity.identifiers, isEmpty);
    });

    test('identifiers is a List (not a single nullable field) — the model type itself proves '
        'the multi-identifier shape at compile time', () {
      const identity = PatientIdentity(
        id: '33333333-3333-3333-3333-333333333333',
        appId: 'WMH-ZZZZZZZJ',
        cardToken: 'opaque-token-value-3',
        identifiers: [],
      );
      expect(identity.identifiers, isA<List<PatientIdentifier>>());
    });
  });
}
