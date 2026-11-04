/// Appointment lifecycle status + the additive markers that render beside it.
///
/// **D7-17** picks seven of the ten FHIR `Appointment.status` values the
/// `appointments` table already permits (`supabase/migrations/
/// 20260618000037_appointment.sql:37-39`). The three unused ones (`proposed`,
/// `entered-in-error`, `checked-in`) are deliberately absent: every status we
/// keep needs a transition rule, a screen state and a test.
///
/// The enum name IS the wire value for six of the seven; `noshow` is spelled
/// exactly as the CHECK constraint spells it. [AppointmentStatus.fromWire] is
/// the ONE place that maps the database string, so no screen hand-rolls a
/// `switch` over raw text (the DF-90 / M-006 "one shared thing" rule applied to
/// a mapping rather than a widget).
///
/// Rendering lives in `lib/core/widgets/priority_chip.dart`
/// (`AppointmentStatusChip` / `AppointmentMarkerChip`) — colour + icon + label,
/// never colour alone (DESIGN-SYSTEM §2.6 / WCAG 1.4.1).
library;

/// The seven D7-17 appointment statuses.
enum AppointmentStatus {
  /// Confirmed and upcoming.
  booked,

  /// The patient is here, waiting on you — the D7-20 action state.
  arrived,

  /// Visit completed (set when the linked encounter finalizes).
  fulfilled,

  /// Cancelled by the patient (D7-18) or by staff.
  cancelled,

  /// Staff recorded non-attendance (D7-19, manual — there is no sweep).
  noshow,

  /// A staff-proposed time awaiting patient confirmation (LBF-9).
  ///
  /// SCHEMA-RESERVED in Phase 7: no producer ships this phase (DF-99/DF-100).
  pending,

  /// No confirmed time; the patient wants the next opening (LBF-9). Carries a
  /// `desired_date` and NO `start_time`.
  ///
  /// SCHEMA-RESERVED in Phase 7: no producer ships this phase (DF-99/DF-100).
  waitlist;

  /// The exact string stored in `public.appointments.status`.
  String get wireValue => name;

  /// Maps a database status string onto the enum.
  ///
  /// Throws [ArgumentError] on anything outside the D7-17 set — including the
  /// three FHIR values the table permits but the product does not use. A silent
  /// fallback would render a *plausible* wrong status, which is worse than a
  /// loud failure on a value the CHECK constraint should never have allowed
  /// through (ENGINEERING.md §2 — no placeholders, no fake data).
  static AppointmentStatus fromWire(String value) =>
      tryFromWire(value) ??
      (throw ArgumentError.value(
        value,
        'value',
        'not one of the D7-17 appointment statuses '
            '(${AppointmentStatus.values.map((s) => s.wireValue).join(', ')})',
      ));

  /// Non-throwing [fromWire] — `null` when [value] is outside the D7-17 set.
  static AppointmentStatus? tryFromWire(String value) {
    for (final status in AppointmentStatus.values) {
      if (status.wireValue == value) return status;
    }
    return null;
  }
}

/// Which visual register a marker belongs to.
///
/// This distinction is **measured, not stylistic** — see [AppointmentMarker].
enum AppointmentMarkerRegister {
  /// A tinted `StatusPill`: a status-register foreground on its own light tint.
  pill,

  /// An icon + `textSecondary` text sitting directly on `surface` — NOT a
  /// tinted pill.
  inline,
}

/// Additive markers. They render **beside** a status pill and never replace one
/// (07-UI-SPEC.md § "Additive markers (NOT statuses)").
enum AppointmentMarker {
  /// `appointments.is_overbook = true` (D7-05).
  overbooked,

  /// Booked for someone else via `patient_relationships` (D7-08).
  forDependent,

  /// `previous_appointment_id` points back at an earlier time (D7-16).
  movedFrom,

  /// This appointment was superseded by a later one (D7-16).
  movedTo,

  /// The day carries an availability override (D7-01b).
  hoursChanged;

  /// Whether the marker's label interpolates a caller-supplied value (a
  /// dependent's name, or a formatted date-time).
  bool get takesValue => switch (this) {
        AppointmentMarker.overbooked => false,
        AppointmentMarker.hoursChanged => false,
        AppointmentMarker.forDependent => true,
        AppointmentMarker.movedFrom => true,
        AppointmentMarker.movedTo => true,
      };

  /// The register this marker renders in.
  ///
  /// [overbooked] and [hoursChanged] carry a status hue (`labAbnormal` /
  /// `pending`) that is AA-clean on its own tint, so they are pills.
  ///
  /// [forDependent], [movedFrom] and [movedTo] are **[AppointmentMarkerRegister.inline]
  /// by measurement**: the UI-SPEC gives them a `textSecondary` foreground, and
  /// `textSecondary` on `accentSoft` measures **4.34 (Sky Clinical) / 4.40
  /// (Teal·Navy·Gold) / 4.25 (Cyan·Peach)** in light — all three BELOW the
  /// WCAG-AA 4.5 floor (`python scripts/wcag_audit.py`, 2026-07-27). The
  /// UI-SPEC's own wording is "`accentSoft` **icon tile** + `textSecondary`
  /// **text**", i.e. the tint is behind the ICON and the text sits on `surface`
  /// (4.86 / 5.16 / 4.85 — AA-clean). Turning these into tinted pills would
  /// ship a sub-AA surface; the auditor records the composition as KNOWN-BAD so
  /// it cannot be re-invented (incident M-042).
  AppointmentMarkerRegister get register => switch (this) {
        AppointmentMarker.overbooked => AppointmentMarkerRegister.pill,
        AppointmentMarker.hoursChanged => AppointmentMarkerRegister.pill,
        AppointmentMarker.forDependent => AppointmentMarkerRegister.inline,
        AppointmentMarker.movedFrom => AppointmentMarkerRegister.inline,
        AppointmentMarker.movedTo => AppointmentMarkerRegister.inline,
      };
}
