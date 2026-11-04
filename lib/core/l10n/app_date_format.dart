import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

/// **THE** way this app constructs a [DateFormat] for anything a human reads.
///
/// ── WHY THIS EXISTS ───────────────────────────────────────────────────────
/// `DateFormat(pattern)` with no locale does NOT mean "the app's locale". It
/// resolves through `Intl.getCurrentLocale()`, which in this app is the literal
/// string `en_US` forever: nothing sets `Intl.defaultLocale`, nothing calls
/// `findSystemLocale`, and neither `package:flutter` nor `package:flutter_test`
/// depends on `intl` at all. `en_US` is simply intl's built-in fallback, and it
/// works only because that one key is the single value `UninitializedLocaleData`
/// answers to (intl 0.20.2 `src/intl_helpers.dart:23` —
/// `_isFallback(k) => canonicalizedLocale(k) == 'en_US'`).
///
/// So the app has been formatting every date against a fallback constant rather
/// than against its own locale. That is invisible today — this app is en-only
/// and all 14 patterns in the repo render identically under `en`, `en_US` and
/// bare — but it is a latent dependency on a global nothing owns, and the
/// 07-UI-SPEC Time contract § 3 rule 4 requires the app locale be named.
///
/// ── WHY NOT JUST PASS 'en' ────────────────────────────────────────────────
/// Because it throws. `canonicalizedLocale` leaves any string under 5 chars
/// untouched, so `'en'` never equals `'en_US'`, `localeExists` raises rather
/// than returning false, and `DateFormat(p, 'en')` dies with
/// `LocaleDataException` unless the symbol data is loaded first. Loading it is
/// therefore this class's job and not the caller's — which is the whole reason
/// this is a factory rather than a lint rule.
///
/// (`Intl.defaultLocale = 'en'` on its own is worse still: it moves
/// `getCurrentLocale()` off the one magic string the fallback recognises, so
/// EVERY bare `DateFormat` in the process starts throwing.)
///
/// ── WHY LAZY, NOT WIRED INTO `main_*.dart` ────────────────────────────────
/// The same argument [AppointmentTimeFormat.ensureInitialized] already makes
/// and won in this repo: a self-contained formatter means a unit or widget test
/// exercises the SAME code path the app does, with no bootstrap step to forget.
/// It matters concretely here — several suites assert a formatted string from a
/// plain `test()` hundreds of lines before the file's first `MaterialApp`, and
/// only `GlobalMaterialLocalizations` would otherwise have loaded the symbols.
///
/// ── WIRE FORMATS DO NOT BELONG HERE ───────────────────────────────────────
/// This class is for DISPLAY only. A value sent to the server, used as a
/// filename, or used as a key must be locale-INVARIANT: seven of Flutter's
/// shipped locales set `ZERODIGIT` (`as bn fa mr my ne ps`), so a
/// locale-sensitive `yyyy-MM-dd` can emit non-ASCII digits into an RPC
/// argument. Build those from `y`/`m`/`d` directly, the way
/// `CalendarDate.wireValue` does.
class AppDateFormat {
  const AppDateFormat._();

  /// The app's ONE locale.
  ///
  /// `AppLocalizations.supportedLocales` has exactly one entry, `Locale('en')`,
  /// its delegate's `isSupported` is `['en'].contains(...)`, and
  /// `lookupAppLocalizations` handles only `case 'en'`. (`app.dart` used to
  /// additionally advertise an unbacked `Locale('ur')`, which crashed on any
  /// Urdu device; DF-130 — fixed, `app.dart` now passes
  /// `AppLocalizations.supportedLocales` straight through, so what is
  /// advertised and what can be loaded cannot drift apart again.) This constant
  /// still follows what the app can actually load.
  static const String locale = 'en';

  static bool _initialized = false;

  /// Loads intl's date symbols once. Idempotent, and cheap after the first call.
  ///
  /// Synchronous in effect despite intl returning a `Future`: the symbol and
  /// pattern maps are installed before that future is created
  /// (`intl/date_symbol_data_local.dart:30-34`), so callers never await it.
  static void ensureInitialized() {
    if (_initialized) return;
    initializeDateFormatting(locale);
    _initialized = true;
  }

  /// A [DateFormat] for [pattern] in the app locale.
  ///
  /// Self-initializing on purpose — see the class doc. Every display-facing
  /// `DateFormat` in `lib/` goes through here.
  static DateFormat of(String pattern) {
    ensureInitialized();
    return DateFormat(pattern, locale);
  }
}
