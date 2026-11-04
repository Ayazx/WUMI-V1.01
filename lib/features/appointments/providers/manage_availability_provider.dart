import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/availability_repository.dart';
import '../domain/availability_template.dart';
import 'appointment_today_provider.dart';

part 'manage_availability_provider.g.dart';

/// WHOSE availability the editor is pointed at, and at which facility.
///
/// The route carries the practitioner id; the ORGANIZATION comes from the
/// acting user's own [scheduleContextProvider], which is the same
/// "which clinic am I at" answer the worklist and the schedule tab already use
/// (`…0064:102-106`, mirrored rather than re-invented). A second definition of
/// the acting facility is exactly the duplication ENGINEERING.md §2 principle 8
/// forbids.
class AvailabilityEditorTarget {
  const AvailabilityEditorTarget({
    required this.practitionerId,
    required this.organizationId,
  });

  final String practitionerId;
  final String organizationId;

  @override
  bool operator ==(Object other) =>
      other is AvailabilityEditorTarget &&
      other.practitionerId == practitionerId &&
      other.organizationId == organizationId;

  @override
  int get hashCode => Object.hash(practitionerId, organizationId);
}

/// The route's `:practitionerId` sentinel meaning "whoever the provider
/// surfaces are currently pointed at".
///
/// A doctor's own practitioner row for themselves; for a nurse / receptionist,
/// the doctor they picked on the Schedule tab. It resolves through
/// [scheduleTargetProvider], so the editor and the schedule can never disagree
/// about whose calendar is on screen — the same reason
/// `RouteNames.clinicianEncounterNew` exists as a path sentinel rather than as a
/// second route.
const String kAvailabilitySelfSentinel = 'me';

/// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
/// null when it cannot be resolved.
///
/// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
/// or a user with no facility membership. The screen renders the honest
/// "nothing to edit" state for it rather than an error.
@riverpod
Future<AvailabilityEditorTarget?> availabilityEditorTarget(
  Ref ref,
  String routePractitionerId,
) async {
  final context = await ref.watch(scheduleContextProvider.future);
  final organizationId = context.organizationId;
  if (organizationId == null) return null;

  if (routePractitionerId.isEmpty ||
      routePractitionerId == kAvailabilitySelfSentinel) {
    final target = await ref.watch(scheduleTargetProvider.future);
    if (target == null) return null;
    return AvailabilityEditorTarget(
      practitionerId: target.practitionerId,
      organizationId: target.organizationId,
    );
  }

  return AvailabilityEditorTarget(
    practitionerId: routePractitionerId,
    organizationId: organizationId,
  );
}

/// The editor's server snapshot (`api_get_availability_editor`, `…0124`).
///
/// **autoDispose**, unlike the booking repository it sits beside: it holds a
/// practitioner's configuration and a per-day count of their patients'
/// appointments, so it must not outlive the screen or survive a sign-out. Every
/// WRITE goes through the keepAlive [availabilityRepositoryProvider] directly
/// (M-012) — never through a method on this notifier — because the delegate
/// sheet and the override sheet are transient widgets whose `Ref` would already
/// be disposed when the RPC settled.
@riverpod
Future<AvailabilityEditorSnapshot?> availabilityEditor(
  Ref ref,
  AvailabilityEditorTarget? target,
) async {
  if (target == null) return null;
  return ref.watch(availabilityRepositoryProvider).editorSnapshot(
        practitionerId: target.practitionerId,
        organizationId: target.organizationId,
      );
}

/// The "Add someone" staff search, debounced by the caller.
///
/// autoDispose and family-keyed on the committed query, so a closed sheet stops
/// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
/// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
/// would exhaust it in about a minute, which is why the sheet commits the query
/// on a debounce rather than on every character.
@riverpod
Future<List<DelegateCandidate>> delegateCandidates(Ref ref, String query) async {
  if (query.trim().length < 3) return const [];
  return ref.watch(availabilityRepositoryProvider).searchStaff(query: query.trim());
}

// A failed-read predicate is deliberately NOT declared here. 07-11 measured how
// Riverpod 3 parks a failure (in `AsyncLoading(error:, retrying)`, never in
// `AsyncError`) and published `asyncReadFailed` in
// `patient_appointments_provider.dart`; the whole feature reads it from there.
// A second predicate answering the same question is how two screens end up
// disagreeing about whether a read failed.
