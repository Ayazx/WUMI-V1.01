import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/appointments/presentation/manage_availability_screen.dart';
import 'package:wumi_health/features/appointments/providers/manage_availability_provider.dart';

/// F3 — a successful save silently redisplayed the PRE-save values.
///
/// Measured on-device 2026-09-06: saving a 45-minute slot length reported
/// *"Availability saved. Patients can book these times now."*, redisplayed
/// **30** on every row, and the server held **45**. Leaving the screen and
/// returning showed 45, so nothing was lost — but the screen was lying about
/// what the clinic had just published.
///
/// The cause is not rendering, which is why no widget test in this repo could
/// have caught it: `_reload` cleared the "already seeded" marker and invalidated
/// the provider, assuming the next build would therefore see fresh data.
/// `AsyncValue.value` keeps serving the PREVIOUS data while a provider is
/// refreshing, so the next build re-seeded the rows from the pre-mutation
/// snapshot and then marked itself seeded — and the real answer, when it landed,
/// was skipped by the guard.
///
/// These cases are the guard's truth table. Case 3 is the regression.
void main() {
  // Two DISTINCT objects that are nonetheless value-equal, which is exactly the
  // situation the fix has to survive: a re-read that returns the same content.
  const target = AvailabilityEditorTarget(
    practitionerId: '88ba2445-2fa2-4bbe-b92e-7e9c21b4f648',
    organizationId: '00000000-0000-0000-0000-0000000000c1',
  );
  const otherTarget = AvailabilityEditorTarget(
    practitionerId: '11111111-1111-1111-1111-111111111111',
    organizationId: '00000000-0000-0000-0000-0000000000c1',
  );

  final staleSnapshot = Object();
  final freshSnapshot = Object();

  group('shouldReseedEditorRows', () {
    test('no snapshot yet → nothing to seed from', () {
      expect(
        shouldReseedEditorRows(
          snapshot: null,
          target: target,
          seededFor: null,
          seededSnapshot: null,
          awaitingReload: false,
        ),
        isFalse,
      );
    });

    test('first snapshot for a target → seed', () {
      expect(
        shouldReseedEditorRows(
          snapshot: staleSnapshot,
          target: target,
          seededFor: null,
          seededSnapshot: null,
          awaitingReload: false,
        ),
        isTrue,
      );
    });

    test('a different target → seed (the screen now edits someone else)', () {
      expect(
        shouldReseedEditorRows(
          snapshot: freshSnapshot,
          target: otherTarget,
          seededFor: target,
          seededSnapshot: staleSnapshot,
          awaitingReload: false,
        ),
        isTrue,
      );
    });

    test('an idle rebuild must NOT re-seed — typed input survives (M-024)', () {
      // Any provider ticking must not wipe the grid the clinician is editing.
      expect(
        shouldReseedEditorRows(
          snapshot: staleSnapshot,
          target: target,
          seededFor: target,
          seededSnapshot: staleSnapshot,
          awaitingReload: false,
        ),
        isFalse,
      );
    });

    test(
      'F3: after a save, the STALE object served by the refreshing provider '
      'must NOT re-seed the rows',
      () {
        // This is the exact frame that shipped the bug: the reload is armed, a
        // rebuild happens, and `AsyncValue.value` is still the pre-mutation
        // snapshot. Seeding here is what redisplayed 30 after saving 45 — and
        // it also marked the guard satisfied, so the real answer never landed.
        expect(
          shouldReseedEditorRows(
            snapshot: staleSnapshot,
            target: target,
            seededFor: target,
            seededSnapshot: staleSnapshot,
            awaitingReload: true,
          ),
          isFalse,
        );
      },
    );

    test('F3: once a NEW snapshot object arrives, re-seed', () {
      expect(
        shouldReseedEditorRows(
          snapshot: freshSnapshot,
          target: target,
          seededFor: target,
          seededSnapshot: staleSnapshot,
          awaitingReload: true,
        ),
        isTrue,
      );
    });

    test(
      'identity, not equality: a fresh read whose CONTENT is unchanged is still '
      'the answer we were waiting for',
      () {
        // Two separate objects that compare equal. `==` would call this "no new
        // data" and strand the armed reload forever; identity gets it right.
        final a = _EqualSnapshot();
        final b = _EqualSnapshot();
        expect(a, equals(b), reason: 'fixture must be value-equal to be a test');
        expect(identical(a, b), isFalse);

        expect(
          shouldReseedEditorRows(
            snapshot: b,
            target: target,
            seededFor: target,
            seededSnapshot: a,
            awaitingReload: true,
          ),
          isTrue,
        );
      },
    );
  });
}

/// Value-equal but never identical — the discriminating fixture.
class _EqualSnapshot {
  @override
  bool operator ==(Object other) => other is _EqualSnapshot;

  @override
  int get hashCode => 0;
}
