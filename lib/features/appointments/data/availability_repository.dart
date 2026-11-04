import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';
import '../domain/appointment_time_format.dart';
import '../domain/availability_template.dart';
import '../domain/free_slot.dart';
import '../domain/provider_search.dart';

part 'availability_repository.g.dart';

const String _fallbackMessage = 'Could not load available times.';

/// A typed failure carrying a user-safe, already-localized message. Mirrors
/// [AppointmentException] so the booking screen has one catch shape.
class AvailabilityException implements Exception {
  const AvailabilityException(
    this.message, {
    this.reason,
    this.isOffline = false,
  });

  final String message;

  /// The server's own refusal token when there was one (`rate_limited`,
  /// `query_too_short`, `invalid_mode`) — so the screen can say WHICH thing went
  /// wrong instead of one generic line. Never rendered raw.
  final String? reason;

  /// The request never reached the server (`looksOffline(e)` matched).
  ///
  /// Deliberately a SEPARATE field from [reason], not another token in it:
  /// `reason` means the server answered and refused, `isOffline` means it was
  /// never asked. Collapsing the two is what let the offline case render the
  /// same line as a 500 (07-UI-SPEC copywriting contract, surfaces 3 / 4).
  final bool isOffline;

  @override
  String toString() => 'AvailabilityException: $message';
}

/// The DISCOVERY + FREE-TIMES read seam (`api_search_providers` `…0118`,
/// `api_get_available_slots` `…0115`, `api_list_booking_subjects` `…0122`).
///
/// **keepAlive**, like [AppointmentRepository] and for the same reason (M-012):
/// the booking confirm happens inside a bottom sheet that is popped before the
/// call settles, and a transient widget reaching into an autoDispose notifier's
/// `Ref` is the disposed-`Ref` foot-gun where the RPC silently never runs.
///
/// It holds only READS. The one WRITE this flow performs — `api_book_appointment`
/// — lives on [AppointmentRepository] beside `cancel` and `reschedule`, because
/// those three are the appointment WRITERS and splitting them across two seams
/// would be the second place a future reader looks for "where does booking
/// happen".
class AvailabilityRepository {
  const AvailabilityRepository(this._supabase);

  final SupabaseClient _supabase;

  /// How many days the date strip covers (UI-SPEC surface 4: a 14-day rolling
  /// window).
  static const int horizonDays = 14;

  /// The three discovery paths (D7-09).
  ///
  /// ⚠ **This RPC is RATE-LIMITED at 120 calls per rolling hour per caller, and
  /// the budget is charged BEFORE any matching work** (`…0118:968`) — a refused
  /// or too-short query still costs one. A per-keystroke type-ahead would
  /// exhaust it in about a minute of typing, so the screen debounces and the
  /// `rate_limited` refusal has its own honest copy rather than reading as a
  /// generic failure.
  Future<List<ProviderSearchResult>> search({
    required ProviderSearchMode mode,
    required String query,
    String? specialtyCode,
    String? organizationId,
    String? errorMessage,
    String Function(String reason)? reasonMessage,
  }) async {
    try {
      final result = await _supabase.rpc<dynamic>(
        'api_search_providers',
        params: {
          'p_query': query,
          'p_mode': mode.wireValue,
          'p_organization_id': organizationId,
          'p_specialty_code': specialtyCode,
        },
      );
      return ProviderSearchResult.listFrom(result);
    } on PostgrestException catch (e) {
      throw _searchFailure(e, errorMessage, reasonMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// The ADVISORY free-times list for ONE facility-local calendar date.
  ///
  /// [date] is a DATE, not an instant: it is formatted `yyyy-MM-dd` and handed
  /// over as-is, never converted through a zone (contract § 1 — converting a
  /// date is the classic off-by-one).
  Future<List<FreeSlot>> slotsForDay({
    required String practitionerId,
    required String organizationId,
    required DateTime date,
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc<dynamic>(
        'api_get_available_slots',
        params: {
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_date': dateOnly(date),
        },
      );
      return FreeSlot.listFrom(result);
    } on PostgrestException {
      throw AvailabilityException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// The whole date-strip horizon in ONE logical read.
  ///
  /// ## Why a horizon rather than one day at a time
  ///
  /// The date strip must render UNAVAILABLE days as dimmed, non-selectable and
  /// semantically labelled (UI-SPEC surface 4) — that is a promise about days the
  /// patient has NOT selected, so a one-day-at-a-time fetch cannot keep it. It
  /// would leave every square looking tappable and turn the "no times" answer
  /// into a dead tap, which is the exact thing the spec forbids.
  ///
  /// ## Which calendar dates are asked for, and why it is not simply "today"
  ///
  /// The client cannot know the FACILITY's calendar date before it has seen a
  /// slot (nothing upstream discloses `facilities.timezone`). So the span asked
  /// for starts one day BEFORE the device's date and runs [horizonDays] + 2 days
  /// — wide enough that the facility's own "today" is inside it whichever side of
  /// the date line the device sits. The returned slots then carry the real zone,
  /// [horizonFrom] recomputes the facility's today from it, and the strip is cut
  /// to that. A day that comes back EMPTY keeps the exact date it was asked for,
  /// which is unambiguous: that date is what the server resolved the day against.
  ///
  /// The calls run concurrently: they are `STABLE` reads of published hours with
  /// no rate limit of their own (unlike [search]), and 16 sequential round-trips
  /// would make entering the time step feel broken on a Pakistani mobile network.
  Future<List<DaySlots>> horizon({
    required String practitionerId,
    required String organizationId,
    DateTime? now,
    String? errorMessage,
  }) async {
    final anchor = (now ?? DateTime.now());
    final firstCandidate = DateTime(
      anchor.year,
      anchor.month,
      anchor.day,
    ).subtract(const Duration(days: 1));
    final candidates = <DateTime>[
      for (var i = 0; i < horizonDays + 2; i++)
        firstCandidate.add(Duration(days: i)),
    ];

    final results = await Future.wait<List<FreeSlot>>([
      for (final date in candidates)
        slotsForDay(
          practitionerId: practitionerId,
          organizationId: organizationId,
          date: date,
          errorMessage: errorMessage,
        ),
    ]);

    // DF-113 — WHY a day is shut, for the days in this very span. ONE ranged
    // call rather than a second per-day fan-out: the note above about 16
    // round-trips on a Pakistani mobile network applies twice as hard to 32.
    //
    // It rides alongside, NOT inside, `slotsForDay`: it must not be able to fail
    // the strip. A closed day already renders correctly without a reason — that
    // is exactly what shipped before this — so a failure here degrades to the
    // older wording instead of turning a working booking flow into an error.
    final closed = await _closedDaysOrEmpty(
      practitionerId: practitionerId,
      organizationId: organizationId,
      from: candidates.first,
      to: candidates.last,
    );

    return <DaySlots>[
      for (var i = 0; i < candidates.length; i++)
        () {
          final day = DateTime.utc(
            candidates[i].year,
            candidates[i].month,
            candidates[i].day,
          );
          final key = dateOnly(day);
          return DaySlots(
            day: day,
            slots: results[i],
            closedByOverride: closed.containsKey(key),
            closedReason: closed[key],
          );
        }(),
    ];
  }

  /// The closed-by-override dates in `[from, to]`, keyed `yyyy-MM-dd`, mapped to
  /// their recorded reason (null when the override carries none).
  ///
  /// Swallows every failure into an empty map ON PURPOSE — see the call site.
  /// The distinction the map encodes is PRESENCE of the key, never the value, so
  /// "closed with no reason recorded" survives the round trip as a null value
  /// rather than collapsing into "not closed".
  Future<Map<String, String?>> _closedDaysOrEmpty({
    required String practitionerId,
    required String organizationId,
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final rows = await _supabase.rpc<dynamic>(
        'api_get_closed_days',
        params: {
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_from': dateOnly(from),
          'p_to': dateOnly(to),
        },
      );
      if (rows is! List) return const {};
      return {
        for (final row in rows.whereType<Map>())
          if (row['date'] is String) row['date'] as String: row['reason'] as String?,
      };
    } catch (_) {
      return const {};
    }
  }

  /// The "Booking for…" options (D7-08 / `…0122`).
  ///
  /// Returns the caller's own patient id plus every ACTIVE proxy dependent. With
  /// no dependents the list is length 1, and the selector renders a static label
  /// with no chevron rather than a dropdown with one option (the DF-76 honesty
  /// rule — never advertise a choice that is not one).
  Future<List<BookingSubject>> bookingSubjects({String? errorMessage}) async {
    try {
      final result = await _supabase.rpc<dynamic>('api_list_booking_subjects');
      return BookingSubject.listFrom(result);
    } on PostgrestException {
      throw AvailabilityException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  // ── The AVAILABILITY EDITOR (07-14 / D7-35 / D7-01) ───────────────────────
  //
  // Reads through `…0124`; writes through the three `…0115` editor RPCs. The
  // read is one call because the editor cannot render a single row without ALL
  // of it — the two authority tiers decide whether the screen is a form or a
  // read-only view, and both are `authz.*` predicates a client cannot evaluate.
  //
  // NOTHING here converts a wall time. `starts_at_local` / `ends_at_local` are
  // `time` columns and travel as `HH:mm` text in both directions
  // ([WallTime.wireValue]); the dates travel as `yyyy-MM-dd`
  // ([CalendarDate.wireValue]). See `availability_template.dart`'s header.

  /// The editor's whole read (`api_get_availability_editor`).
  ///
  /// A caller admitted by neither the edit authority nor facility access is
  /// REFUSED server-side; that arrives here as an [AvailabilityException] and
  /// the screen renders its error state. The **permission-denied** case is a
  /// different thing entirely and is a SUCCESSFUL read carrying
  /// `can_edit: false` — a facility colleague may see a doctor's published
  /// hours, they just may not change them.
  Future<AvailabilityEditorSnapshot> editorSnapshot({
    required String practitionerId,
    required String organizationId,
    String? errorMessage,
  }) async {
    try {
      final result =
          await _supabase.rpc(
                'api_get_availability_editor',
                params: {
                  'p_practitioner_id': practitionerId,
                  'p_organization_id': organizationId,
                },
              )
              as Map<String, dynamic>;
      return AvailabilityEditorSnapshot.fromJson(result);
    } on PostgrestException {
      throw AvailabilityException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// Creates or edits ONE weekly rule (`api_upsert_availability_template`).
  ///
  /// [ruleId] null INSERTs; non-null UPDATEs that rule in place. `…0115` is
  /// explicit about why it is not an upsert keyed on the weekday: a weekday
  /// legitimately carries several rules (a morning and an evening clinic), and
  /// "upsert by weekday" would silently destroy one of them.
  ///
  /// [effectiveFrom] is deliberately NOT sent. The RPC derives it from the
  /// FACILITY's calendar date; sending the device's would reintroduce the
  /// `…0072` class of defect (a Pakistani clinic before 05:00 local is still on
  /// the previous UTC date).
  Future<void> upsertRule({
    required String practitionerId,
    required String organizationId,
    required int weekday,
    required WallTime start,
    required WallTime end,
    required int slotMinutes,
    bool active = true,
    String? ruleId,
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc<dynamic>(
        'api_upsert_availability_template',
        params: {
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_weekday': weekday,
          'p_starts_at_local': start.wireValue,
          'p_ends_at_local': end.wireValue,
          'p_slot_minutes': slotMinutes,
          'p_active': active,
          'p_id': ruleId,
        },
      );
    } on PostgrestException catch (e) {
      throw _editorFailure(e, errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// Sets, replaces or CLEARS one per-day override (`api_set_availability_override`).
  ///
  /// [kind] is `closed` · `custom` · `clear`. The `clear` verb is 07-07's own
  /// addition and it matters here: the table is RPC-only, so without it a
  /// mis-entered holiday would strand a practitioner's day shut with no client
  /// path to undo it.
  Future<void> setOverride({
    required String practitionerId,
    required String organizationId,
    required CalendarDate date,
    required String kind,
    WallTime? start,
    WallTime? end,
    int? slotMinutes,
    String? reason,
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc<dynamic>(
        'api_set_availability_override',
        params: {
          'p_practitioner_id': practitionerId,
          'p_organization_id': organizationId,
          'p_override_date': date.wireValue,
          'p_kind': kind,
          'p_starts_at_local': start?.wireValue,
          'p_ends_at_local': end?.wireValue,
          'p_slot_minutes': slotMinutes,
          'p_reason': reason,
        },
      );
    } on PostgrestException catch (e) {
      throw _editorFailure(e, errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// Grants ([active] true) or revokes (false) a delegate
  /// (`api_set_availability_delegate`).
  ///
  /// Gated server-side by the NARROWER `authz.can_grant_availability_delegate`
  /// — a delegate calling this is refused, because a delegate who could appoint
  /// delegates could make their own authority permanent. The UI mirrors that by
  /// rendering the section read-only, and the server is what enforces it.
  Future<void> setDelegate({
    required String practitionerId,
    required String delegateUserId,
    required bool active,
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc<dynamic>(
        'api_set_availability_delegate',
        params: {
          'p_practitioner_id': practitionerId,
          'p_delegate_user_id': delegateUserId,
          'p_active': active,
        },
      );
    } on PostgrestException catch (e) {
      throw _editorFailure(e, errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// The staff directory search behind "Add someone" (`api_search_consent_grantees`,
  /// `…0045`) in its `provider` mode.
  ///
  /// **Reused rather than rebuilt**, and its scope is stated rather than
  /// implied: it searches CLINICAL STAFF across the deployment (doctor · nurse ·
  /// pharmacist · lab_technician · lab_admin — admins and patients are excluded
  /// there by construction), NOT the acting facility's roster. No shipped read
  /// path lists another facility's members to a doctor, and
  /// `api_set_availability_delegate` imposes no facility restriction of its own
  /// either — so a UI that called this "your clinic's staff" would be saying
  /// something neither layer enforces. The field says "staff" and DF-119
  /// carries the narrowing.
  ///
  /// ⚠ RATE-LIMITED at 120 calls per rolling hour per caller, charged BEFORE any
  /// matching work (`…0045:100`) — so the picker debounces exactly as the
  /// provider search does, and the minimum is 3 characters.
  Future<List<DelegateCandidate>> searchStaff({
    required String query,
    String? errorMessage,
    String Function(String reason)? reasonMessage,
  }) async {
    try {
      final result = await _supabase.rpc<dynamic>(
        'api_search_consent_grantees',
        params: {'p_query': query, 'p_grantee_type': 'provider'},
      );
      // `…0045:184` returns a FLAT array — providers first, then facilities,
      // each tagged with its own `grantee_type`. Read from the migration, not
      // from the shape the name suggests. Facilities are filtered out here as
      // well as by `p_grantee_type`, because a delegate is a person.
      if (result is! List) return const [];
      return <DelegateCandidate>[
        for (final raw in result)
          if (raw is Map && raw['grantee_type'] == 'provider')
            if (raw['id'] case final String id)
              DelegateCandidate(
                userId: id,
                label: (raw['label'] as String?)?.trim() ?? '',
                role: raw['sublabel'] as String?,
              ),
      ];
    } on PostgrestException catch (e) {
      throw _searchFailure(e, errorMessage, reasonMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw AvailabilityException(
          errorMessage ?? _fallbackMessage,
          isOffline: true,
        );
      }
      rethrow;
    }
  }

  /// The editor RPCs RAISE `P0001` with a bare token. Matching on the token
  /// keeps the actionable refusals apart from a transport failure; the token
  /// itself is never shown.
  AvailabilityException _editorFailure(
    PostgrestException e,
    String? errorMessage,
  ) {
    for (final reason in const [
      'not_authorized',
      'practitioner_not_at_facility',
      'invalid_effective_range',
      'invalid_window',
      'unknown_template_row',
      'cannot_delegate_to_self',
      'unknown_delegate',
    ]) {
      if (e.message.contains(reason)) {
        return AvailabilityException(
          errorMessage ?? _fallbackMessage,
          reason: reason,
        );
      }
    }
    return AvailabilityException(errorMessage ?? _fallbackMessage);
  }

  AvailabilityException _searchFailure(
    PostgrestException e,
    String? errorMessage,
    String Function(String reason)? reasonMessage,
  ) {
    // `…0118` RAISEs P0001 with a bare token as the message. Matching on the
    // token keeps the three actionable refusals apart from a transport failure,
    // and the token itself is never shown — `reasonMessage` maps it to l10n.
    for (final reason in const [
      'rate_limited',
      'query_too_short',
      'invalid_mode',
    ]) {
      if (e.message.contains(reason)) {
        return AvailabilityException(
          reasonMessage?.call(reason) ?? errorMessage ?? _fallbackMessage,
          reason: reason,
        );
      }
    }
    return AvailabilityException(errorMessage ?? _fallbackMessage);
  }

  /// A calendar DATE as the server's `date` parameter wants it. Built from the
  /// y/m/d directly — never through a zone conversion.
  ///
  /// **A WIRE value, so it is built by hand rather than by a formatter** — the
  /// same shape as `CalendarDate.wireValue`. This deliberately did NOT move to
  /// `AppDateFormat` in the D23 locale sweep: a wire value must be
  /// locale-INVARIANT, and seven of Flutter's shipped locales set `ZERODIGIT`
  /// (`as bn fa mr my ne ps`), so a locale-sensitive `yyyy-MM-dd` can emit
  /// non-ASCII digits straight into an RPC argument. Removing the formatter
  /// makes that impossible by construction instead of by choosing the right
  /// locale — there is no longer a locale to get wrong.
  ///
  /// The year is `padLeft(4)` deliberately: `DateFormat('yyyy')` zero-pads and a
  /// bare `'${date.year}'` does not, so a year under 1000 would have emitted
  /// `999-01-01` where the old code emitted `0999-01-01`. Unreachable for a
  /// booking date, but it is a real difference, and a wire format is the last
  /// place to leave one lying around.
  @visibleForTesting
  static String dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// The FACILITY-local calendar day the strip should start on, derived from the
/// horizon's own payload.
///
/// The first slot that carries a zone is the source of truth; with no slot
/// anywhere in the horizon (a doctor who publishes nothing) there is nothing to
/// derive and the device's date is used, which is harmless because that case
/// renders the horizon-empty state and never a strip.
DateTime horizonFrom(List<DaySlots> horizon, {DateTime? now}) {
  final anchor = (now ?? DateTime.now()).toUtc();
  for (final day in horizon) {
    for (final slot in day.slots) {
      return AppointmentTimeFormat.dayKey(anchor, slot.timezone);
    }
  }
  final local = now ?? DateTime.now();
  return DateTime.utc(local.year, local.month, local.day);
}

/// keepAlive — see the class doc (M-012).
@Riverpod(keepAlive: true)
AvailabilityRepository availabilityRepository(Ref ref) =>
    AvailabilityRepository(ref.watch(supabaseClientProvider));
