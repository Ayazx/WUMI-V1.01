import 'package:wumi_health/core/auth/account_scope.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/admin/presentation/widgets/step_up_dialog.dart';

// D-39 — the step-up re-auth FRESHNESS WINDOW. After a successful password
// step-up the gate stays satisfied for [RecentStepUp.window] (~5 min) so an
// admin can leave the Users page, go to the dashboard, and return to change
// permissions / approve WITHOUT re-entering the password; past the window the
// next privileged action re-prompts. The window is held in-memory only
// (keepAlive provider, no persistence), so a cold app start (close + reopen)
// always re-prompts on the next privileged action.
//
// These tests pin BOTH facts surfaced to the founder (2026-06-24):
//   • the 5-minute limit + its exact boundary — via the pure isWithinWindow();
//   • the close-app → re-prompt behaviour — via a fresh ProviderContainer
//     (a new container models a relaunched process: state starts at null).
class _FixtureActor extends LocalAccountId {
  @override
  String? build() => 'first';

  void switchTo(String? actor) => state = actor;
}

ProviderContainer fixture() => ProviderContainer(overrides: [
  localAccountIdProvider.overrideWith(_FixtureActor.new),
]);

void main() {
  group('RecentStepUp window (D-39)', () {
    test('window is exactly 5 minutes', () {
      expect(RecentStepUp.window, const Duration(minutes: 5));
    });

    group('isWithinWindow() — the 5-min boundary', () {
      final t = DateTime(2026, 6, 24, 10, 0, 0);

      test('never verified (null) → NOT fresh → re-prompt', () {
        expect(RecentStepUp.isWithinWindow(null, t), isFalse);
      });

      test('just verified (now) → fresh', () {
        expect(RecentStepUp.isWithinWindow(t, t), isTrue);
      });

      test('4m59s ago → still fresh (no re-prompt within the window)', () {
        expect(
          RecentStepUp.isWithinWindow(
            t.subtract(const Duration(minutes: 4, seconds: 59)),
            t,
          ),
          isTrue,
        );
      });

      test('exactly 5m ago → NOT fresh (boundary is exclusive: < window)', () {
        expect(
          RecentStepUp.isWithinWindow(
            t.subtract(const Duration(minutes: 5)),
            t,
          ),
          isFalse,
        );
      });

      test('5m01s ago → NOT fresh → re-prompt', () {
        expect(
          RecentStepUp.isWithinWindow(
            t.subtract(const Duration(minutes: 5, seconds: 1)),
            t,
          ),
          isFalse,
        );
      });
    });

    group('provider lifecycle (engages on verify; cleared on app restart)', () {
      test('direct account replacement clears the window and rejects old receipts', () {
        final c = fixture();
        addTearDown(c.dispose);
        final actor = c.read(localAccountIdProvider.notifier) as _FixtureActor;
        final timer = c.read(recentStepUpProvider.notifier);
        final receipt = timer.verificationReceipt();
        expect(receipt(), isTrue);
        actor.switchTo('second');
        expect(c.read(recentStepUpProvider.notifier).isFresh, isFalse);
        expect(receipt(), isFalse);
        actor.switchTo(null);
        expect(c.read(recentStepUpProvider.notifier).verificationReceipt()(), isFalse);
      });

      test('a fresh container (= cold app start) is NOT fresh', () {
        final container = fixture();
        addTearDown(container.dispose);
        // Nothing recorded in this process → the next privileged action prompts.
        expect(container.read(recentStepUpProvider.notifier).isFresh, isFalse);
        expect(container.read(recentStepUpProvider), isNull);
      });

      test(
          'markVerified() makes the window fresh; a NEW container does not '
          'inherit it (the window is per-process → cleared on restart)', () {
        final c1 = fixture();
        addTearDown(c1.dispose);
        c1.read(recentStepUpProvider.notifier).verificationReceipt()();
        expect(c1.read(recentStepUpProvider.notifier).isFresh, isTrue);
        expect(c1.read(recentStepUpProvider), isNotNull);

        // A separate container models a relaunched app: state starts null again,
        // so the gate re-prompts — exactly the close-app-without-signout case.
        final c2 = fixture();
        addTearDown(c2.dispose);
        expect(c2.read(recentStepUpProvider.notifier).isFresh, isFalse);
      });
    });
  });
}
