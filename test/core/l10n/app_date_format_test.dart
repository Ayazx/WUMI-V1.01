import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:wumi_health/core/l10n/app_date_format.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/availability_template.dart';

/// The D23 locale sweep is INVISIBLE in output: this app is en-only, and all 14
/// distinct `DateFormat` patterns in the repo render identically under `en`,
/// `en_US` and a bare (locale-less) construction. So an assertion that merely
/// checks a formatted string proves nothing — it passes just as happily against
/// the pre-sweep code.
///
/// The discriminating observation is to perturb the global the OLD code
/// depended on and the NEW code must not. A bare `DateFormat(pattern)` resolves
/// through `Intl.getCurrentLocale()`; `AppDateFormat.of(pattern)` pins `'en'`
/// explicitly. Point `Intl.defaultLocale` at a locale with non-ASCII digits and
/// the two answers separate.
///
/// `ne` (Nepali) is one of seven locales Flutter ships that set `ZERODIGIT`
/// (`as bn fa mr my ne ps`) — it renders Devanagari digits U+0966..U+096F.
void main() {
  // Deliberately a plain `test()` group with no MaterialApp and no pumpWidget.
  // That is the point: these formatters are reached from the domain layer and
  // from a notification path that has no BuildContext, and several shipped
  // suites assert formatted strings hundreds of lines before their first
  // MaterialApp. If the wrapper needed a widget tree to initialise, this file
  // would fail — which is exactly the regression it exists to catch.
  group('AppDateFormat pins the app locale', () {
    late String? saved;

    setUp(() {
      // Symbols must be loaded BEFORE the perturbation, so a regressed call
      // site renders WRONG rather than merely throwing — a throw would pass a
      // `throwsA` matcher for the wrong reason and hide the real defect.
      AppDateFormat.ensureInitialized();
      saved = Intl.defaultLocale;
    });

    tearDown(() => Intl.defaultLocale = saved);

    test('the wrapper itself ignores Intl.defaultLocale', () {
      Intl.defaultLocale = 'ne';
      expect(
        AppDateFormat.of('d MMM yyyy').format(DateTime(2026, 7, 27)),
        '27 Jul 2026',
        reason:
            'AppDateFormat must pin "en"; a bare DateFormat would follow '
            'Intl.defaultLocale and emit Devanagari digits here',
      );
    });

    test(
      'AppointmentTimeFormat renders ASCII under a foreign default locale',
      () {
        Intl.defaultLocale = 'ne';
        // 2026-07-27 04:00Z is 09:00 in Asia/Karachi (UTC+5).
        final instant = DateTime.utc(2026, 7, 27, 4);
        expect(
          AppointmentTimeFormat.date(instant, 'Asia/Karachi'),
          '27 Jul 2026',
        );
        expect(AppointmentTimeFormat.time(instant, 'Asia/Karachi'), '9:00 AM');
      },
    );

    test('the availability editor formatters render ASCII too', () {
      Intl.defaultLocale = 'ne';
      expect(const WallTime(9, 0).format(), '9:00 AM');
      expect(const CalendarDate(2026, 7, 31).format(), 'Fri, 31 Jul 2026');
    });

    test(
      'a WIRE value carries no formatter at all, so it cannot be shaped',
      () {
        Intl.defaultLocale = 'ne';
        // THE ACTUAL SHIPPED WIRE FUNCTION, not a twin. This is the one site in
        // the sweep whose output reaches the SERVER (`p_date` on
        // api_get_available_slots), so testing the idiom beside it would have
        // been testing the wrong thing.
        expect(
          AvailabilityRepository.dateOnly(DateTime(2026, 7, 27)),
          '2026-07-27',
        );
        // Zero-padding is part of the contract: DateFormat('yyyy') pads and a
        // bare interpolation does not, so this pins the difference the rewrite
        // could otherwise have introduced silently.
        expect(
          AvailabilityRepository.dateOnly(DateTime(999, 1, 1)),
          '0999-01-01',
        );
        // The public twins it was rewritten to match, same guarantee.
        expect(const CalendarDate(2026, 7, 27).wireValue, '2026-07-27');
        expect(const WallTime(9, 5).wireValue, '09:05');
      },
    );
  });
}
