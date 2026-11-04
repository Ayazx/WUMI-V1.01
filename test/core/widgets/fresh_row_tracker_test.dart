import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/widgets/fresh_row_marker.dart';

/// Regression tests for the arrival-marker lifetime the founder chose on
/// 2026-09-06: **the first build marks nothing, and an arrival dwells for a
/// fixed period rather than "until the next rebuild for any reason".**
///
/// Every test here goes RED against the behaviour that shipped before it — the
/// old `_computeFreshIds` was a bare per-build set difference, so it would fail
/// `marks nothing on the first build` (it marked every row) and both dwell
/// tests (a second build with unchanged rows cleared the set). A guard that
/// cannot go red is not a guard (M-025).
void main() {
  group('FreshRowTracker', () {
    test('marks NOTHING on the first build — a cold launch is not an arrival', () {
      fakeAsync((async) {
        final tracker = FreshRowTracker(onChanged: () {});
        addTearDown(tracker.dispose);

        // Exactly the cold-launch shape: an inbox that already holds rows.
        expect(tracker.compute(['a', 'b', 'c']), isEmpty);
        expect(tracker.isPrimed, isTrue);

        async.flushTimers();
      });
    });

    test('marks a genuine arrival on a later build', () {
      fakeAsync((async) {
        final tracker = FreshRowTracker(onChanged: () {});
        addTearDown(tracker.dispose);

        tracker.compute(['a', 'b']);
        expect(tracker.compute(['a', 'b', 'c']), <String>{'c'});

        async.flushTimers();
      });
    });

    test(
      'an unrelated rebuild does NOT clear the marker — this is the 933-frame bug',
      () {
        fakeAsync((async) {
          final tracker = FreshRowTracker(onChanged: () {});
          addTearDown(tracker.dispose);

          tracker.compute(['a']);
          expect(tracker.compute(['a', 'b']), <String>{'b'});

          // Rebuild for some other reason (authStateProvider churn, a scroll
          // notification, a theme flip) with the SAME rows. The old per-build
          // difference returned {} here, which is what ate the signal.
          async.elapse(const Duration(milliseconds: 200));
          expect(tracker.compute(['a', 'b']), <String>{'b'});
          expect(tracker.compute(['a', 'b']), <String>{'b'});

          async.flushTimers();
        });
      },
    );

    test('the marker retires when the dwell expires, and asks for a rebuild', () {
      fakeAsync((async) {
        var rebuilds = 0;
        final tracker = FreshRowTracker(
          onChanged: () => rebuilds++,
          dwell: const Duration(seconds: 6),
        );
        addTearDown(tracker.dispose);

        tracker.compute(['a']);
        expect(tracker.compute(['a', 'b']), <String>{'b'});

        // Still marked just before the dwell elapses...
        async.elapse(const Duration(seconds: 5, milliseconds: 900));
        expect(tracker.compute(['a', 'b']), <String>{'b'});
        expect(rebuilds, 0);

        // ...and retired just after, having asked its owner to rebuild.
        async.elapse(const Duration(milliseconds: 200));
        expect(rebuilds, 1);
        expect(tracker.compute(['a', 'b']), isEmpty);

        async.flushTimers();
      });
    });

    test('each arrival gets its OWN dwell — a later one is not cut short', () {
      fakeAsync((async) {
        final tracker = FreshRowTracker(
          onChanged: () {},
          dwell: const Duration(seconds: 6),
        );
        addTearDown(tracker.dispose);

        tracker.compute(['a']);
        expect(tracker.compute(['a', 'b']), <String>{'b'});

        async.elapse(const Duration(seconds: 4));
        expect(tracker.compute(['a', 'b', 'c']), <String>{'b', 'c'});

        // b's dwell ends; c's has 4s left.
        async.elapse(const Duration(seconds: 2, milliseconds: 100));
        expect(tracker.compute(['a', 'b', 'c']), <String>{'c'});

        async.elapse(const Duration(seconds: 4));
        expect(tracker.compute(['a', 'b', 'c']), isEmpty);

        async.flushTimers();
      });
    });

    test('a row that leaves and returns arrives again', () {
      fakeAsync((async) {
        final tracker = FreshRowTracker(onChanged: () {});
        addTearDown(tracker.dispose);

        tracker.compute(['a', 'b']);
        // b is accepted/dispensed and leaves the list.
        expect(tracker.compute(['a']), isEmpty);
        // It comes back — that is a new arrival, not a stale marker.
        expect(tracker.compute(['a', 'b']), <String>{'b'});

        async.flushTimers();
      });
    });

    test('a row leaving mid-dwell drops its marker rather than stranding it', () {
      fakeAsync((async) {
        final tracker = FreshRowTracker(onChanged: () {});
        addTearDown(tracker.dispose);

        tracker.compute(['a']);
        expect(tracker.compute(['a', 'b']), <String>{'b'});

        async.elapse(const Duration(seconds: 1));
        expect(tracker.compute(['a']), isEmpty);

        async.flushTimers();
      });
    });

    test('dispose cancels pending dwells — no callback after teardown', () {
      fakeAsync((async) {
        var rebuilds = 0;
        final tracker = FreshRowTracker(onChanged: () => rebuilds++);

        tracker.compute(['a']);
        tracker.compute(['a', 'b']);
        tracker.dispose();

        async.elapse(const Duration(seconds: 30));
        expect(rebuilds, 0);

        async.flushTimers();
      });
    });
  });
}
