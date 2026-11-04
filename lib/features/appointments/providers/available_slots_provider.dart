import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/availability_repository.dart';
import '../domain/free_slot.dart';
import '../domain/provider_search.dart';

part 'available_slots_provider.g.dart';

/// One committed discovery query — the family key for [providerSearch].
///
/// A value class rather than four positional family arguments so equality is
/// explicit: Riverpod caches per key, and `api_search_providers` is rate-limited
/// at 120 calls per rolling hour with the budget charged BEFORE any matching work
/// (`…0118:968`). A key that compared by identity would re-fire the RPC on every
/// rebuild and burn the patient's hour in seconds.
///
/// ⚠ The screen DEBOUNCES before constructing one of these. This type is the
/// COMMITTED query, never the in-progress text field value — that distinction is
/// what keeps a type-ahead from becoming a rate-limit incident.
class ProviderSearchQuery {
  const ProviderSearchQuery({
    required this.mode,
    this.query = '',
    this.specialtyCode,
    this.organizationId,
  });

  final ProviderSearchMode mode;

  /// What the patient typed, already trimmed. Empty is LEGITIMATE for specialty
  /// and facility browsing (a published catalogue and a clinic directory);
  /// `…0118` applies its 3-character minimum to a NAME search only.
  final String query;

  /// Narrows provider mode to one specialty — the "tap Pediatrics → list its
  /// doctors" step.
  final String? specialtyCode;

  /// Narrows to one facility — the "tap a clinic → list its doctors" step.
  final String? organizationId;

  ProviderSearchQuery copyWith({
    ProviderSearchMode? mode,
    String? query,
    String? specialtyCode,
    String? organizationId,
    bool clearSpecialty = false,
    bool clearOrganization = false,
  }) =>
      ProviderSearchQuery(
        mode: mode ?? this.mode,
        query: query ?? this.query,
        specialtyCode: clearSpecialty ? null : (specialtyCode ?? this.specialtyCode),
        organizationId:
            clearOrganization ? null : (organizationId ?? this.organizationId),
      );

  @override
  bool operator ==(Object other) =>
      other is ProviderSearchQuery &&
      other.mode == mode &&
      other.query == query &&
      other.specialtyCode == specialtyCode &&
      other.organizationId == organizationId;

  @override
  int get hashCode => Object.hash(mode, query, specialtyCode, organizationId);
}

/// The date-strip horizon key — one practitioner at one facility.
class SlotHorizonQuery {
  const SlotHorizonQuery({
    required this.practitionerId,
    required this.organizationId,
  });

  final String practitionerId;
  final String organizationId;

  @override
  bool operator ==(Object other) =>
      other is SlotHorizonQuery &&
      other.practitionerId == practitionerId &&
      other.organizationId == organizationId;

  @override
  int get hashCode => Object.hash(practitionerId, organizationId);
}

/// Step-1 discovery results for a COMMITTED query (UI-SPEC surface 3).
@riverpod
Future<List<ProviderSearchResult>> providerSearch(
  Ref ref,
  ProviderSearchQuery query,
) =>
    ref.watch(availabilityRepositoryProvider).search(
          mode: query.mode,
          query: query.query,
          specialtyCode: query.specialtyCode,
          organizationId: query.organizationId,
        );

/// The whole 14-day free-times horizon for one provider at one facility.
///
/// ONE provider for the strip AND the day's list, deliberately: they are two
/// views of the same read, and splitting them would let the strip claim a day has
/// times while the list below it shows none.
@riverpod
Future<List<DaySlots>> slotHorizon(Ref ref, SlotHorizonQuery query) =>
    ref.watch(availabilityRepositoryProvider).horizon(
          practitionerId: query.practitionerId,
          organizationId: query.organizationId,
        );

/// The "Booking for…" options (D7-08).
///
/// autoDispose: the dependent list is PHI-adjacent (it names a real person), so
/// it must not outlive the flow that needed it and leak across a sign-out.
@riverpod
Future<List<BookingSubject>> bookingSubjects(Ref ref) =>
    ref.watch(availabilityRepositoryProvider).bookingSubjects();
