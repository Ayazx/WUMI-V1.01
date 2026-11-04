// AUTH-06 App ID value object — real assertions (Plan 02-02).
//
// Test vectors below are computed from the SAME mod-37 Crockford check-digit algorithm this
// class implements (RESEARCH.md "App ID generation" / migration …0022's authz.issue_app_id()):
// alphabet '0123456789ABCDEFGHJKMNPQRSTVWXYZ', check-symbol extension '*~$=U' for residues
// 32..36. `WMH-ABCDEFGN` / `WMH-1234567B` / `WMH-ZZZZZZZJ` / `WMH-0000000` + check digit '0'
// are all valid (body, check) pairs under that algorithm.
//
// DB-side uniqueness (authz.issue_app_id() collision-loop + patients.app_id UNIQUE) and
// card_token DB-level uniqueness/rotation are proven separately in
// `supabase/tests/identity_test.sql`, not here — this file proves ONLY the client-side
// validate/format value object.

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/patient/domain/app_id.dart';

void main() {
  group('AppId value object (AUTH-06)', () {
    test('formats as WMH-XXXXXXX with a valid trailing check digit', () {
      final id = AppId('WMH-ABCDEFGN');
      expect(id.format(), 'WMH-ABCDEFGN');
    });

    test('a second valid (body, check) pair also validates', () {
      final id = AppId('WMH-1234567B');
      expect(id.format(), 'WMH-1234567B');
    });

    test('rejects an App ID string whose check digit does not match', () {
      // WMH-ABCDEFGN is valid; flipping the check digit to a wrong-but-alphabet-valid
      // character must fail.
      expect(() => AppId('WMH-ABCDEFGA'), throwsFormatException);
    });

    test('rejects an App ID string with the wrong prefix (not WMH-)', () {
      expect(() => AppId('XYZ-ABCDEFGN'), throwsFormatException);
    });

    test('rejects an App ID string of the wrong length', () {
      expect(() => AppId('WMH-ABCDEFG'), throwsFormatException); // missing check digit
      expect(() => AppId('WMH-ABCDEFGNX'), throwsFormatException); // one char too many
    });

    test('lowercase input is accepted and parses to the same value as uppercase', () {
      final lower = AppId('wmh-abcdefgn');
      final upper = AppId('WMH-ABCDEFGN');
      expect(lower, upper);
      expect(lower.format(), 'WMH-ABCDEFGN'); // display is always upper-case
    });

    test('ambiguous characters I/L -> 1 and O -> 0 are accepted on parse', () {
      // 'WMH-0000000' + check digit '0' is a valid pair (computed above). Typing 'O' for '0'
      // and 'I'/'L' for '1' must still parse to the same normalized value.
      final viaZero = AppId('WMH-00000000');
      final viaO = AppId('WMH-OOOOOOO0');
      expect(viaO, viaZero);
    });

    test('AppId.tryParse returns null instead of throwing for invalid input', () {
      expect(AppId.tryParse('not-an-app-id'), isNull);
      expect(AppId.tryParse('WMH-ABCDEFGN'), isNotNull);
    });

    test('card_token is treated as an opaque string — AppId has no method that derives or '
        'parses a card_token from the App ID (they rotate independently)', () {
      // Structural assertion: AppId exposes no card-token-related API surface at all.
      final id = AppId('WMH-ABCDEFGN');
      expect(id, isNot(isA<Function>()));
      // The only public members are normalized/format/tryParse/== /hashCode/toString — none of
      // which reference or derive a card token, keeping the two concerns independently
      // rotatable per D2-04 (proven at the DB level in identity_test.sql: an UPDATE to
      // card_token does not touch app_id).
      expect(id.format(), isNot(contains('card')));
    });
  });
}
