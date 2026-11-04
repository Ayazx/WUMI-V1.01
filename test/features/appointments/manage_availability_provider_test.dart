import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/availability_template.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/appointments/providers/manage_availability_provider.dart';

// Plan 07-14 — the availability editor's logic layer (D7-35 / D7-01, UI-SPEC
// surface 13). No live Supabase; the repository is mocked.
//
// ## What every row here is built to DISCRIMINATE (M-025)
//
// A green suite over this model would be worthless if it only checked that the
// parser can parse. Each group below names the SPECIFIC wrong implementation it
// turns RED, because these are the wrong implementations that are actually easy
// to write:
//
//  * ONE authority boolean instead of two — the delegate would get "Add
//    someone", which is the escalation `…0115` shipped two helpers to prevent.
//  * `delegates: []` instead of `null` below the edit gate — the read-only
//    screen would state "no one can edit your times", which the caller has no
//    basis for.
//  * Dropping INACTIVE template rules on read — a closed day could never be
//    re-opened, and re-opening would insert a duplicate rule beside the dormant
//    one on every toggle.
//  * A wall time that is really a `DateTime` — the phase's signature footgun.
//  * ISO weekday (Mon = 1 … Sun = 7) where Postgres `EXTRACT(DOW)` (Sun = 0) is
//    meant — an off-by-one that silently publishes hours on the wrong day.
//  * A "flush only what was never persisted" save — M-024's UI limb, which
//    loses the SECOND edit of a row.

class _MockAvailability extends Mock implements AvailabilityRepository {}

/// A snapshot payload in exactly the shape `api_get_availability_editor`
/// (`…0124`) emits: wall times as `HH:mm` TEXT, dates as `yyyy-MM-dd` TEXT.
///
/// Built from the migration's own `jsonb_build_object` keys rather than from
/// what the Dart model happens to read, so a divergence between the two layers
/// shows up here instead of on a device (M-004).
Map<String, dynamic> _payload({
  bool canEdit = true,
  bool canGrantDelegate = true,
  Object? delegates = const <Map<String, dynamic>>[],
  Object? bookedByDate = const <String, dynamic>{},
  List<Map<String, dynamic>>? weekly,
  List<Map<String, dynamic>>? overrides,
  String? practitionerLabel = 'Dev Doctor',
}) =>
    <String, dynamic>{
      'can_edit': canEdit,
      'can_grant_delegate': canGrantDelegate,
      'practitioner_label': practitionerLabel,
      'timezone': 'Asia/Karachi',
      'today': '2026-07-28',
      'weekly': weekly ??
          <Map<String, dynamic>>[
            {
              'id': 'rule-mon',
              'weekday': 1,
              'starts_at_local': '09:00',
              'ends_at_local': '13:00',
              'slot_minutes': 30,
              'effective_from': '2026-01-01',
              'effective_to': null,
              'active': true,
            },
          ],
      'overrides': overrides ?? const <Map<String, dynamic>>[],
      'delegates': delegates,
      'booked_by_date': bookedByDate,
    };

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // 1. THE TWO AUTHORITY TIERS — the reason `…0124` exists at all
  // ══════════════════════════════════════════════════════════════════════════
  group('the two authority tiers stay separate', () {
    test('a DELEGATE may edit the hours and may NOT grant delegation', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(canEdit: true, canGrantDelegate: false),
      );

      expect(snapshot.canEdit, isTrue);
      // The row that goes RED if one boolean is read under two names. A
      // delegate who could appoint delegates could make their own authority
      // permanent and extend it to anyone (`…0115`'s M-003 note, mutant M-E).
      expect(snapshot.canGrantDelegate, isFalse);
    });

    test('the PRACTITIONER gets both tiers', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(_payload());
      expect(snapshot.canEdit, isTrue);
      expect(snapshot.canGrantDelegate, isTrue);
    });

    test(
        'a NON-DELEGATE gets a readable snapshot with canEdit false — '
        'a read-only state, not an error', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(canEdit: false, canGrantDelegate: false, delegates: null,
            bookedByDate: null),
      );

      expect(snapshot.canEdit, isFalse);
      // The hours themselves ARE readable — `p_practitioner_availability_select`
      // admits a facility colleague — which is what makes the denied state a
      // read-only VIEW rather than a blank screen.
      expect(snapshot.rules, hasLength(1));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2. NULL IS NOT EMPTY — the difference between "you may not see" and "none"
  // ══════════════════════════════════════════════════════════════════════════
  group('delegates and counts are NULL below the edit gate, never empty', () {
    test('null stays null', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(canEdit: false, delegates: null, bookedByDate: null),
      );
      // `isNull`, not `isEmpty`: an empty list would let the UI render
      // "No one else can edit your times." to someone who simply is not allowed
      // to know — a false statement dressed as an observation.
      expect(snapshot.delegates, isNull);
      expect(snapshot.bookedByDate, isNull);
    });

    test('an EMPTY list stays empty and is distinguishable from null', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(_payload());
      expect(snapshot.delegates, isNotNull);
      expect(snapshot.delegates, isEmpty);
    });

    test('a delegate row carries the NAME the client cannot read for itself',
        () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(delegates: [
          {
            'user_id': 'u-nurse',
            'label': 'Sana Nurse',
            'role': 'nurse',
            'granted_at': '2026-07-14',
          },
        ]),
      );

      final delegate = snapshot.delegates!.single;
      expect(delegate.userId, 'u-nurse');
      // `public.profiles` needs `users.view` for another user's row, which a
      // doctor does not hold — so without the server join this is a raw uuid.
      expect(delegate.label, 'Sana Nurse');
      expect(delegate.role, 'nurse');
      expect(delegate.grantedAt?.wireValue, '2026-07-14');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 3. WALL TIME IS NOT AN INSTANT (the phase's Time contract § 1)
  // ══════════════════════════════════════════════════════════════════════════
  group('WallTime round-trips without ever becoming a moment in time', () {
    test('parses and re-emits the server wire form', () {
      final parsed = WallTime.tryParse('09:05')!;
      expect(parsed.hour, 9);
      expect(parsed.minute, 5);
      // Zero-padded, because the `time` parameter is compared as text on the
      // wire and `9:5` is not a `time`.
      expect(parsed.wireValue, '09:05');
    });

    test('refuses garbage rather than defaulting to midnight', () {
      // A silent 00:00 would publish hours nobody set — the "times clustered at
      // 00:00" tell from the UI-SPEC's UAT table.
      expect(WallTime.tryParse('not-a-time'), isNull);
      expect(WallTime.tryParse(null), isNull);
      expect(WallTime.tryParse('25:00'), isNull);
      expect(WallTime.tryParse('09:99'), isNull);
    });

    test('24:00 is accepted — a window may end at the end of its own day', () {
      // `…0115` computes `date + time '24:00:00'` deliberately, because `time`
      // arithmetic wraps modulo 24h. Rejecting it here would refuse a window the
      // server accepts.
      expect(WallTime.tryParse('24:00')?.wireValue, '24:00');
    });

    test('ordering is by minutes-of-day, not by string', () {
      expect(const WallTime(9, 0).compareTo(const WallTime(17, 0)), lessThan(0));
      // The string comparison a naive implementation would use puts "17:00"
      // before "9:00", because '1' < '9'.
      expect(const WallTime(17, 0).compareTo(const WallTime(9, 0)),
          greaterThan(0));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 4. CalendarDate speaks POSTGRES weekdays, not ISO ones
  // ══════════════════════════════════════════════════════════════════════════
  group('CalendarDate.postgresWeekday matches EXTRACT(DOW)', () {
    // These seven dates were READ off the pgTAP fixture header, which measured
    // them on the live stack (`SELECT EXTRACT(DOW …)`), not recalled:
    //   2026-09-06 Sun(0) · 07 Mon(1) · 08 Tue(2) · 09 Wed(3)
    //   2026-09-10 Thu(4) · 11 Fri(5) · 12 Sat(6)
    const expected = <String, int>{
      '2026-09-06': 0,
      '2026-09-07': 1,
      '2026-09-08': 2,
      '2026-09-09': 3,
      '2026-09-10': 4,
      '2026-09-11': 5,
      '2026-09-12': 6,
    };

    test('Sunday is 0 and Saturday is 6', () {
      for (final entry in expected.entries) {
        expect(
          CalendarDate.tryParse(entry.key)!.postgresWeekday,
          entry.value,
          reason: '${entry.key} must map to DOW ${entry.value}; Dart\'s own '
              'DateTime.weekday is ISO (Mon 1 … Sun 7) and would be off by one '
              'on Sunday',
        );
      }
    });

    test('a date is carried as a triple and never converted', () {
      final date = CalendarDate.tryParse('2026-07-31')!;
      expect(date.wireValue, '2026-07-31');
      // plusDays is calendar arithmetic on y/m/d — not `Duration(days:)` on an
      // instant, which lands on the wrong day across a DST boundary.
      expect(date.plusDays(1).wireValue, '2026-08-01');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 5. THE SEVEN DAY ROWS — including the dormant-rule case
  // ══════════════════════════════════════════════════════════════════════════
  group('DayHours.fromSnapshot', () {
    test('seeds exactly seven rows, one per weekday', () {
      final days = DayHours.fromSnapshot(
        AvailabilityEditorSnapshot.fromJson(_payload()),
      );
      expect(days, hasLength(7));
      expect(days.map((d) => d.weekday).toSet(), {0, 1, 2, 3, 4, 5, 6});
    });

    test('an ACTIVE rule opens its day and carries the rule id', () {
      final days = DayHours.fromSnapshot(
        AvailabilityEditorSnapshot.fromJson(_payload()),
      );
      final monday = days.firstWhere((d) => d.weekday == 1);
      expect(monday.open, isTrue);
      expect(monday.ruleId, 'rule-mon');
      expect(monday.start.wireValue, '09:00');
      expect(monday.end.wireValue, '13:00');
      expect(monday.slotMinutes, 30);
    });

    test(
        'an INACTIVE rule renders the day CLOSED and keeps the dormant id — '
        'so re-opening reactivates instead of inserting a duplicate', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(weekly: [
          {
            'id': 'rule-fri-dormant',
            'weekday': 5,
            'starts_at_local': '09:00',
            'ends_at_local': '12:00',
            'slot_minutes': 30,
            'effective_from': '2026-01-01',
            'effective_to': null,
            'active': false,
          },
        ]),
      );

      final friday =
          DayHours.fromSnapshot(snapshot).firstWhere((d) => d.weekday == 5);
      expect(friday.open, isFalse);
      // The two ids are DIFFERENT fields on purpose: `ruleId` is what the save
      // edits, `dormantRuleId` is what it reactivates. A read that dropped
      // inactive rows would leave BOTH null and the save would INSERT a second
      // rule on every toggle.
      expect(friday.ruleId, isNull);
      expect(friday.dormantRuleId, 'rule-fri-dormant');
      // The dormant window is preserved, so re-opening restores the hours the
      // doctor had rather than a blank default.
      expect(friday.start.wireValue, '09:00');
      expect(friday.end.wireValue, '12:00');
    });

    test('a weekday with no rule at all opens closed on the working default',
        () {
      final sunday = DayHours.fromSnapshot(
        AvailabilityEditorSnapshot.fromJson(_payload()),
      ).firstWhere((d) => d.weekday == 0);
      expect(sunday.open, isFalse);
      expect(sunday.ruleId, isNull);
      expect(sunday.dormantRuleId, isNull);
    });

    test('a day with TWO active sessions reports the extra one', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(weekly: [
          {
            'id': 'mon-morning',
            'weekday': 1,
            'starts_at_local': '09:00',
            'ends_at_local': '13:00',
            'slot_minutes': 30,
            'active': true,
          },
          {
            'id': 'mon-evening',
            'weekday': 1,
            'starts_at_local': '17:00',
            'ends_at_local': '20:00',
            'slot_minutes': 30,
            'active': true,
          },
        ]),
      );

      // The editor renders ONE window per day. Silently hiding the evening
      // clinic — or silently overwriting it — would both be worse than saying
      // it exists, which is what this count drives.
      expect(extraRuleCount(snapshot, 1), 1);
      final monday =
          DayHours.fromSnapshot(snapshot).firstWhere((d) => d.weekday == 1);
      // The FIRST window by start time, deterministically.
      expect(monday.ruleId, 'mon-morning');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 6. THE SAVE DIFF — and M-024's UI limb, the RE-EDIT after a commit
  // ══════════════════════════════════════════════════════════════════════════
  group('the save diff', () {
    test('an untouched row is not dirty', () {
      final baseline = DayHours.fromSnapshot(
        AvailabilityEditorSnapshot.fromJson(_payload()),
      ).firstWhere((d) => d.weekday == 1);
      expect(baseline.differsFrom(baseline), isFalse);
    });

    test('every stored field makes a row dirty', () {
      final baseline = DayHours.blank(1);
      expect(baseline.copyWith(open: true).differsFrom(baseline), isTrue);
      expect(
        baseline.copyWith(start: const WallTime(8, 0)).differsFrom(baseline),
        isTrue,
      );
      expect(
        baseline.copyWith(end: const WallTime(18, 0)).differsFrom(baseline),
        isTrue,
      );
      expect(baseline.copyWith(slotMinutes: 20).differsFrom(baseline), isTrue);
    });

    test(
        'a SECOND edit after a save is still dirty — the diff is against the '
        'RE-SEEDED baseline, never against "has it ever been persisted"', () {
      // M-024 in its UI form. The original was a data-entry grid whose "flush
      // before publish" guarded on "not yet persisted", so the second edit of an
      // already-saved row was silently dropped.
      final first = DayHours.blank(1);
      final edited = first.copyWith(open: true, slotMinutes: 20);
      expect(edited.differsFrom(first), isTrue);

      // …the save lands, and the baseline is re-seeded FROM the saved state.
      final savedBaseline = edited;
      expect(edited.differsFrom(savedBaseline), isFalse);

      // …now the user edits the same row again.
      final reEdited = edited.copyWith(slotMinutes: 45);
      expect(
        reEdited.differsFrom(savedBaseline),
        isTrue,
        reason: 'the re-edit must still flush; a guard on "never persisted" '
            'would drop it',
      );
    });

    test(
        'Copy Monday keeps each target day\'s OWN rule identity, so the save '
        'edits Tuesday\'s rule rather than repointing it at Monday\'s', () {
      final monday = DayHours.blank(1).copyWith(
        open: true,
        start: const WallTime(9, 0),
        end: const WallTime(13, 0),
        slotMinutes: 20,
      );
      const tuesday = DayHours(
        weekday: 2,
        open: false,
        start: WallTime(10, 0),
        end: WallTime(12, 0),
        slotMinutes: 30,
        ruleId: 'rule-tue',
      );

      final copied = tuesday.adoptHoursFrom(monday);
      expect(copied.open, isTrue);
      expect(copied.start, const WallTime(9, 0));
      expect(copied.slotMinutes, 20);
      expect(copied.weekday, 2);
      // The row that goes RED if the copy takes the whole object: Tuesday's save
      // would then UPDATE Monday's rule and Tuesday would never change.
      expect(copied.ruleId, 'rule-tue');
    });

    test('a window whose end is not after its start is refused before save',
        () {
      final inverted = DayHours.blank(1).copyWith(
        open: true,
        start: const WallTime(17, 0),
        end: const WallTime(9, 0),
      );
      // Mirrors `…0115`'s own CHECK, so the UI refuses what the server would
      // refuse instead of surfacing a raw constraint violation.
      expect(inverted.isWellFormed, isFalse);
      expect(DayHours.blank(1).copyWith(open: true).isWellFormed, isTrue);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 7. THE CLOSE-WITH-BOOKINGS COUNT, and the OVERRIDE-BEATS-TEMPLATE rule
  // ══════════════════════════════════════════════════════════════════════════
  group('booked counts', () {
    test('bookedOnWeekday sums ONLY the dates that fall on that weekday', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(bookedByDate: <String, dynamic>{
          '2026-09-07': 2, // Monday
          '2026-09-14': 1, // Monday
          '2026-09-08': 5, // Tuesday — must NOT be counted for Monday
        }),
      );

      // 3, not 8: an implementation that summed the whole map would report the
      // Tuesday bookings as being inside the hours you just closed on Monday.
      expect(snapshot.bookedOnWeekday(1), 3);
      expect(snapshot.bookedOnWeekday(2), 5);
      expect(snapshot.bookedOnWeekday(3), 0);
    });

    test('bookedOnDate answers the per-date question from the same map', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(bookedByDate: <String, dynamic>{'2026-09-07': 2}),
      );
      // One map, both questions — so the weekday total and the date total can
      // never disagree about the same appointments.
      expect(snapshot.bookedOnDate(CalendarDate.tryParse('2026-09-07')!), 2);
      expect(snapshot.bookedOnDate(CalendarDate.tryParse('2026-09-08')!), 0);
    });

    test('a caller below the edit gate counts zero rather than crashing', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(canEdit: false, bookedByDate: null),
      );
      expect(snapshot.bookedOnWeekday(1), 0);
    });

    test('bookedOnWeekdays adds EQUAL per-day counts instead of collapsing them',
        () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(bookedByDate: <String, dynamic>{
          '2026-09-07': 3, // Monday
          '2026-09-09': 3, // Wednesday — the SAME count, deliberately
        }),
      );

      // 6, not 3. The screen used to build a `Set<int>` OF COUNTS and sum it,
      // so two closed weekdays carrying an equal number of bookings collapsed
      // to `{3}` and the advisory understated exactly the figure it exists to
      // raise. Equal counts are the case that discriminates — with 3 and 4 the
      // broken implementation is also right.
      expect(snapshot.bookedOnWeekdays(<int>[1, 3]), 6);

      // A weekday named twice is still one weekday's bookings.
      expect(snapshot.bookedOnWeekdays(<int>[1, 1]), 3);
      expect(snapshot.bookedOnWeekdays(const <int>[]), 0);
    });
  });

  group('overrides', () {
    test('a closed override and a custom one parse into distinct shapes', () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(overrides: [
          {
            'id': 'ov-closed',
            'override_date': '2026-07-31',
            'kind': 'closed',
            'starts_at_local': null,
            'ends_at_local': null,
            'slot_minutes': null,
            'reason': 'Eid holiday',
          },
          {
            'id': 'ov-custom',
            'override_date': '2026-08-01',
            'kind': 'custom',
            'starts_at_local': '10:00',
            'ends_at_local': '12:00',
            'slot_minutes': 20,
            'reason': null,
          },
        ]),
      );

      final closed = snapshot.overrides.first;
      expect(closed.closed, isTrue);
      expect(closed.start, isNull);
      expect(closed.reason, 'Eid holiday');

      final custom = snapshot.overrides.last;
      // The row that goes RED if `kind` is read as a truthy string rather than
      // compared to 'closed' — a `custom` override would then close the day.
      expect(custom.closed, isFalse);
      expect(custom.start?.wireValue, '10:00');
      expect(custom.slotMinutes, 20);
    });

    test('an override is PAST relative to the FACILITY today, not the device',
        () {
      final snapshot = AvailabilityEditorSnapshot.fromJson(
        _payload(overrides: [
          {'id': 'a', 'override_date': '2026-07-27', 'kind': 'closed'},
          {'id': 'b', 'override_date': '2026-07-29', 'kind': 'closed'},
        ]),
      );

      // `today` came from the server (`(now() AT TIME ZONE <facility zone>)`),
      // which is the whole point: a clinic in Karachi before 05:00 local is
      // still on the previous UTC date, and a device-derived "today" would mark
      // the wrong override as past.
      expect(snapshot.today.wireValue, '2026-07-28');
      expect(
        snapshot.overrides.first.date.compareTo(snapshot.today),
        lessThan(0),
      );
      expect(
        snapshot.overrides.last.date.compareTo(snapshot.today),
        greaterThan(0),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 8. THE ROUTE SENTINEL — one resolution shared with the Schedule tab
  // ══════════════════════════════════════════════════════════════════════════
  group('availabilityEditorTarget', () {
    late _MockAvailability repository;

    setUp(() {
      repository = _MockAvailability();
    });

    ProviderContainer containerWith({
      String? selfPractitionerId,
      String? organizationId,
      String? pickedSubject,
    }) {
      final container = ProviderContainer(
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(repository),
          scheduleContextProvider.overrideWith((ref) async => ScheduleContext(
                selfPractitionerId: selfPractitionerId,
                organizationId: organizationId,
              )),
        ],
      );
      if (pickedSubject != null) {
        container.read(scheduleSubjectProvider.notifier).select(pickedSubject);
      }
      addTearDown(container.dispose);
      return container;
    }

    test('the `me` sentinel resolves to the acting doctor\'s own practitioner',
        () async {
      final container = containerWith(
        selfPractitionerId: 'prac-self',
        organizationId: 'org-1',
      );

      final target = await container.read(
        availabilityEditorTargetProvider(kAvailabilitySelfSentinel).future,
      );

      expect(target?.practitionerId, 'prac-self');
      expect(target?.organizationId, 'org-1');
    });

    test(
        'the sentinel follows the Schedule tab\'s PICKED doctor for a nurse, '
        'so the two surfaces can never disagree about whose calendar is open',
        () async {
      final container = containerWith(
        // A nurse has no practitioner row of their own (`…0066` mints one only
        // for a provider who issues a badge).
        organizationId: 'org-1',
        pickedSubject: 'prac-doctor',
      );

      final target = await container.read(
        availabilityEditorTargetProvider(kAvailabilitySelfSentinel).future,
      );

      expect(target?.practitionerId, 'prac-doctor');
    });

    test('an EXPLICIT practitioner id is used as-is', () async {
      final container = containerWith(
        selfPractitionerId: 'prac-self',
        organizationId: 'org-1',
      );

      final target = await container
          .read(availabilityEditorTargetProvider('prac-other').future);

      // Not the sentinel, so the caller's own row must NOT win — this is how a
      // delegate opens the doctor's calendar from a link.
      expect(target?.practitionerId, 'prac-other');
      expect(target?.organizationId, 'org-1');
    });

    test('no facility resolves to null — a real state, not a failure',
        () async {
      final container = containerWith(selfPractitionerId: 'prac-self');
      final target = await container.read(
        availabilityEditorTargetProvider(kAvailabilitySelfSentinel).future,
      );
      expect(target, isNull);
    });

    test('a nurse who has picked nobody resolves to null', () async {
      final container = containerWith(organizationId: 'org-1');
      final target = await container.read(
        availabilityEditorTargetProvider(kAvailabilitySelfSentinel).future,
      );
      expect(target, isNull);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 9. THE EDITOR PROVIDER reaches the RIGHT RPC with the RIGHT pair
  // ══════════════════════════════════════════════════════════════════════════
  group('availabilityEditor', () {
    test('a null target reads nothing at all', () async {
      final repository = _MockAvailability();
      final container = ProviderContainer(
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final snapshot =
          await container.read(availabilityEditorProvider(null).future);

      expect(snapshot, isNull);
      // M-045's shape, inverted: proving a call is NOT made matters as much as
      // proving one is. A read fired with a null target would hit the server
      // with nulls and raise `invalid_arguments`.
      verifyNever(() => repository.editorSnapshot(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            errorMessage: any(named: 'errorMessage'),
          ));
    });

    test('a resolved target passes BOTH ids through to the RPC', () async {
      final repository = _MockAvailability();
      final expected = AvailabilityEditorSnapshot.fromJson(_payload());
      when(() => repository.editorSnapshot(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) async => expected);

      final container = ProviderContainer(
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      const target = AvailabilityEditorTarget(
        practitionerId: 'prac-1',
        organizationId: 'org-1',
      );
      final snapshot =
          await container.read(availabilityEditorProvider(target).future);

      expect(snapshot?.canEdit, isTrue);
      // The ARGUMENTS, not merely that something was called — the editor is
      // scoped to a (practitioner, facility) PAIR and swapping them would read
      // a different calendar entirely.
      verify(() => repository.editorSnapshot(
            practitionerId: 'prac-1',
            organizationId: 'org-1',
          )).called(1);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 10. THE STAFF SEARCH is debounced by a 3-character floor
  // ══════════════════════════════════════════════════════════════════════════
  group('delegateCandidates', () {
    test('a query under 3 characters never reaches the rate-limited RPC',
        () async {
      final repository = _MockAvailability();
      final container = ProviderContainer(
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(delegateCandidatesProvider('').future),
          isEmpty);
      expect(await container.read(delegateCandidatesProvider('an').future),
          isEmpty);

      // `api_search_consent_grantees` charges its 120-per-hour budget BEFORE
      // any matching work (`…0045:100`), so a short query that still called it
      // would burn a staff member's hour for nothing.
      verifyNever(() => repository.searchStaff(
            query: any(named: 'query'),
            errorMessage: any(named: 'errorMessage'),
            reasonMessage: any(named: 'reasonMessage'),
          ));
    });

    test('a 3-character query is passed through TRIMMED', () async {
      final repository = _MockAvailability();
      when(() => repository.searchStaff(
            query: any(named: 'query'),
            errorMessage: any(named: 'errorMessage'),
            reasonMessage: any(named: 'reasonMessage'),
          )).thenAnswer((_) async => const [
            DelegateCandidate(userId: 'u1', label: 'Sana Nurse', role: 'nurse'),
          ]);

      final container = ProviderContainer(
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final results =
          await container.read(delegateCandidatesProvider('  San  ').future);

      expect(results.single.label, 'Sana Nurse');
      verify(() => repository.searchStaff(query: 'San')).called(1);
    });
  });
}
