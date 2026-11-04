/// The discovery-step models (UI-SPEC surface 3, D7-09/D7-10/D7-40) plus the
/// two label reads `…0122` added for the booking flow.
///
/// `public.api_search_providers` (`…0118`) returns a heterogeneous jsonb array
/// discriminated by a `type` key, so these are a sealed hierarchy rather than one
/// class with mostly-null fields: a specialty row has no practitioner id and a
/// facility row has no specialty list, and encoding that as nullable columns is
/// how a screen ends up rendering an empty chip for a field that was never meant
/// to exist on that row.
library;

/// The three discovery paths, in the founder-approved segmented order.
///
/// **Specialty is the default** (07-DESIGN-GATE surface 5, and D7-09): it is the
/// patient's natural mental model, and D7-40 seeds patient-facing aliases
/// precisely for it. The founder explicitly DECLINED the single blended search
/// field, so the segments are the affordance.
enum ProviderSearchMode {
  specialty,
  provider,
  facility;

  /// The exact `p_mode` string `…0118` accepts. A value outside the three raises
  /// `invalid_mode` server-side.
  String get wireValue => name;
}

/// One discovery result row.
sealed class ProviderSearchResult {
  const ProviderSearchResult();

  /// The row's primary line.
  String get label;

  static ProviderSearchResult? tryFromJson(Map<String, dynamic> json) =>
      switch (json['type']) {
        'specialty' => SpecialtyResult.fromJson(json),
        'provider' => ProviderResult.fromJson(json),
        'facility' => FacilityResult.fromJson(json),
        // An unknown discriminator is DROPPED rather than rendered as a blank
        // row: a row the client cannot describe is not a row the patient can
        // act on, and a blank tappable is worse than an absent one.
        _ => null,
      };

  static List<ProviderSearchResult> listFrom(Object? payload) {
    if (payload is! List) return const [];
    return payload
        .whereType<Map>()
        .map((row) => tryFromJson(row.cast<String, dynamic>()))
        .whereType<ProviderSearchResult>()
        .toList(growable: false);
  }
}

/// A bookable specialty. Only `is_bookable` specialties reach a patient (D7-10).
class SpecialtyResult extends ProviderSearchResult {
  const SpecialtyResult({
    required this.code,
    required this.display,
    required this.doctorCount,
    this.aliasHint,
  });

  final String code;
  final String display;

  /// The patient-facing alias — the one that MATCHED the query when there was
  /// one, else the shortest seeded alias as a general hint (`…0118:1009`). It is
  /// what the row's "also called {…}" sub-line says, and it is null when the
  /// catalogue records no alias, in which case the sub-line is absent rather
  /// than empty.
  final String? aliasHint;

  /// How many doctors are TAKING APPOINTMENTS in this specialty. Zero is the
  /// honest-empty case the UI-SPEC requires ("No doctors are taking appointments
  /// in {Pediatrics} yet"), and the row stays tappable so the patient sees WHY.
  final int doctorCount;

  @override
  String get label => display;

  bool get hasBookableDoctors => doctorCount > 0;

  factory SpecialtyResult.fromJson(Map<String, dynamic> json) => SpecialtyResult(
        code: json['code'] as String? ?? '',
        display: json['display'] as String? ?? '',
        aliasHint: _text(json['alias_hint']),
        doctorCount: _int(json['doctor_count']),
      );
}

/// A doctor.
class ProviderResult extends ProviderSearchResult {
  const ProviderResult({
    required this.practitionerId,
    required this.label,
    required this.specialties,
    required this.organizations,
    required this.takingAppointments,
  });

  final String practitionerId;

  @override
  final String label;

  /// Specialty DISPLAY strings, primary first (`…0118:1060`).
  final List<String> specialties;

  /// The facilities where this doctor publishes hours. Empty means the time step
  /// has nowhere to look, which the row says rather than hides.
  final List<FacilityRef> organizations;

  /// "This doctor publishes hours here" — NOT "a free slot exists". `…0118:917`
  /// is explicit that free/busy is a per-day compute owned by
  /// `api_get_available_slots`, so this must never be rendered as "next free".
  final bool takingAppointments;

  /// The comma-joined specialty line, or null when none is recorded (rather than
  /// an empty string that renders as a stray separator).
  String? get specialtyLine =>
      specialties.isEmpty ? null : specialties.join(', ');

  factory ProviderResult.fromJson(Map<String, dynamic> json) => ProviderResult(
        practitionerId: json['practitioner_id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        specialties: (json['specialties'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false),
        organizations: (json['organizations'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((row) => FacilityRef.fromJson(row.cast<String, dynamic>()))
            .toList(growable: false),
        takingAppointments: json['taking_appointments'] == true,
      );
}

/// A clinic, as it appears inside a [ProviderResult].
class FacilityRef {
  const FacilityRef({required this.id, required this.name, this.type});

  final String id;
  final String name;
  final String? type;

  factory FacilityRef.fromJson(Map<String, dynamic> json) => FacilityRef(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        type: _text(json['type']),
      );
}

/// A clinic, as a top-level discovery row.
class FacilityResult extends ProviderSearchResult {
  const FacilityResult({
    required this.id,
    required this.label,
    required this.doctorCount,
    this.sublabel,
  });

  final String id;

  @override
  final String label;

  /// The facility TYPE (`clinic` / `hospital` / `lab` …).
  final String? sublabel;

  final int doctorCount;

  factory FacilityResult.fromJson(Map<String, dynamic> json) => FacilityResult(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        sublabel: _text(json['sublabel']),
        doctorCount: _int(json['doctor_count']),
      );
}

/// One option in the "Booking for…" selector (D7-08, `…0122`).
///
/// [patientId] is what `api_book_appointment` receives as `p_patient_id`. For a
/// dependent there is NO other client-reachable source for it — which is why
/// `api_list_booking_subjects` exists at all.
class BookingSubject {
  const BookingSubject({
    required this.patientId,
    required this.isSelf,
    this.label,
    this.relationship,
  });

  final String patientId;
  final bool isSelf;

  /// The person's display name. NULL when the patient record carries no name at
  /// all — the selector then falls back to the [relationship] word rather than
  /// inventing one (ENGINEERING.md §2.1).
  final String? label;

  /// `child` / `spouse` / `other` … — null for the caller themselves.
  final String? relationship;

  factory BookingSubject.fromJson(Map<String, dynamic> json) => BookingSubject(
        patientId: json['patient_id'] as String? ?? '',
        isSelf: json['is_self'] == true,
        label: _text(json['label']),
        relationship: _text(json['relationship']),
      );

  static List<BookingSubject> listFrom(Object? payload) {
    if (payload is! List) return const [];
    return payload
        .whereType<Map>()
        .map((row) => BookingSubject.fromJson(row.cast<String, dynamic>()))
        .where((s) => s.patientId.isNotEmpty)
        .toList(growable: false);
  }
}

/// WHO and WHERE for one appointment — DF-111's payload (`…0122`).
class AppointmentLabel {
  const AppointmentLabel({
    this.practitionerLabel,
    this.practitionerSpecialty,
    this.facilityLabel,
    this.facilityType,
  });

  final String? practitionerLabel;
  final String? practitionerSpecialty;
  final String? facilityLabel;
  final String? facilityType;

  /// True when this carries nothing worth rendering — a row whose practitioner
  /// has no directory name AND whose facility has none either. The screens then
  /// render the row exactly as 07-11 shipped it (time · status · purpose), which
  /// is still true, rather than a header made of separators.
  bool get isEmpty =>
      (practitionerLabel == null || practitionerLabel!.isEmpty) &&
      (facilityLabel == null || facilityLabel!.isEmpty);

  factory AppointmentLabel.fromJson(Map<String, dynamic> json) =>
      AppointmentLabel(
        practitionerLabel: _text(json['practitioner_label']),
        practitionerSpecialty: _text(json['practitioner_specialty']),
        facilityLabel: _text(json['facility_label']),
        facilityType: _text(json['facility_type']),
      );

  /// Parses the id-keyed map `api_get_appointment_labels` returns.
  ///
  /// An id the caller may not see is ABSENT from the map by design (no existence
  /// oracle), so a missing key is a normal outcome, not an error.
  static Map<String, AppointmentLabel> mapFrom(Object? payload) {
    if (payload is! Map) return const {};
    final out = <String, AppointmentLabel>{};
    payload.forEach((key, value) {
      if (key is String && value is Map) {
        out[key] = AppointmentLabel.fromJson(value.cast<String, dynamic>());
      }
    });
    return out;
  }
}

String? _text(dynamic v) {
  if (v is! String) return null;
  final trimmed = v.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : 0);
