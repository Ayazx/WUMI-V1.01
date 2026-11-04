import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/l10n/app_date_format.dart';
import '../../../l10n/app_localizations.dart';

/// THE ONE appointment time formatter — `(instantUtc, ianaZone) -> text`.
///
/// ## Why this file exists at all
///
/// The prevailing convention in this codebase formats a timestamp after putting
/// it through `DateTime`'s device-zone conversion — see
/// `clinician_worklist_screen.dart`, `lab_home_screen.dart` and
/// `lab_order_detail_screen.dart` (grep them for the conversion; LINE NUMBERS
/// ARE DELIBERATELY OMITTED — the three this comment used to cite had all
/// rotted, one of them past the end of a file that is shorter than the number). That renders the **device's** zone, and
/// for an appointment that is the WRONG zone: D7-26 / D7-27 lock every
/// appointment, slot and availability time to the **facility's** own IANA zone,
/// carried on the row as `appointments.timezone`. A patient who travels must
/// still see the clinic's clock, not their phone's — otherwise they arrive five
/// hours wrong.
///
/// That conversion is therefore **BANNED** everywhere under
/// `lib/features/appointments/` (07-UI-SPEC.md § "Time & Timezone Display
/// Contract" rule 1), and the implementer gate greps this whole feature for the
/// call and requires zero hits. **The method's literal name is deliberately not
/// written anywhere in this feature, including in this comment** — spelling a
/// banned needle inside the file the gate greps makes the gate match its own
/// documentation and report a false RED (ledger M-025, logged against 07-06 and
/// again against 07-08; this is its third instance).
///
/// [deviceRendersDifferently] below genuinely needs the *device* offset and gets
/// it without that call, by constructing a local `DateTime` at the same instant.
///
/// ## The five kinds of "time" this phase carries (contract § 1)
///
/// * **Instant** — `start_time` / `end_time` (`timestamptz`). Never rendered raw;
///   always resolved through an explicit zone here first.
/// * **Wall time** — availability `starts_at_local` (a `time`). Not an instant;
///   never passed to this class.
/// * **Date** — `desired_date`, day-group keys. A calendar date, carried as
///   `DateTime.utc(y, m, d)` by [dayKey] and **never** formatted through a
///   zone-converting path (that is the classic off-by-one).
/// * **Duration** — `slot_minutes`, reminder leads. Added to an instant.
/// * **Recurrence** — availability rules. Expanded server-side.
///
/// ## Why the wall-time columns are not read
///
/// `…0112` also ships GENERATED `start_time_local` / `end_time_local`. They are
/// deliberately NOT used for rendering: two independent sources of the same
/// displayed value is exactly how a drift bug hides. The instant + the zone is
/// the single source, and it is the only one that also works for the free-slot
/// list (07-12), which has no generated pair.
class AppointmentTimeFormat {
  const AppointmentTimeFormat._();

  static bool _initialized = false;

  /// Loads the IANA database once. Idempotent and cheap after the first call.
  ///
  /// Deliberately lazy rather than wired into `main_*.dart`: this makes the
  /// formatter self-contained, so a widget/unit test exercises the SAME code
  /// path the app does with no bootstrap step to forget. `data/latest.dart`
  /// embeds the tzdata in the Dart snapshot — there is no asset to load and no
  /// platform channel, so it works in a plain `flutter test` too.
  static void ensureInitialized() {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    _initialized = true;
  }

  /// The IANA zone used when a row's own zone is missing or unknown to the
  /// client's tzdata.
  ///
  /// **UTC, deliberately** — never the device zone. The database validates
  /// `appointments.timezone` on write (an unrecognised zone raises 22023), so
  /// reaching this fallback means the client's tz database is older than the
  /// server's. Falling back to the device zone would silently produce the exact
  /// wrong-clock bug this class exists to prevent; falling back to UTC produces
  /// a time that is visibly, loudly foreign — and [zoneAbbreviation] then says
  /// "UTC" out loud.
  static const String fallbackZone = 'UTC';

  /// [instantUtc] resolved into [ianaZone].
  ///
  /// Accepts a `DateTime` in any representation — it is converted to an instant
  /// first, so a row parsed as local or as UTC gives the same answer.
  static tz.TZDateTime inZone(DateTime instantUtc, String? ianaZone) {
    ensureInitialized();
    return tz.TZDateTime.from(instantUtc.toUtc(), _location(ianaZone));
  }

  static tz.Location _location(String? ianaZone) {
    ensureInitialized();
    final zone = ianaZone?.trim();
    // `tz.UTC` is the package's built-in Location constant. It is NOT in the
    // loaded database — `tz.getLocation('UTC')` throws
    // `Location with the name "UTC" doesn't exist`, which the fallback test
    // caught. Reaching for the constant is the only correct way to name it.
    if (zone == null || zone.isEmpty) return tz.UTC;
    try {
      return tz.getLocation(zone);
    } on tz.LocationNotFoundException {
      return tz.UTC;
    }
  }

  /// The short zone label ("PKT", "UTC", "+04") for [instantUtc] in [ianaZone].
  ///
  /// Read from the tz database at that instant, so a zone that observes DST
  /// reports the correct seasonal abbreviation rather than a hard-coded one.
  static String zoneAbbreviation(DateTime instantUtc, String? ianaZone) =>
      inZone(instantUtc, ianaZone).timeZoneName;

  /// True when the device would show a DIFFERENT clock reading than [ianaZone]
  /// for [instantUtc] — the trigger for the cross-zone suffix and note
  /// (contract § 5).
  ///
  /// Compares UTC OFFSETS at that instant, not zone names: a patient in
  /// `Asia/Tashkent` (+05) sees the identical wall clock as `Asia/Karachi`, and
  /// stamping "PKT" on every row for them would be noise, not information.
  ///
  /// The device offset is obtained by constructing a *local* `DateTime` at the
  /// same instant — the banned conversion's question, asked without its name.
  /// See the class doc for why that name is kept out of this feature entirely.
  ///
  /// [deviceUtcOffset] overrides that reading. It exists for ONE reason: a test
  /// runs on a machine that sits in exactly one zone, so a test that could only
  /// exercise whichever branch its own machine happens to fall in proves
  /// nothing about the other. Passing both offsets makes both branches provable
  /// on any machine on earth — the copy-side twin of 07-11's two-zone contract
  /// test. Production passes null and reads the real device.
  static bool deviceRendersDifferently(
    DateTime instantUtc,
    String? ianaZone, {
    Duration? deviceUtcOffset,
  }) {
    final zoned = inZone(instantUtc, ianaZone);
    final onDeviceOffset = deviceUtcOffset ??
        DateTime.fromMillisecondsSinceEpoch(
          instantUtc.toUtc().millisecondsSinceEpoch,
        ).timeZoneOffset;
    return zoned.timeZoneOffset != onDeviceOffset;
  }

  /// A calendar-date map key for grouping rows by the appointment's own day.
  ///
  /// Returns `DateTime.utc(y, m, d)` built from the ZONED date. It is an
  /// identity token, never a formatted value — formatting it directly would
  /// re-introduce the midnight-UTC day shift (contract § 3 rule 3). Use
  /// [dayHeader] to render a day.
  static DateTime dayKey(DateTime instantUtc, String? ianaZone) {
    final zoned = inZone(instantUtc, ianaZone);
    return DateTime.utc(zoned.year, zoned.month, zoned.day);
  }

  /// The INSTANT at which [dayKey]'s calendar day BEGINS in [ianaZone] — the
  /// client-side twin of `authz.facility_day_start` (`…0113`).
  ///
  /// Added by 07-13 for the provider schedule's date pager: `…0116` defaults to
  /// the facility's own day only when BOTH range arguments are omitted, so
  /// asking for any OTHER day means naming its bounds — and the bounds of "27
  /// July at this clinic" are a zone question, never `DateTime(y, m, d)` on the
  /// device.
  ///
  /// [dayKey] is read for its y/m/d only (it is an identity token, typically a
  /// `DateTime.utc(y, m, d)` from [dayKey]); it is never converted, which is
  /// what keeps the classic midnight-UTC off-by-one out. `TZDateTime`'s
  /// constructor resolves a nonexistent or repeated local midnight itself, so a
  /// DST-observing zone gets the real answer rather than an offset guess.
  static DateTime dayStartInstant(DateTime dayKey, String? ianaZone) {
    ensureInitialized();
    return tz.TZDateTime(
      _location(ianaZone),
      dayKey.year,
      dayKey.month,
      dayKey.day,
    ).toUtc();
  }

  /// [dayKey] shifted by [days] calendar days, as a day key.
  ///
  /// Calendar arithmetic on the y/m/d triple, NOT `Duration(days:)` on an
  /// instant: adding 24 hours across a DST boundary lands on the wrong day, and
  /// a date is not an instant (contract § 1).
  static DateTime shiftDay(DateTime dayKey, int days) {
    final shifted = DateTime.utc(dayKey.year, dayKey.month, dayKey.day + days);
    return DateTime.utc(shifted.year, shifted.month, shifted.day);
  }

  // ── Rendered pieces (every one through `intl`, never hand-built) ──────────

  /// `9:00 AM`
  static String time(DateTime instantUtc, String? ianaZone) =>
      AppDateFormat.of('h:mm a').format(inZone(instantUtc, ianaZone));

  /// `9:00` — the half-day marker suppressed, for the leading edge of a range
  /// that does not cross noon.
  static String _timeNoMeridiem(DateTime instantUtc, String? ianaZone) =>
      AppDateFormat.of('h:mm').format(inZone(instantUtc, ianaZone));

  /// `27 Jul 2026`
  static String date(DateTime instantUtc, String? ianaZone) =>
      AppDateFormat.of('d MMM yyyy').format(inZone(instantUtc, ianaZone));

  /// `Mon, 27 Jul 2026`
  static String weekdayDate(DateTime instantUtc, String? ianaZone) =>
      AppDateFormat.of('EEE, d MMM yyyy').format(inZone(instantUtc, ianaZone));

  /// `Fri, 31 Jul 2026` for a DATE-only field (`desired_date`).
  ///
  /// Takes the y/m/d directly and never converts, because a date is not an
  /// instant — converting it is the off-by-one.
  static String calendarDate(DateTime dateOnly) => AppDateFormat.of(
        'EEE, d MMM yyyy',
      ).format(DateTime(dateOnly.year, dateOnly.month, dateOnly.day));

  /// The appointment's time range: `9:00–9:20 AM`, or `11:40 AM – 12:00 PM`
  /// when it crosses noon/midnight (contract § 4).
  ///
  /// With no [endUtc] this degrades to the single start time rather than
  /// inventing a duration.
  static String range(
    AppLocalizations l10n,
    DateTime startUtc,
    DateTime? endUtc,
    String? ianaZone,
  ) {
    if (endUtc == null) return time(startUtc, ianaZone);
    final start = inZone(startUtc, ianaZone);
    final end = inZone(endUtc, ianaZone);
    final sameHalf = (start.hour < 12) == (end.hour < 12) &&
        start.year == end.year &&
        start.month == end.month &&
        start.day == end.day;
    return sameHalf
        ? l10n.appointmentTimeRange(
            _timeNoMeridiem(startUtc, ianaZone),
            time(endUtc, ianaZone),
          )
        : l10n.appointmentTimeRangeCrossing(
            time(startUtc, ianaZone),
            time(endUtc, ianaZone),
          );
  }

  /// The range plus the zone suffix, added ONLY when the device would render a
  /// different clock (contract § 5). `9:00–9:20 AM PKT`.
  static String rangeWithZone(
    AppLocalizations l10n,
    DateTime startUtc,
    DateTime? endUtc,
    String? ianaZone,
  ) {
    final base = range(l10n, startUtc, endUtc, ianaZone);
    if (!deviceRendersDifferently(startUtc, ianaZone)) return base;
    return l10n.appointmentTimeWithZone(
      base,
      zoneAbbreviation(startUtc, ianaZone),
    );
  }

  /// `27 Jul 2026 · 9:00 AM` (+ the zone suffix when it differs) — the one-line
  /// "when" used on a confirm sheet and in the cancel copy.
  static String whenLine(
    AppLocalizations l10n,
    DateTime startUtc,
    String? ianaZone,
  ) {
    final base = l10n.appointmentDateTime(
      date(startUtc, ianaZone),
      time(startUtc, ianaZone),
    );
    if (!deviceRendersDifferently(startUtc, ianaZone)) return base;
    return l10n.appointmentTimeWithZone(
      base,
      zoneAbbreviation(startUtc, ianaZone),
    );
  }

  /// The SHORT day label a compact row carries: `Today` · `Tomorrow` ·
  /// `Wed, 29 Jul`.
  ///
  /// Added by 07-12 for the D7-13 recovery card, whose alternatives must each
  /// carry their own day: `authz.advisory_next_free` projects from the facility's
  /// calendar date and legitimately rolls onto ANOTHER day, so a bare `2:00 PM`
  /// row is a date misread waiting to happen — which is precisely why the founder
  /// chose rows over chips for that surface.
  ///
  /// Today/Tomorrow are decided on the APPOINTMENT-zone calendar date, exactly as
  /// [dayHeader] does, so the two can never disagree about which day "today" is.
  /// The year is omitted because the horizon is 14 days — never a year boundary
  /// question — and a row that fits is a row that gets read.
  static String shortDay(
    AppLocalizations l10n,
    DateTime instantUtc,
    String? ianaZone, {
    required DateTime nowUtc,
  }) {
    final day = dayKey(instantUtc, ianaZone);
    final today = dayKey(nowUtc, ianaZone);
    final difference = day.difference(today).inDays;
    if (difference == 0) return l10n.appointmentDayToday;
    if (difference == 1) return l10n.appointmentDayTomorrow;
    return AppDateFormat.of('EEE, d MMM').format(inZone(instantUtc, ianaZone));
  }

  /// The date-group header: `Today · Mon, 27 Jul 2026`.
  ///
  /// Today/Tomorrow are decided on the APPOINTMENT-zone calendar date — never on
  /// `DateTime.now().difference(...)`, which answers a different question and
  /// flips a day early for anyone west of the clinic (contract § 4).
  static String dayHeader(
    AppLocalizations l10n,
    DateTime instantUtc,
    String? ianaZone, {
    required DateTime nowUtc,
  }) {
    final long = weekdayDate(instantUtc, ianaZone);
    final day = dayKey(instantUtc, ianaZone);
    final today = dayKey(nowUtc, ianaZone);
    final difference = day.difference(today).inDays;
    if (difference == 0) return l10n.appointmentDayHeaderToday(long);
    if (difference == 1) return l10n.appointmentDayHeaderTomorrow(long);
    return long;
  }
}
