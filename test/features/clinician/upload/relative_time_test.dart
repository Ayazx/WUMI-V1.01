import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/upload/domain/relative_time.dart';

// DF-58 — the PURE relative "added …" bucketer. Proves the boundary at each unit edge
// (60 s → minutes, 60 min → hours, 24 h → days) truncates toward the smaller unit, and
// that a future-dated instant (clock skew) clamps to "just now" rather than a bogus count.

void main() {
  final now = DateTime(2026, 7, 9, 8, 17, 0);

  RelativeTimeAgo since(Duration ago) =>
      relativeTimeAgo(now.subtract(ago), now: now);

  group('justNow (< 60 s)', () {
    test('exactly now', () {
      expect(since(Duration.zero),
          const RelativeTimeAgo(RelativeTimeUnit.justNow, 0));
    });
    test('30 s ago', () {
      expect(since(const Duration(seconds: 30)),
          const RelativeTimeAgo(RelativeTimeUnit.justNow, 0));
    });
    test('59 s ago is still now (lower boundary)', () {
      expect(since(const Duration(seconds: 59)),
          const RelativeTimeAgo(RelativeTimeUnit.justNow, 0));
    });
  });

  group('minutes (60 s .. < 60 min)', () {
    test('60 s ago becomes 1 minute (boundary)', () {
      expect(since(const Duration(seconds: 60)),
          const RelativeTimeAgo(RelativeTimeUnit.minutes, 1));
    });
    test('90 s ago truncates to 1 minute', () {
      expect(since(const Duration(seconds: 90)),
          const RelativeTimeAgo(RelativeTimeUnit.minutes, 1));
    });
    test('5 minutes ago', () {
      expect(since(const Duration(minutes: 5)),
          const RelativeTimeAgo(RelativeTimeUnit.minutes, 5));
    });
    test('59 minutes ago (upper boundary)', () {
      expect(since(const Duration(minutes: 59)),
          const RelativeTimeAgo(RelativeTimeUnit.minutes, 59));
    });
  });

  group('hours (60 min .. < 24 h)', () {
    test('60 minutes ago becomes 1 hour (boundary)', () {
      expect(since(const Duration(minutes: 60)),
          const RelativeTimeAgo(RelativeTimeUnit.hours, 1));
    });
    test('90 minutes ago truncates to 1 hour', () {
      expect(since(const Duration(minutes: 90)),
          const RelativeTimeAgo(RelativeTimeUnit.hours, 1));
    });
    test('23 hours ago (upper boundary)', () {
      expect(since(const Duration(hours: 23)),
          const RelativeTimeAgo(RelativeTimeUnit.hours, 23));
    });
  });

  group('days (>= 24 h)', () {
    test('24 hours ago becomes 1 day (boundary)', () {
      expect(since(const Duration(hours: 24)),
          const RelativeTimeAgo(RelativeTimeUnit.days, 1));
    });
    test('47 hours ago truncates to 1 day', () {
      expect(since(const Duration(hours: 47)),
          const RelativeTimeAgo(RelativeTimeUnit.days, 1));
    });
    test('3 days ago', () {
      expect(since(const Duration(days: 3)),
          const RelativeTimeAgo(RelativeTimeUnit.days, 3));
    });
  });

  test('a future instant (clock skew) clamps to just now', () {
    expect(relativeTimeAgo(now.add(const Duration(seconds: 5)), now: now),
        const RelativeTimeAgo(RelativeTimeUnit.justNow, 0));
    expect(relativeTimeAgo(now.add(const Duration(minutes: 10)), now: now),
        const RelativeTimeAgo(RelativeTimeUnit.justNow, 0));
  });
}
