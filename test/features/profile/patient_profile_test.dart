import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/profile/domain/patient_profile.dart';

// Plan 03-08 Task 1 — the PatientProfile model contract (UI-SPEC §5/§7, PAT-02):
// the identity half is assembled from ONE api_get_my_record() result (…0048) —
// name/gender/DoB/appId + the CNIC pulled out of the plaintext `identifiers`
// array (the type=='cnic' value, raw 13 digits, server-decrypted). A malformed
// identifiers entry is skipped, never thrown, so a single bad row can't crash
// the whole hub. The login email is threaded in from the auth session.

void main() {
  group('PatientProfile.fromRecordJson — the api_get_my_record projection', () {
    // The exact shape api_get_my_record() returns for the dev patient (verified
    // against the local stack): identity + a plaintext identifiers array.
    Map<String, dynamic> recordJson() => {
          'id': 'e0000000-0000-0000-0000-0000000000d1',
          'app_id': 'WMH-DBST5QD',
          'given_name': 'Dev',
          'family_name': 'Patient',
          'gender': 'male',
          'birth_date': '1990-04-12',
          'phone': null,
          'managing_organization': null,
          'identifiers': [
            {
              'type': 'cnic',
              'system': 'urn:pk:nadra:cnic',
              'value': '3520112223334',
            },
          ],
        };

    test('maps the identity fields + threads the session email', () {
      final p = PatientProfile.fromRecordJson(
        recordJson(),
        email: 'dev@wumihealth.dev',
      );

      expect(p.appId, 'WMH-DBST5QD');
      expect(p.givenName, 'Dev');
      expect(p.familyName, 'Patient');
      expect(p.gender, 'male');
      expect(p.birthDate, DateTime(1990, 4, 12));
      expect(p.email, 'dev@wumihealth.dev');
      expect(p.displayName, 'Dev Patient');
    });

    test('pulls the raw 13-digit CNIC out of the identifiers array', () {
      final p = PatientProfile.fromRecordJson(recordJson());
      expect(p.cnic, '3520112223334');
      // CNIC stays RAW (no dashes) — the edit screen formats it for display.
      expect(p.cnic, isNot(contains('-')));
    });

    test('returns a null CNIC when no cnic identifier is present', () {
      final json = recordJson()..['identifiers'] = <dynamic>[];
      final p = PatientProfile.fromRecordJson(json);
      expect(p.cnic, isNull);
    });

    test('skips a malformed identifiers entry instead of throwing', () {
      final json = recordJson()
        ..['identifiers'] = <dynamic>[
          'not-a-map',
          {'type': 'cnic'}, // missing value
          {'type': 'passport', 'value': 'AB123'},
        ];
      // Must not throw; and with no well-formed cnic value the CNIC is null.
      final p = PatientProfile.fromRecordJson(json);
      expect(p.cnic, isNull);
    });

    test('a fresh identity-incomplete record yields an empty displayName', () {
      final p = PatientProfile.fromRecordJson({
        'app_id': 'WMH-NEW',
        'given_name': null,
        'family_name': null,
        'identifiers': <dynamic>[],
      });
      expect(p.displayName, isEmpty);
      expect(p.appId, 'WMH-NEW');
    });
  });
}
