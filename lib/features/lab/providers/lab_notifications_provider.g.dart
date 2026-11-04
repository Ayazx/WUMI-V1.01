// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lab_notifications_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The unread notification COUNT for the signed-in recipient (LAB-04 / the Phase-10
/// NOTIF-01 seed). Reads `api_list_my_notifications` (…0077 — recipient-only RLS,
/// so a recipient only ever counts their OWN rows) and counts rows with
/// `read_at IS NULL`.
///
/// **COSMETIC ONLY this phase** — it drives the lab-home header bell's unread dot.
/// There is deliberately NO notification-list screen and NO route for one: Phase 10
/// (NOTIF-01) builds the notification center on this exact schema. A failed read
/// NEVER surfaces an error (the bell is decorative) — it shows no dot.

@ProviderFor(labUnreadNotificationCount)
final labUnreadNotificationCountProvider =
    LabUnreadNotificationCountProvider._();

/// The unread notification COUNT for the signed-in recipient (LAB-04 / the Phase-10
/// NOTIF-01 seed). Reads `api_list_my_notifications` (…0077 — recipient-only RLS,
/// so a recipient only ever counts their OWN rows) and counts rows with
/// `read_at IS NULL`.
///
/// **COSMETIC ONLY this phase** — it drives the lab-home header bell's unread dot.
/// There is deliberately NO notification-list screen and NO route for one: Phase 10
/// (NOTIF-01) builds the notification center on this exact schema. A failed read
/// NEVER surfaces an error (the bell is decorative) — it shows no dot.

final class LabUnreadNotificationCountProvider
    extends $FunctionalProvider<AsyncValue<int>, int, FutureOr<int>>
    with $FutureModifier<int>, $FutureProvider<int> {
  /// The unread notification COUNT for the signed-in recipient (LAB-04 / the Phase-10
  /// NOTIF-01 seed). Reads `api_list_my_notifications` (…0077 — recipient-only RLS,
  /// so a recipient only ever counts their OWN rows) and counts rows with
  /// `read_at IS NULL`.
  ///
  /// **COSMETIC ONLY this phase** — it drives the lab-home header bell's unread dot.
  /// There is deliberately NO notification-list screen and NO route for one: Phase 10
  /// (NOTIF-01) builds the notification center on this exact schema. A failed read
  /// NEVER surfaces an error (the bell is decorative) — it shows no dot.
  LabUnreadNotificationCountProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labUnreadNotificationCountProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labUnreadNotificationCountHash();

  @$internal
  @override
  $FutureProviderElement<int> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<int> create(Ref ref) {
    return labUnreadNotificationCount(ref);
  }
}

String _$labUnreadNotificationCountHash() =>
    r'26c26ba176860cc3624e83754be984b63ccceca2';
