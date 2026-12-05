@Skip(
  'LIVE-STACK LEG — opt in, exactly like the two shell harnesses beside it. It needs the local '
  'Supabase stack (docker) up, so it is skipped in the default `flutter test` run and executed '
  'explicitly: '
  'flutter test --run-skipped test/features/appointments/booking_race_client_test.dart',
)
library;

// ═══════════════════════════════════════════════════════════════════════════
// Phase-7 — THE APP-LEVEL CONCURRENT-BOOKING HAMMER (APPT-02 / D7-14, leg 3).
// ═══════════════════════════════════════════════════════════════════════════
// ── WHY A THIRD LEG AT ALL ─────────────────────────────────────────────────
// D7-14 proves the no-double-book guarantee three ways, and each leg covers a
// blind spot of the others:
//
//   1. `supabase/tests/race/appointment_booking_race.sh` — two REAL psql
//      sessions. Proves the DB-level guarantee, with the wait_event_type='Lock'
//      gate refusing to report a pass on two merely-sequential calls.
//   2. `supabase/tests/race/mutate_and_run.sh` — the mutation proof. Proves leg
//      1 can go RED when the constraint is broken (a green race over an
//      unmutated constraint proves nothing, M-025/M-044).
//   3. THIS FILE — the CLIENT leg. Legs 1 and 2 both run inside the database,
//      through psql, on hand-held transactions. They say NOTHING about the path
//      the app actually takes: N independent HTTP requests, each of which
//      PostgREST runs in its OWN transaction with no coordination between them,
//      decoded by the Dart client. That is a genuinely different arbitration
//      shape, and it is the one a real user hits.
//
// ── WHAT IT ASSERTS, AND HOW EACH ASSERTION CAN GO RED ─────────────────────
//   • EXACTLY ONE of N concurrent calls is told `booked: true`. Two winners
//     means the guarantee is gone (SC#2). Zero means nothing booked at all.
//   • EVERY loser carries the TYPED `slot_taken` — never an exception, never a
//     silent null. A repository that swallowed the payload, or a server that
//     RAISEd instead of returning, breaks this.
//   • EVERY loser carries a NON-EMPTY `next_free` recovery payload (D7-13), and
//     the contested slot is NOT offered back inside it. This is the assertion
//     that stops the recovery card being decorative (M-045: an affordance the
//     server never feeds is an unbuilt feature that reads as done).
//   • EXACTLY ONE row exists in the database afterwards — read back server-side,
//     because what the RPC TOLD each caller and what actually exists are two
//     different claims, and the 06-04 read-then-update mutation produced exactly
//     the state where they disagree.
//
// Deliberately NOT asserted: realtime push timing (M-029 — `flutter_test`'s pump
// clock is not socket I/O; the live push is a manual leg).
//
// ── WHY IT IS @Skip-GATED RATHER THAN PART OF THE DEFAULT SUITE ────────────
// It talks to the local stack over HTTP and seeds its fixtures through docker,
// so in an environment without the stack it would fail for a reason that has
// nothing to do with the code under test. The two shell harnesses beside it are
// not in the default suite either, for the same reason. ⚠ M-025: that means a
// default `flutter test` run reports NOTHING about this file — the only evidence
// it works is an explicit `--run-skipped` run with its output recorded.
//
// ── WHAT 07-12 ADDED, AND WHY IT IS A SECOND TEST RATHER THAN AN EDIT ──────
// Leg 3 above fires raw `client.rpc(...)` calls and reads the JSON. That proves
// the SERVER arbitrates correctly over HTTP, and says nothing about whether the
// app's own seam survives it. Leg 3b (the second test below) therefore fires the
// same N-way race through `AppointmentRepository.book` — the exact method the
// confirm sheet calls — and asserts that every loser arrives as a
// `BookingResult` whose `slotTaken` is true and whose `nextFree` parses into
// non-empty `FreeSlot`s. That list IS the recovery card's input, so this is what
// makes "the loser reaches the recovery card" a measured claim rather than a
// design intention (M-045). The widget half — that the card actually renders
// those alternatives and that tapping one re-books — is
// `book_appointment_screen_test.dart`, which runs in the DEFAULT suite.
//
// ⚠ THIS FILE REMAINS `@Skip`-GATED, deliberately (07-05's decision, unchanged).
// It needs docker and the local stack, so in an environment without them it
// would fail for a reason unrelated to the code — exactly like the two shell
// harnesses beside it. The consequence is stated rather than hidden: a default
// `flutter test` reports NOTHING about either leg (M-025), and the only evidence
// is an explicit `--run-skipped` run with its output recorded. DF-106 tracks
// that no automated gate runs any of the three legs.
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';

/// The local stack as reached from the HOST (`flutter test` runs on the host VM).
/// `10.0.2.2` is the ANDROID EMULATOR's NAT alias for the same stack and is wrong here.
const String kHostSupabaseUrl = 'http://127.0.0.1:64321';

/// The local publishable key (`config/dev.json`) — a well-known local-only value.
const String kLocalPublishableKey = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH';

const String kDbContainer = 'supabase_db_wumi-health';

/// Fixed-UUID cohort, `dce…`, distinct from the shell harness's `bce…` so the two
/// can never collide if they are ever run at the same time.
const String kAuthUser = 'dce00000-0000-0000-0000-0000000000a1';
const String kPatient = 'dce00000-0000-0000-0000-0000000000b1';
const String kDocUser = 'dce00000-0000-0000-0000-0000000000d1';
const String kPract = 'dce00000-0000-0000-0000-0000000000c1';
const String kFacility = 'dce00000-0000-0000-0000-0000000000f1';
const String kEmail = 'race_client@test.wumi';
const String kPassword = 'Wumi@DevTest2026';

/// Number of concurrent bookings fired at the one window.
const int kConcurrency = 16;

/// Runs SQL inside the stack's database container, piping it on STDIN.
///
/// The SQL is PIPED rather than handed over as a `-f /tmp/…` path: a POSIX path
/// crossing an interpreter boundary on Windows is rewritten before the container
/// ever sees it, so the file silently never arrives (ledger M-044). Removing the
/// path layer is the fix; out-quoting it is not.
Future<String> psql(String sql, {bool allowFailure = false}) async {
  final proc = await Process.start(
    'docker',
    <String>[
      'exec', '-i', kDbContainer,
      'psql', '-U', 'postgres', '-d', 'postgres', '-qtAX',
      if (!allowFailure) '-v', if (!allowFailure) 'ON_ERROR_STOP=1',
    ],
    runInShell: true,
  );
  proc.stdin.write(sql);
  await proc.stdin.close();
  final out = await proc.stdout.transform(utf8.decoder).join();
  final err = await proc.stderr.transform(utf8.decoder).join();
  final code = await proc.exitCode;
  if (code != 0 && !allowFailure) {
    fail('psql exited $code\nSQL:\n$sql\nSTDERR:\n$err\nSTDOUT:\n$out');
  }
  return out.trim();
}

Future<void> cleanup() => psql(
      '''
DELETE FROM auth.identities WHERE user_id IN ('$kAuthUser','$kDocUser');
DELETE FROM public.appointments WHERE practitioner_id = '$kPract' OR patient_id = '$kPatient';
DELETE FROM public.practitioner_availability WHERE practitioner_id = '$kPract';
DELETE FROM public.practitioners        WHERE id = '$kPract';
DELETE FROM public.patients             WHERE id = '$kPatient';
DELETE FROM public.facility_memberships WHERE user_id = '$kDocUser';
DELETE FROM public.facilities           WHERE id = '$kFacility';
DELETE FROM auth.users WHERE id IN ('$kAuthUser','$kDocUser');
''',
      allowFailure: true,
    );

// The widget binding deliberately blocks normal HTTP. Only this opt-in client
// talks over a real socket, to the fixed loopback stack above.
class _LocalStackHttp extends HttpOverrides {}

void main() {
  late IOClient localHttp;
  late SupabaseClient client;
  late String winStart;
  late String winEnd;
  // A SECOND contested window, so leg 3b races a slot leg 3 has not already
  // filled. Sharing one window would make 3b's "exactly one winner" trivially
  // true — zero winners and one pre-existing row read the same way from the
  // outside, which is the shape a careless harness passes on.
  late String repoStart;
  late String repoEnd;

  setUpAll(() async {
    localHttp = IOClient(_LocalStackHttp().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT');
    client = SupabaseClient(kHostSupabaseUrl, kLocalPublishableKey,
        httpClient: localHttp);
    // Re-clean on entry so a killed run self-heals.
    await cleanup();

    // The password is hashed by Postgres with the same bcrypt GoTrue uses, which is how
    // `supabase/seed.sql` mints every dev account — so `signInWithPassword` below gets a REAL
    // JWT and `auth.uid()` resolves inside the RPC. A service-role key cannot stand in: it
    // carries no `sub`, so the RPC would refuse it as `not_authenticated`.
    await psql('''
INSERT INTO auth.users
  (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
   raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES
  ('00000000-0000-0000-0000-000000000000','$kAuthUser','authenticated','authenticated','$kEmail',
   extensions.crypt('$kPassword', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now()),
  ('00000000-0000-0000-0000-000000000000','$kDocUser','authenticated','authenticated','race_client_doc@test.wumi',
   extensions.crypt('$kPassword', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now());

-- GoTrue's token columns MUST be '' and never NULL, and an email IDENTITY row must exist. Both
-- are documented in supabase/seed.sql, which hit exactly this: GoTrue (Go) scans
-- confirmation_token / recovery_token / email_change_token_* / reauthentication_token /
-- phone_change* into NON-NULLABLE strings, so a hand-seeded row makes every password grant 500
-- with "Database error querying schema"; and without an auth.identities row the grant fails with
-- "Invalid login credentials". Reproduced here rather than assumed away, because this file seeds
-- its own cohort and cannot rely on seed.sql having run.
UPDATE auth.users SET
  confirmation_token         = COALESCE(confirmation_token, ''),
  recovery_token             = COALESCE(recovery_token, ''),
  email_change_token_new     = COALESCE(email_change_token_new, ''),
  email_change               = COALESCE(email_change, ''),
  email_change_token_current = COALESCE(email_change_token_current, ''),
  phone_change               = COALESCE(phone_change, ''),
  phone_change_token         = COALESCE(phone_change_token, ''),
  reauthentication_token     = COALESCE(reauthentication_token, '')
WHERE id IN ('$kAuthUser','$kDocUser');

INSERT INTO auth.identities
  (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
SELECT u.id::text, u.id,
       jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
       'email', now(), now(), now()
FROM auth.users u
WHERE u.id IN ('$kAuthUser','$kDocUser');

INSERT INTO public.facilities (id, name, type, timezone)
VALUES ('$kFacility','Client Race Clinic','clinic','Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role)
VALUES ('$kDocUser','$kFacility','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name, active)
VALUES ('$kPract','$kDocUser','Hammer','Doctor', true);

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('$kPatient','$kAuthUser', authz.issue_app_id(),'Hammer','Patient','female','1992-04-08');

-- SELF-SEEDED PUBLISHED GRID (07-07). The window gate is a hard precondition: without hours on
-- the board every one of the N calls is refused `not_bookable`, zero rows land, and a careless
-- "exactly one row" check would read that as a pass.
INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from)
SELECT '$kPract','$kFacility', g, time '09:00', time '17:00', 30,
       ((now() AT TIME ZONE 'Asia/Karachi')::date - 1)
FROM generate_series(0,6) g;
''');

    // The contested window, resolved through the FACILITY's zone by the database rather than
    // reconstructed in Dart from a hard-coded UTC offset (the footguns checklist: a wall time is not an
    // instant, and "+5" is a fact about Pakistan today, not a property of the code).
    final bounds = await psql('''
SELECT ((((now() AT TIME ZONE authz.facility_zone('$kFacility'))::date + 1) + time '09:00')
          AT TIME ZONE authz.facility_zone('$kFacility'))::text
    || '|' ||
       ((((now() AT TIME ZONE authz.facility_zone('$kFacility'))::date + 1) + time '09:30')
          AT TIME ZONE authz.facility_zone('$kFacility'))::text;
''');
    final parts = bounds.split('|');
    expect(parts.length, 2, reason: 'could not resolve the contested window: "$bounds"');
    winStart = parts[0].trim();
    winEnd = parts[1].trim();

    final repoBounds = await psql('''
SELECT ((((now() AT TIME ZONE authz.facility_zone('$kFacility'))::date + 1) + time '10:00')
          AT TIME ZONE authz.facility_zone('$kFacility'))::text
    || '|' ||
       ((((now() AT TIME ZONE authz.facility_zone('$kFacility'))::date + 1) + time '10:30')
          AT TIME ZONE authz.facility_zone('$kFacility'))::text;
''');
    final repoParts = repoBounds.split('|');
    expect(repoParts.length, 2,
        reason: 'could not resolve leg 3b\'s window: "$repoBounds"');
    repoStart = repoParts[0].trim();
    repoEnd = repoParts[1].trim();

    final repoBookable = await psql(
      "SELECT authz.is_bookable_window('$kPract','$kFacility', "
      "timestamptz '$repoStart', timestamptz '$repoEnd');",
    );
    expect(repoBookable, 't',
        reason: 'leg 3b\'s window $repoStart is not on the published grid — '
            'the hammer would be N refusals, not a race');

    // Refuse to hammer a window the server would refuse anyway — otherwise "0 winners" would be
    // an availability bug wearing a concurrency bug's clothes.
    final bookable = await psql(
      "SELECT authz.is_bookable_window('$kPract','$kFacility', "
      "timestamptz '$winStart', timestamptz '$winEnd');",
    );
    expect(bookable, 't',
        reason: 'the contested window $winStart is not on the published grid — '
            'the hammer would be N refusals, not a race');

    final auth = await client.auth
        .signInWithPassword(email: kEmail, password: kPassword);
    expect(auth.session, isNotNull,
        reason: 'could not obtain a real JWT — the RPC would refuse as not_authenticated');
  });

  tearDownAll(() async {
    await client.dispose();
    localHttp.close();
    await cleanup();
  });

  test(
    'APPT-02 client hammer: $kConcurrency concurrent api_book_appointment calls on ONE window '
    'yield exactly one booked:true and N-1 typed slot_taken results, each with a usable recovery '
    'payload — and exactly one row exists server-side',
    () async {
      Future<Object?> book(int i) async {
        try {
          return await client.rpc<dynamic>(
            'api_book_appointment',
            params: <String, dynamic>{
              'p_patient_id': kPatient,
              'p_practitioner_id': kPract,
              'p_organization_id': kFacility,
              'p_start_time': winStart,
              'p_end_time': winEnd,
              'p_description': 'client hammer #$i',
            },
          );
        } catch (e) {
          // Recorded rather than rethrown: a thrown loser is itself a failure mode this test
          // exists to catch (a RAISE instead of a typed RETURN), and swallowing it into
          // Future.wait's first error would hide the other N-1 outcomes.
          return <String, dynamic>{'threw': e.toString()};
        }
      }

      final results = await Future.wait<Object?>(
        List<Future<Object?>>.generate(kConcurrency, book),
      );

      expect(results.length, kConcurrency);

      final maps = results.cast<Map<String, dynamic>>();
      final threw = maps.where((r) => r.containsKey('threw')).toList();
      expect(threw, isEmpty,
          reason: 'every caller must get a typed result, never an exception: $threw');

      final winners = maps.where((r) => r['booked'] == true).toList();
      final losers = maps.where((r) => r['booked'] != true).toList();

      expect(winners.length, 1,
          reason: 'EXACTLY ONE concurrent caller may win. Got ${winners.length}. '
              '2+ is a double book (SC#2 is gone); 0 means nothing booked. Results: $maps');
      expect(losers.length, kConcurrency - 1);

      for (final l in losers) {
        expect(l['reason'], 'slot_taken',
            reason: 'a loser must carry the TYPED slot_taken, never a raw SQLSTATE: $l');
        final next = l['next_free'];
        expect(next, isA<List<dynamic>>());
        expect((next as List<dynamic>).isNotEmpty, isTrue,
            reason: 'D7-13: a loser must be handed somewhere to go, or the recovery card has '
                'nothing to render: $l');
        final offeredStarts = next
            .cast<Map<String, dynamic>>()
            .map((s) => DateTime.parse(s['start'] as String).toUtc())
            .toList();
        expect(offeredStarts.contains(DateTime.parse(winStart).toUtc()), isFalse,
            reason: 'the recovery list must not offer back the slot that was just taken: $next');
      }

      // The rows, not the replies. What the RPC TOLD each caller and what actually exists are two
      // different claims; a mutation that tells two callers they won while writing one row is the
      // exact state the 06-04 read-then-update mutant produced.
      final live = await psql(
        "SELECT count(*) FROM public.appointments "
        "WHERE practitioner_id = '$kPract' AND status IN ('booked','arrived','fulfilled');",
      );
      expect(live, '1', reason: 'exactly one appointment row must exist server-side, got $live');

      final winnerId = winners.single['id'] as String;
      final audited = await psql(
        "SELECT count(*) FROM authz.audit_log "
        "WHERE new_data->>'op' = 'book' AND new_data->>'appointment_id' = '$winnerId';",
      );
      expect(audited, '1',
          reason: 'the winner wrote exactly one op=book audit row; the $kConcurrency-1 losers '
              'wrote none');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'LEG 3b (07-12): the same race through AppointmentRepository.book — the '
    'method the confirm sheet actually calls — yields exactly one BookingResult '
    'with booked:true, and every loser arrives as a typed slotTaken carrying '
    'PARSED FreeSlot alternatives, which is the recovery card\'s own input',
    () async {
      // The REAL seam, constructed over the same authenticated client. Nothing
      // is re-implemented here: if the repository swallowed the payload, mapped
      // the refusal to an exception, or lost `next_free` in parsing, this goes
      // RED — and none of those failures are visible to leg 3, which reads raw
      // JSON straight off the wire.
      final repository = AppointmentRepository(client);

      final results = await Future.wait<Object>(
        List<Future<Object>>.generate(kConcurrency, (i) async {
          try {
            return await repository.book(
              patientId: kPatient,
              practitionerId: kPract,
              organizationId: kFacility,
              start: DateTime.parse(repoStart),
              end: DateTime.parse(repoEnd),
              description: 'repository hammer #$i',
            );
          } catch (e) {
            // Recorded rather than rethrown: a THROWN loser is itself a failure
            // this leg exists to catch (the repository turning a typed refusal
            // into an exception), and Future.wait's first-error behaviour would
            // hide the other N-1 outcomes.
            return e;
          }
        }),
      );

      final threw = results.whereType<Object>().where((r) => r is! BookingResult);
      expect(threw, isEmpty,
          reason: 'every caller must get a typed BookingResult, never an '
              'exception: $threw');

      final typed = results.cast<BookingResult>();
      final winners = typed.where((r) => r.booked).toList();
      final losers = typed.where((r) => !r.booked).toList();

      expect(winners.length, 1,
          reason: 'EXACTLY ONE concurrent caller may win through the repository. '
              'Got ${winners.length}. 2+ is a double book (SC#2 is gone); 0 means '
              'nothing booked at all.');
      expect(losers.length, kConcurrency - 1);

      for (final loser in losers) {
        expect(loser.slotTaken, isTrue,
            reason: 'a loser must arrive as the TYPED slot_taken the recovery '
                'card switches on, never as a generic failure: '
                '${loser.reason}/${loser.detail}');
        expect(loser.nextFree, isNotEmpty,
            reason: 'D7-13: the recovery card renders `nextFree`. An empty list '
                'here means the card would have nothing to offer, which is the '
                'dead end the whole surface exists to prevent.');
        // The parse is asserted, not assumed: a FreeSlot whose zone or window
        // did not survive would render a wrong clock on the recovery row.
        for (final slot in loser.nextFree) {
          expect(slot.timezone, isNotEmpty);
          expect(slot.end.isAfter(slot.start), isTrue);
          expect(slot.taken, isFalse);
        }
        expect(
          loser.nextFree.any(
            (s) => s.start.toUtc() == DateTime.parse(repoStart).toUtc(),
          ),
          isFalse,
          reason: 'the recovery list must not offer back the slot that was just '
              'taken',
        );
      }

      final live = await psql(
        "SELECT count(*) FROM public.appointments "
        "WHERE practitioner_id = '$kPract' AND status IN ('booked','arrived','fulfilled') "
        "AND start_time = timestamptz '$repoStart';",
      );
      expect(live, '1',
          reason: 'exactly one appointment row must occupy leg 3b\'s window '
              'server-side, got $live');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
