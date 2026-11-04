import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/appointment_time_format.dart';
import '../../domain/free_slot.dart';
import 'advisory_notice_card.dart';

/// The D7-13 race-loser recovery — **a first-class state, never a snackbar**
/// (UI-SPEC surface 7).
///
/// ## Why it replaces the sheet's body instead of dismissing it
///
/// Dismissing to the list would answer "did my booking work?" with an empty
/// screen. The patient is one tap from a good outcome, so the card keeps the
/// sheet open and puts those taps in front of them.
///
/// ## Why the alternatives are ROWS carrying their own day, not bare time chips
///
/// The founder's decision on this surface (07-DESIGN-GATE #4). A bare `2:00 PM`
/// chip has no day, and a patient reading it as "today" would arrive on the
/// wrong date. Every row therefore reads `Today · 9:20 – 9:40 AM` or
/// `Wed, 29 Jul · 9:00 AM`.
///
/// ⚠ **CORRECTED at the 07-16 close.** This comment used to justify the rule by
/// claiming `authz.advisory_next_free` "legitimately rolls onto ANOTHER day".
/// It does not, and cannot: it derives ONE facility calendar date
/// (`…0117:162`) and passes it to `api_get_available_slots`, which takes a
/// single `p_date`. The server's alternatives are ALWAYS same-day. The
/// day-carrying row still earns its keep — [nextBeyondDay] renders through the
/// same row and genuinely is on another day — but the stated reason was false,
/// and it was the premise a dead code branch rested on.
///
/// ## Why it is a plain card with a border, not a washed banner
///
/// D6-45, measured: a status pill on a 0.14 wash is **4.19 — it FAILS AA**. Every
/// advisory surface in this phase is therefore `surface` + a status-coloured 1px
/// border + the shared [StatusPill]. This card is one of the two the gate named.
///
/// ## The reschedule line is mandatory, not decorative
///
/// `api_reschedule_appointment` holds the cancel and the insert in ONE
/// subtransaction, so a lost race unwinds both and the original really is still
/// booked (LBF-10). [originalStillBooked] states that fact — without it the
/// patient's reasonable assumption is that they now have nothing.
class SlotTakenRecoveryCard extends StatelessWidget {
  const SlotTakenRecoveryCard({
    super.key,
    required this.takenSlotStart,
    required this.timezone,
    required this.alternatives,
    required this.onPick,
    required this.onSeeAllTimes,
    this.nextBeyondDay,
    this.originalStillBooked = false,
    this.busySlotStart,
    this.nowUtc,
  });

  /// The instant the patient tried to book and lost.
  final DateTime takenSlotStart;

  /// The FACILITY's zone — every time on this card renders in it.
  final String timezone;

  /// `next_free`, already parsed. Empty is a REAL state with its own copy, not
  /// an empty list rendered as nothing.
  ///
  /// **Always same-day.** `authz.advisory_next_free` derives ONE facility
  /// calendar date (`…0117:162`) and passes it to `api_get_available_slots`,
  /// which takes a single `p_date` — so this list can never roll onto another
  /// day. [nextBeyondDay] is what covers that case.
  final List<FreeSlot> alternatives;

  /// The first opening AFTER the requested day, from the horizon the time step
  /// already loaded — or null when the whole horizon is empty.
  ///
  /// This is what separates UI-SPEC surface 7's two distinct empties. Without
  /// it, a patient whose chosen day merely filled up was told "there are no
  /// other open times we can offer right now" — false, and the one thing a
  /// recovery card must never be. The server cannot supply it (see
  /// [alternatives]), so it comes from the client's own horizon.
  final FreeSlot? nextBeyondDay;

  final ValueChanged<FreeSlot> onPick;
  final VoidCallback onSeeAllTimes;

  /// True during a RESCHEDULE — adds the mandatory reassurance line.
  final bool originalStillBooked;

  /// The alternative whose re-book is currently in flight; its row is busy and
  /// the others are disabled (an idempotent submit, UI-SPEC surface 7 loading).
  final DateTime? busySlotStart;

  final DateTime? nowUtc;

  /// At most three alternatives are offered. `advisory_next_free` returns up to
  /// six; a wall of options is a decision, not a recovery.
  static const int maxAlternatives = 3;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final now = (nowUtc ?? DateTime.now()).toUtc();

    final sameDay = alternatives.take(maxAlternatives).toList(growable: false);
    final takenTime = AppointmentTimeFormat.time(takenSlotStart, timezone);

    // THE THREE EMPTIES OF SURFACE 7, which used to be two.
    //
    // `alternatives` is always same-day (see the field doc), so "no same-day
    // slots" does NOT mean "nothing anywhere" — and telling a patient there is
    // nothing when the horizon holds an opening tomorrow is the one thing a
    // recovery card must never do. The distinction comes from [nextBeyondDay],
    // which the server cannot supply and the client already has.
    final rollover = sameDay.isEmpty ? nextBeyondDay : null;
    final offered = rollover == null ? sameDay : <FreeSlot>[rollover];

    final String body;
    if (sameDay.isNotEmpty) {
      body = l10n.bookSlotTakenBody(takenTime);
    } else if (rollover != null) {
      // The requested day filled up, but the horizon has something later. Say
      // WHICH day is full and offer the next opening as a one-tap row.
      body = l10n.bookSlotTakenDayFull(
        takenTime,
        AppointmentTimeFormat.weekdayDate(takenSlotStart, timezone),
      );
    } else {
      // Genuinely nothing in the horizon — the only honest use of this copy.
      body = l10n.bookSlotTakenNothingLeft(takenTime);
    }

    return Semantics(
      liveRegion: true,
      container: true,
      child: Card(
        margin: EdgeInsetsDirectional.zero,
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          side: BorderSide(color: colors.labAbnormal),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Symbols.event_busy, size: 20, color: colors.labAbnormal),
                  SizedBox(width: dimens.sm),
                  Expanded(
                    child: Text(
                      l10n.bookSlotTakenTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              SizedBox(height: dimens.sm),
              Text(body, style: theme.textTheme.bodyMedium),
              if (originalStillBooked) ...[
                SizedBox(height: dimens.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Symbols.check_circle,
                      size: 18,
                      color: colors.labNormal,
                    ),
                    SizedBox(width: dimens.xs),
                    Expanded(
                      child: Text(
                        l10n.bookSlotTakenOriginalSafe,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: colors.labNormal),
                      ),
                    ),
                  ],
                ),
              ],
              for (final slot in offered) ...[
                SizedBox(height: dimens.sm),
                _AlternativeRow(
                  slot: slot,
                  nowUtc: now,
                  isBusy: busySlotStart != null &&
                      slot.start.toUtc() == busySlotStart!.toUtc(),
                  // Any in-flight re-book disables the others: two concurrent
                  // bookings from one patient is a second race, self-inflicted.
                  onTap: busySlotStart != null ? null : () => onPick(slot),
                ),
              ],
              SizedBox(height: dimens.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: busySlotStart != null ? null : onSeeAllTimes,
                  icon: const Icon(Symbols.calendar_month, size: 18),
                  label: Text(l10n.bookSlotTakenSeeAll),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One alternative, as a full row carrying its DAY — never a bare time chip.
class _AlternativeRow extends StatelessWidget {
  const _AlternativeRow({
    required this.slot,
    required this.nowUtc,
    required this.isBusy,
    required this.onTap,
  });

  final FreeSlot slot;
  final DateTime nowUtc;
  final bool isBusy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final label = l10n.bookSlotTakenAlternative(
      AppointmentTimeFormat.shortDay(l10n, slot.start, slot.timezone,
          nowUtc: nowUtc),
      AppointmentTimeFormat.rangeWithZone(
        l10n,
        slot.start,
        slot.end,
        slot.timezone,
      ),
    );

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(dimens.radiusSm),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: dimens.md,
              vertical: dimens.sm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(dimens.radiusSm),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: theme.textTheme.bodyLarge),
                ),
                if (isBusy)
                  const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Symbols.chevron_right,
                    size: 20,
                    color: colors.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The D7-04 self-overlap warning (UI-SPEC surface 6) — **advisory, and NOT an
/// error**.
///
/// It lives beside the recovery card because they are the same visual contract
/// (D6-45: plain `surface` + a 1px status border + the shared [StatusPill], never
/// a washed banner) and because the confirm sheet composes both.
///
/// The two things this must never become:
///
/// 1. **A blocker.** The primary action stays "Book anyway" in normal `primary`
///    style — never `errorRed`. Bringing a relative to your own appointment slot
///    is a legitimate, common thing; the double booking is the patient's to make.
/// 2. **A gate that fails closed.** When the overlap CHECK itself fails, the card
///    degrades to one honest `bodySmall` line ("We couldn't check your other
///    appointments.") and Confirm stays ENABLED — the deliberate inverse of the
///    Phase-6 fail-CLOSED dispense gate, because an overlap is a courtesy and a
///    dispense contraindication is a safety interlock.
class SelfOverlapWarning extends StatelessWidget {
  const SelfOverlapWarning({
    super.key,
    required this.overlappingWhen,
    required this.overlapCount,
  });

  /// The clashing appointment's own rendered time. Null when [overlapCount] > 1.
  final String? overlappingWhen;

  final int overlapCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final body = overlapCount > 1 || overlappingWhen == null
        ? l10n.bookOverlapBodyMultiple(overlapCount)
        : l10n.bookOverlapBody(overlappingWhen!);

    // 07-14 EXTRACTED the card shell into [AdvisoryNoticeCard] because the
    // force-overbook card and the availability "already booked" notice need the
    // identical treatment. The ARGUMENTS were re-verified against the shape this
    // widget shipped with — same `labAbnormal`/`labAbnormalBg` pair, same
    // `Symbols.warning`, same `liveRegion` semantics — because a
    // fix-everywhere that swaps in a shared widget must check each call site's
    // arguments, not merely that it now calls the shared thing (M-006's second
    // limb, the DF-71 lesson).
    return AdvisoryNoticeCard(
      title: l10n.bookOverlapTitle,
      body: body,
      pillLabel: l10n.bookOverlapPill,
      pillIcon: Symbols.warning,
      fg: colors.labAbnormal,
      lightTint: colors.labAbnormalBg,
    );
  }
}
