/// The availability editor's whole model — UI-SPEC surface 13 (D7-35 / D7-01).
///
/// ## Everything in this file is WALL TIME or a DATE. Nothing here is an instant.
///
/// A practitioner's availability is a **recurrence rule**, never a set of
/// instants (`…0115`'s own header, and DF-94). So the two kinds of value this
/// file carries are:
///
/// * **Wall time** — [DayHours.start] / [DayHours.end], a clock reading with no
///   date and no zone. It is carried as a [WallTime] (an hour/minute pair), NOT
///   as a `DateTime`, because a `DateTime` would invite exactly the two mistakes
///   the phase's Time & Timezone Display Contract bans: a device-zone conversion
///   on the way to the screen, and wall-clock arithmetic by adding a `Duration`.
///   [WallTime] supports neither, by construction rather than by convention.
/// * **Date** — [AvailabilityOverride.date] and [AvailabilityEditorSnapshot.today],
///   a calendar square in the FACILITY's zone. Carried as `yyyy-MM-dd` text on
///   the wire and as a `(y, m, d)` triple here, never as midnight-UTC.
///
/// The one instant-shaped thing the editor touches — how many appointments
/// already sit on a day — arrives pre-resolved as
/// [AvailabilityEditorSnapshot.bookedByDate], keyed by the facility's own
/// calendar date, because resolving it on the client would need a zone the
/// client cannot see.
library;


import '../../../core/l10n/app_date_format.dart';

/// A clock reading — hour + minute, no date, no zone.
///
/// Deliberately NOT a `DateTime`. `…0115` stores these columns as `time`, and
/// the UI-SPEC's contract § 1 is explicit that a wall time "must never be passed
/// to a device-zone conversion or to a constructor that implies UTC". A value
/// type with no date component cannot be passed to either.
class WallTime implements Comparable<WallTime> {
  const WallTime(this.hour, this.minute);

  final int hour;
  final int minute;

  /// Parses the server's `HH:mm` (`to_char(…, 'HH24:MI')`). Returns null for
  /// anything unparseable rather than defaulting — a fabricated 00:00 would
  /// publish hours nobody set.
  static WallTime? tryParse(Object? value) {
    if (value is! String) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    if (h < 0 || h > 24 || m < 0 || m > 59) return null;
    return WallTime(h, m);
  }

  /// The wire form the three `…0115` editor RPCs take for a `time` parameter.
  String get wireValue =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  int get minutesOfDay => hour * 60 + minute;

  /// `9:00 AM` through `intl`, with the app locale.
  ///
  /// A wall time has no date, so a throwaway `DateTime` is built HERE purely as
  /// a formatting vehicle and is never returned, stored, compared or converted.
  /// The date part is arbitrary and unused by the `h:mm a` pattern.
  String format() => AppDateFormat.of('h:mm a').format(DateTime(2000, 1, 1, hour, minute));

  @override
  int compareTo(WallTime other) => minutesOfDay.compareTo(other.minutesOfDay);

  @override
  bool operator ==(Object other) =>
      other is WallTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() => wireValue;
}

/// A calendar DATE in the facility's zone — a `(y, m, d)` triple, never an
/// instant.
class CalendarDate implements Comparable<CalendarDate> {
  const CalendarDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  static CalendarDate? tryParse(Object? value) {
    if (value is! String) return null;
    final parts = value.split('-');
    if (parts.length < 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return CalendarDate(y, m, d);
  }

  /// Builds from a `DateTime` by reading its y/m/d ONLY — no conversion. Used
  /// for the date picker's answer, which is already a calendar choice.
  factory CalendarDate.fromParts(DateTime picked) =>
      CalendarDate(picked.year, picked.month, picked.day);

  String get wireValue => '$year-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  /// `Fri, 31 Jul 2026` (the contract's locked date-only format).
  ///
  /// The `DateTime` is a formatting vehicle built from the triple; it is never
  /// converted, which is what keeps the classic midnight-UTC off-by-one out.
  String format() => AppDateFormat.of('EEE, d MMM yyyy').format(DateTime(year, month, day));

  /// `0` = Sunday … `6` = Saturday — matching `EXTRACT(DOW FROM date)`, which is
  /// what `authz.resolve_day_rules` compares `practitioner_availability.weekday`
  /// against (`…0115`'s own column comment says NOT ISODOW).
  ///
  /// Dart's `DateTime.weekday` is 1 = Monday … 7 = Sunday, so `% 7` maps Sunday
  /// (7) to 0 and leaves the rest aligned.
  int get postgresWeekday => DateTime(year, month, day).weekday % 7;

  /// A widget-safe `DateTime` for a `showDatePicker` bound. Local, unconverted,
  /// and never sent anywhere.
  DateTime toPickerDate() => DateTime(year, month, day);

  CalendarDate plusDays(int days) {
    final shifted = DateTime(year, month, day + days);
    return CalendarDate(shifted.year, shifted.month, shifted.day);
  }

  @override
  int compareTo(CalendarDate other) => wireValue.compareTo(other.wireValue);

  @override
  bool operator ==(Object other) =>
      other is CalendarDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => wireValue;
}

/// One row of `public.practitioner_availability` — a weekly RULE.
class AvailabilityRule {
  const AvailabilityRule({
    required this.id,
    required this.weekday,
    required this.start,
    required this.end,
    required this.slotMinutes,
    required this.active,
    this.effectiveFrom,
    this.effectiveTo,
  });

  final String id;

  /// 0 = Sunday … 6 = Saturday (`…0115`: DOW, not ISODOW).
  final int weekday;

  final WallTime start;
  final WallTime end;
  final int slotMinutes;

  /// `false` is how a day is CLOSED. `…0115` ships no DELETE verb for a template
  /// row, so an editor that treated inactive rows as absent could never re-open
  /// a day it had closed.
  final bool active;

  final CalendarDate? effectiveFrom;
  final CalendarDate? effectiveTo;

  static AvailabilityRule? tryFrom(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final id = json['id'];
    final weekday = json['weekday'];
    final start = WallTime.tryParse(json['starts_at_local']);
    final end = WallTime.tryParse(json['ends_at_local']);
    final slot = json['slot_minutes'];
    if (id is! String || weekday is! int || start == null || end == null) {
      return null;
    }
    return AvailabilityRule(
      id: id,
      weekday: weekday,
      start: start,
      end: end,
      slotMinutes: slot is int ? slot : kDefaultSlotMinutes,
      active: json['active'] != false,
      effectiveFrom: CalendarDate.tryParse(json['effective_from']),
      effectiveTo: CalendarDate.tryParse(json['effective_to']),
    );
  }
}

/// One row of `public.practitioner_availability_overrides` — a per-day exception
/// that BEATS the weekly rule for exactly one facility-local date.
class AvailabilityOverride {
  const AvailabilityOverride({
    required this.id,
    required this.date,
    required this.closed,
    this.start,
    this.end,
    this.slotMinutes,
    this.reason,
  });

  final String id;
  final CalendarDate date;

  /// `kind = 'closed'` — the day yields zero free slots. `false` is `'custom'`,
  /// which REPLACES the day's window and its slot length.
  final bool closed;

  final WallTime? start;
  final WallTime? end;
  final int? slotMinutes;
  final String? reason;

  static AvailabilityOverride? tryFrom(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final id = json['id'];
    final date = CalendarDate.tryParse(json['override_date']);
    if (id is! String || date == null) return null;
    final slot = json['slot_minutes'];
    return AvailabilityOverride(
      id: id,
      date: date,
      closed: json['kind'] == 'closed',
      start: WallTime.tryParse(json['starts_at_local']),
      end: WallTime.tryParse(json['ends_at_local']),
      slotMinutes: slot is int ? slot : null,
      reason: (json['reason'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['reason'] as String).trim(),
    );
  }
}

/// One row of `public.availability_delegates`, with the name and role the
/// client cannot read for itself (`public.profiles` needs `users.view`).
class AvailabilityDelegate {
  const AvailabilityDelegate({
    required this.userId,
    this.label,
    this.role,
    this.grantedAt,
  });

  final String userId;

  /// `profiles.display_name`. Null is a legitimate answer — a staff account that
  /// never set one — and the row then renders the role alone rather than a
  /// fabricated name.
  final String? label;

  /// The RAW coarse-role token (`nurse`, `clinic_admin`, …). The client
  /// localizes it; it is never rendered raw.
  final String? role;

  final CalendarDate? grantedAt;

  static AvailabilityDelegate? tryFrom(Object? raw) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final userId = json['user_id'];
    if (userId is! String) return null;
    return AvailabilityDelegate(
      userId: userId,
      label: (json['label'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['label'] as String).trim(),
      role: json['role'] as String?,
      grantedAt: CalendarDate.tryParse(json['granted_at']),
    );
  }
}

/// One result of the "Add someone" staff search — a person who COULD be made a
/// delegate.
///
/// The shape mirrors [AvailabilityDelegate] deliberately: the picker and the
/// list describe the same person, so they carry the same three fields
/// (`api_search_consent_grantees` publishes `id`/`label`/`sublabel`, and `…0124`
/// publishes `user_id`/`label`/`role` — the same values under the two RPCs' own
/// names).
class DelegateCandidate {
  const DelegateCandidate({
    required this.userId,
    required this.label,
    this.role,
  });

  final String userId;
  final String label;

  /// The RAW coarse-role token; the client localizes it.
  final String? role;
}

/// The project's default slot length when a rule carries none — mirrors the
/// `…0115` CHECK's midpoint and the dev seed's own 30 minutes. Used only when a
/// brand-new day row is opened; an existing rule always carries its own.
const int kDefaultSlotMinutes = 30;

/// The slot lengths the stepper moves between (D7-02, per provider).
///
/// A curated ladder rather than free numeric entry: `…0115` CHECKs
/// `slot_minutes BETWEEN 5 AND 240`, and a stepper over clinically meaningful
/// consultation lengths is both faster to use and impossible to put out of range.
const List<int> kSlotMinuteSteps = <int>[5, 10, 15, 20, 30, 40, 45, 60, 90, 120];

/// `public.api_get_availability_editor` (`…0124`) — everything the editor needs
/// to render, in one read.
class AvailabilityEditorSnapshot {
  const AvailabilityEditorSnapshot({
    required this.canEdit,
    required this.canGrantDelegate,
    required this.timezone,
    required this.today,
    required this.rules,
    required this.overrides,
    required this.delegates,
    required this.bookedByDate,
    this.practitionerLabel,
  });

  /// May the caller change the hours and the overrides
  /// (`authz.can_edit_availability`)?
  final bool canEdit;

  /// May the caller add or remove DELEGATES
  /// (`authz.can_grant_availability_delegate` — the narrower tier)? A delegate
  /// has [canEdit] true and this FALSE, and the "Who can edit my times" section
  /// renders read-only for them.
  final bool canGrantDelegate;

  /// The facility's IANA zone. Carried for honesty in the copy, never used to
  /// convert a wall time.
  final String timezone;

  /// The FACILITY's calendar today — the date-picker's floor, and the boundary
  /// that decides which overrides render as "Past".
  final CalendarDate today;

  final List<AvailabilityRule> rules;
  final List<AvailabilityOverride> overrides;

  /// **null when the caller may not edit** — deliberately not an empty list. An
  /// empty list would state "nobody can edit these times", which is a different
  /// claim from "you are not allowed to see who can".
  final List<AvailabilityDelegate>? delegates;

  /// `{facility-local date -> still-standing appointment count}` over 90 days.
  /// Null below the edit gate, for the same reason as [delegates].
  final Map<CalendarDate, int>? bookedByDate;

  final String? practitionerLabel;

  /// True when this practitioner has published no hours at all — the first of
  /// surface 13's three distinct empties.
  bool get hasNoHours => rules.where((r) => r.active).isEmpty;

  /// The ACTIVE rules for one weekday, earliest first.
  List<AvailabilityRule> activeRulesFor(int weekday) => (rules
          .where((r) => r.active && r.weekday == weekday)
          .toList(growable: false)
        ..sort((a, b) => a.start.compareTo(b.start)))
      .toList(growable: false);

  /// EVERY rule for one weekday including inactive ones — what the editor must
  /// re-activate when a closed day is re-opened, rather than inserting a
  /// duplicate rule beside the dormant one.
  List<AvailabilityRule> allRulesFor(int weekday) => (rules
          .where((r) => r.weekday == weekday)
          .toList(growable: false)
        ..sort((a, b) => a.start.compareTo(b.start)))
      .toList(growable: false);

  /// How many still-standing appointments sit on [weekday] inside the counted
  /// horizon — the number the close-with-bookings notice states.
  ///
  /// Derived from [bookedByDate] rather than asked for separately, so the
  /// per-weekday total and the per-date total can never disagree.
  int bookedOnWeekday(int weekday) {
    final counts = bookedByDate;
    if (counts == null) return 0;
    var total = 0;
    counts.forEach((date, n) {
      if (date.postgresWeekday == weekday) total += n;
    });
    return total;
  }

  /// How many still-standing appointments sit on one calendar date — the number
  /// the "Close {Fri, 31 Jul}?" confirmation states.
  int bookedOnDate(CalendarDate date) => bookedByDate?[date] ?? 0;

  /// The combined total across several weekdays — the number the weekly
  /// close-with-bookings advisory states.
  ///
  /// Lives here rather than in the screen because the screen summed a
  /// `Set<int>` OF COUNTS: two closed weekdays carrying 3 bookings each
  /// collapsed to `{3}` and reported 3 instead of 6, understating exactly the
  /// figure the advisory exists to raise. Duplicate weekdays are ignored, but
  /// duplicate COUNTS are not.
  int bookedOnWeekdays(Iterable<int> weekdays) => weekdays
      .toSet()
      .fold<int>(0, (sum, weekday) => sum + bookedOnWeekday(weekday));

  /// The override standing on one calendar date, or null when the day is
  /// governed by the weekly template.
  ///
  /// `…0115`'s precedence rule is "an override BEATS the template", and at most
  /// one override exists per date, so a `firstWhere`-style lookup is the whole
  /// rule rather than a heuristic over several.
  AvailabilityOverride? overrideOn(CalendarDate date) {
    for (final o in overrides) {
      if (o.date == date) return o;
    }
    return null;
  }

  /// True when an override CLOSES this date — the fact the provider schedule
  /// could not previously see.
  ///
  /// This is deliberately NOT the same question as `ProviderScheduleDay
  /// .hasOverride`, which asks "did a window I received come from an override"
  /// (a CHANGED day, which still has windows). A CLOSED day resolves to zero
  /// windows, so it reports `hasOverride == false` by construction — the two
  /// must stay separate or the "Hours changed" chip lands on days whose hours
  /// were not changed but removed.
  bool isClosedOn(CalendarDate date) => overrideOn(date)?.closed ?? false;

  static AvailabilityEditorSnapshot fromJson(Map<String, dynamic> json) {
    final rawDelegates = json['delegates'];
    final rawBooked = json['booked_by_date'];
    return AvailabilityEditorSnapshot(
      canEdit: json['can_edit'] == true,
      canGrantDelegate: json['can_grant_delegate'] == true,
      timezone: (json['timezone'] as String?) ?? 'Asia/Karachi',
      today: CalendarDate.tryParse(json['today']) ??
          CalendarDate.fromParts(DateTime.now()),
      practitionerLabel:
          (json['practitioner_label'] as String?)?.trim().isEmpty ?? true
              ? null
              : (json['practitioner_label'] as String).trim(),
      rules: <AvailabilityRule>[
        for (final raw in (json['weekly'] as List<dynamic>? ?? const []))
          ?AvailabilityRule.tryFrom(raw),
      ],
      overrides: <AvailabilityOverride>[
        for (final raw in (json['overrides'] as List<dynamic>? ?? const []))
          ?AvailabilityOverride.tryFrom(raw),
      ],
      delegates: rawDelegates is! List
          ? null
          : <AvailabilityDelegate>[
              for (final raw in rawDelegates) ?AvailabilityDelegate.tryFrom(raw),
            ],
      bookedByDate: rawBooked is! Map
          ? null
          : <CalendarDate, int>{
              for (final entry in rawBooked.entries)
                if (CalendarDate.tryParse(entry.key) case final date?)
                  date: entry.value is int
                      ? entry.value as int
                      : int.tryParse('${entry.value}') ?? 0,
            },
    );
  }
}

/// The editable state of ONE day row in the "Weekly hours" section.
///
/// The editor holds seven of these and diffs them against the snapshot on save,
/// so a day the user never touched produces no RPC call at all.
class DayHours {
  const DayHours({
    required this.weekday,
    required this.open,
    required this.start,
    required this.end,
    required this.slotMinutes,
    this.ruleId,
    this.dormantRuleId,
  });

  final int weekday;
  final bool open;
  final WallTime start;
  final WallTime end;
  final int slotMinutes;

  /// The ACTIVE rule this row edits, when there is one. Null means the save must
  /// INSERT (`p_id` null).
  final String? ruleId;

  /// A rule that exists but is `active=false` — the row a previously-closed day
  /// left behind. Re-opening the day REACTIVATES it rather than inserting a
  /// second rule beside it, which is what stops a doctor's template growing a
  /// duplicate every time they toggle a switch.
  final String? dormantRuleId;

  /// The default a day with no rule at all opens with — 09:00–17:00, the
  /// working day the "Copy Monday to all weekdays" action is for.
  static DayHours blank(int weekday) => DayHours(
        weekday: weekday,
        open: false,
        start: const WallTime(9, 0),
        end: const WallTime(17, 0),
        slotMinutes: kDefaultSlotMinutes,
      );

  DayHours copyWith({
    bool? open,
    WallTime? start,
    WallTime? end,
    int? slotMinutes,
  }) =>
      DayHours(
        weekday: weekday,
        open: open ?? this.open,
        start: start ?? this.start,
        end: end ?? this.end,
        slotMinutes: slotMinutes ?? this.slotMinutes,
        ruleId: ruleId,
        dormantRuleId: dormantRuleId,
      );

  /// Copies another day's HOURS onto this weekday, keeping this row's own rule
  /// identity — "Copy Monday to all weekdays" must edit Tuesday's rule, not
  /// point Tuesday at Monday's.
  DayHours adoptHoursFrom(DayHours other) => DayHours(
        weekday: weekday,
        open: other.open,
        start: other.start,
        end: other.end,
        slotMinutes: other.slotMinutes,
        ruleId: ruleId,
        dormantRuleId: dormantRuleId,
      );

  /// The window is well-formed. Mirrors `…0115`'s own CHECK
  /// (`ends_at_local > starts_at_local`) so the UI refuses what the server
  /// would refuse, instead of surfacing a raw constraint violation.
  bool get isWellFormed => end.minutesOfDay > start.minutesOfDay;

  /// True when this row differs from [previous] in any way the server stores.
  bool differsFrom(DayHours previous) =>
      open != previous.open ||
      start != previous.start ||
      end != previous.end ||
      slotMinutes != previous.slotMinutes;

  /// The seven rows, seeded from a snapshot.
  ///
  /// A weekday with SEVERAL active rules (a morning and an evening clinic — the
  /// shape `…0115` deliberately supports and 07-07's resolver deliberately
  /// preserves) is shown as its FIRST window, and [extraRuleCount] tells the row
  /// to say so out loud. Silently editing one of two sessions, or silently
  /// deleting the other, would both be worse than admitting the editor renders
  /// one window per day.
  static List<DayHours> fromSnapshot(AvailabilityEditorSnapshot snapshot) =>
      <DayHours>[
        for (var weekday = 0; weekday < 7; weekday++)
          () {
            final active = snapshot.activeRulesFor(weekday);
            if (active.isNotEmpty) {
              final rule = active.first;
              return DayHours(
                weekday: weekday,
                open: true,
                start: rule.start,
                end: rule.end,
                slotMinutes: rule.slotMinutes,
                ruleId: rule.id,
              );
            }
            final dormant = snapshot.allRulesFor(weekday);
            if (dormant.isNotEmpty) {
              final rule = dormant.first;
              return DayHours(
                weekday: weekday,
                open: false,
                start: rule.start,
                end: rule.end,
                slotMinutes: rule.slotMinutes,
                dormantRuleId: rule.id,
              );
            }
            return DayHours.blank(weekday);
          }(),
      ];
}

/// How many ACTIVE rules beyond the first a weekday carries — the "and 1 more
/// session" disclosure. Zero for the ordinary single-session day.
int extraRuleCount(AvailabilityEditorSnapshot snapshot, int weekday) {
  final active = snapshot.activeRulesFor(weekday).length;
  return active <= 1 ? 0 : active - 1;
}

/// Monday…Sunday in the order the editor renders them.
///
/// The seven rows read Mon → Sun (the working week first, which is how a
/// Pakistani clinic's hours are actually described), while the VALUES stay
/// `EXTRACT(DOW)`-aligned so nothing has to be re-mapped on the wire.
const List<int> kWeekdayDisplayOrder = <int>[1, 2, 3, 4, 5, 6, 0];

/// The weekdays "Copy Monday to all weekdays" writes to — Tue…Fri.
const List<int> kCopyTargetWeekdays = <int>[2, 3, 4, 5];
