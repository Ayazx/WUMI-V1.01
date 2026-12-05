// ════════════════════════════════════════════════════════════════════════════
// TimelineEntry — the CLOSED `entry_type` wire contract (WR-07).
//
// ⚠ THE PROPERTY THIS FILE EXISTS FOR (review finding M2 — an ORDERING bug):
//   `api_get_my_timeline` speaks a CLOSED vocabulary, and `_entryTypeFromWire`
//   THROWS on any value it does not know — deliberately, so contract drift fails
//   loudly instead of rendering a row behind the wrong icon. That makes a new
//   SERVER entry_type a CRASH, not a cosmetic gap: it takes down the patient's
//   whole record page, not one row.
//
//   Migration …0108 (Phase 6, plan 06-08 — the SAME plan as this test) started
//   emitting 'medication_dispense'. The fix for M2 was ORDERING: land the client
//   arm in the same wave as the emit, so the emit can never reach a device that
//   does not understand it. This file is that fix's regression guard.
//
//   ⚠ The fix is ORDERING, NOT TOLERANCE. `throwsOnUnknown` below is as
//   load-bearing as `parsesMedicationDispense`: "fixing" a future crash by
//   softening the throw to a silent default would mis-file real clinical records
//   under the wrong type forever, which is worse than a loud failure. If you are
//   here because a NEW entry_type crashed the timeline, add its arm — do not
//   weaken this test.
// ════════════════════════════════════════════════════════════════════════════

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';

/// One element of the `api_get_my_timeline` jsonb array, shaped exactly as
/// …0108's medication_dispense branch projects it (entry_type · resource_id ·
/// occurred_at · title · narrative NULL · facility_id · status · the three
/// booleans). Overridable so each test varies ONE field.
Map<String, dynamic> _wireRow({
  required String entryType,
  String? title,
  String? status,
}) => <String, dynamic>{
  'entry_type': entryType,
  'resource_id': 'd1e2f3a4-0000-0000-0000-000000000001',
  'occurred_at': '2026-07-17T09:30:00.000Z',
  'title': title ?? 'Amoxil 500mg',
  'narrative': null,
  'facility_id': 'f1e2d3c4-0000-0000-0000-0000000000f1',
  'status': status ?? 'completed',
  'is_self_authored': false,
  'is_vaulted': false,
  'is_vault_member': false,
};

void main() {
  test('the server provisional flag takes precedence over legacy status inference', () {
    TimelineEntry decoded(String type, String? status, [bool? flag]) =>
        TimelineEntry.fromJson({
          'entry_type': type,
          'resource_id': 'synthetic-record',
          'status': status,
          if (flag != null) 'is_provisional': flag,
        });

    expect(decoded('diagnostic_report', 'registered').isProvisional, isTrue);
    expect(decoded('observation', 'preliminary').isProvisional, isTrue);
    expect(decoded('diagnostic_report', 'registered', false).isProvisional, isFalse);
    expect(decoded('diagnostic_report', null, true).isProvisional, isTrue);
    expect(decoded('observation', 'unknown').isProvisional, isFalse);
    expect(decoded('encounter', 'registered').isProvisional, isFalse);
  });

  group('TimelineEntryType wire contract', () {
    test(
      'M2: "medication_dispense" parses to medicationDispense and does NOT throw '
      '(…0108 emits this — an unknown arm crashes the whole record page)',
      () {
        final entry = TimelineEntry.fromJson(
          _wireRow(entryType: 'medication_dispense'),
        );

        expect(entry.entryType, TimelineEntryType.medicationDispense);
        expect(entry.title, 'Amoxil 500mg');
        expect(entry.status, 'completed');
        // …0108 projects a dispense as non-vaultable in its own right; it inherits
        // its PARENT prescription's masking server-side (D6-11/31, T-06-37).
        expect(entry.isVaulted, isFalse);
        expect(entry.isVaultMember, isFalse);
        expect(entry.narrative, isNull);
      },
    );

    test('medicationDispense round-trips through entryTypeToWire (the p_types filter)', () {
      expect(
        TimelineEntry.entryTypeToWire(TimelineEntryType.medicationDispense),
        'medication_dispense',
      );
      // Round-trip: the timeline screen's type chips send entryTypeToWire into
      // p_types and the RPC echoes entry_type back. A one-way mapping would make
      // the "Dispensed" filter return nothing while looking wired up.
      expect(
        TimelineEntry.fromJson(
          _wireRow(
            entryType: TimelineEntry.entryTypeToWire(
              TimelineEntryType.medicationDispense,
            ),
          ),
        ).entryType,
        TimelineEntryType.medicationDispense,
      );
    });

    test('EVERY TimelineEntryType round-trips — no arm is one-way', () {
      // Guards the whole vocabulary, not just the new arm: a value added to
      // entryTypeToWire but forgotten in _entryTypeFromWire (or vice versa) is
      // exactly the M2 shape, one release later. Enumerated from .values, so a
      // future arm is covered without editing this test (M-042: point the guard
      // at every member of the family, not the one that prompted it).
      for (final type in TimelineEntryType.values) {
        final wire = TimelineEntry.entryTypeToWire(type);
        expect(
          TimelineEntry.fromJson(_wireRow(entryType: wire)).entryType,
          type,
          reason: 'TimelineEntryType.${type.name} did not round-trip via "$wire"',
        );
      }
    });

    test(
      'an UNKNOWN non-null entry_type STILL throws — contract drift stays loud '
      '(do NOT weaken this to a silent default)',
      () {
        expect(
          () => TimelineEntry.fromJson(
            _wireRow(entryType: 'medication_statement'),
          ),
          throwsA(isA<StateError>()),
        );
      },
    );

    test('a NULL entry_type still defaults rather than crashing the page load', () {
      // WR-07's asymmetry, asserted so the medicationDispense arm cannot be read
      // as licence to make the whole parser tolerant: an ABSENT discriminator
      // gets a safe default (one bad row must not take down the list), while an
      // UNRECOGNIZED one throws. Those are different failures.
      final row = _wireRow(entryType: 'encounter')..['entry_type'] = null;
      expect(TimelineEntry.fromJson(row).entryType, TimelineEntryType.encounter);
    });
  });
}
