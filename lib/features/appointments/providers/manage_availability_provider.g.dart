// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'manage_availability_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
/// null when it cannot be resolved.
///
/// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
/// or a user with no facility membership. The screen renders the honest
/// "nothing to edit" state for it rather than an error.

@ProviderFor(availabilityEditorTarget)
final availabilityEditorTargetProvider = AvailabilityEditorTargetFamily._();

/// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
/// null when it cannot be resolved.
///
/// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
/// or a user with no facility membership. The screen renders the honest
/// "nothing to edit" state for it rather than an error.

final class AvailabilityEditorTargetProvider
    extends
        $FunctionalProvider<
          AsyncValue<AvailabilityEditorTarget?>,
          AvailabilityEditorTarget?,
          FutureOr<AvailabilityEditorTarget?>
        >
    with
        $FutureModifier<AvailabilityEditorTarget?>,
        $FutureProvider<AvailabilityEditorTarget?> {
  /// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
  /// null when it cannot be resolved.
  ///
  /// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
  /// or a user with no facility membership. The screen renders the honest
  /// "nothing to edit" state for it rather than an error.
  AvailabilityEditorTargetProvider._({
    required AvailabilityEditorTargetFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'availabilityEditorTargetProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$availabilityEditorTargetHash();

  @override
  String toString() {
    return r'availabilityEditorTargetProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<AvailabilityEditorTarget?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AvailabilityEditorTarget?> create(Ref ref) {
    final argument = this.argument as String;
    return availabilityEditorTarget(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AvailabilityEditorTargetProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$availabilityEditorTargetHash() =>
    r'43b6c4d662681d856b5be3c80caf9b5cc1d87f16';

/// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
/// null when it cannot be resolved.
///
/// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
/// or a user with no facility membership. The screen renders the honest
/// "nothing to edit" state for it rather than an error.

final class AvailabilityEditorTargetFamily extends $Family
    with
        $FunctionalFamilyOverride<FutureOr<AvailabilityEditorTarget?>, String> {
  AvailabilityEditorTargetFamily._()
    : super(
        retry: null,
        name: r'availabilityEditorTargetProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resolves the route argument to a concrete `(practitioner, facility)` pair, or
  /// null when it cannot be resolved.
  ///
  /// Null is a real state, not a failure: a nurse who has not picked a doctor yet,
  /// or a user with no facility membership. The screen renders the honest
  /// "nothing to edit" state for it rather than an error.

  AvailabilityEditorTargetProvider call(String routePractitionerId) =>
      AvailabilityEditorTargetProvider._(
        argument: routePractitionerId,
        from: this,
      );

  @override
  String toString() => r'availabilityEditorTargetProvider';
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

@ProviderFor(availabilityEditor)
final availabilityEditorProvider = AvailabilityEditorFamily._();

/// The editor's server snapshot (`api_get_availability_editor`, `…0124`).
///
/// **autoDispose**, unlike the booking repository it sits beside: it holds a
/// practitioner's configuration and a per-day count of their patients'
/// appointments, so it must not outlive the screen or survive a sign-out. Every
/// WRITE goes through the keepAlive [availabilityRepositoryProvider] directly
/// (M-012) — never through a method on this notifier — because the delegate
/// sheet and the override sheet are transient widgets whose `Ref` would already
/// be disposed when the RPC settled.

final class AvailabilityEditorProvider
    extends
        $FunctionalProvider<
          AsyncValue<AvailabilityEditorSnapshot?>,
          AvailabilityEditorSnapshot?,
          FutureOr<AvailabilityEditorSnapshot?>
        >
    with
        $FutureModifier<AvailabilityEditorSnapshot?>,
        $FutureProvider<AvailabilityEditorSnapshot?> {
  /// The editor's server snapshot (`api_get_availability_editor`, `…0124`).
  ///
  /// **autoDispose**, unlike the booking repository it sits beside: it holds a
  /// practitioner's configuration and a per-day count of their patients'
  /// appointments, so it must not outlive the screen or survive a sign-out. Every
  /// WRITE goes through the keepAlive [availabilityRepositoryProvider] directly
  /// (M-012) — never through a method on this notifier — because the delegate
  /// sheet and the override sheet are transient widgets whose `Ref` would already
  /// be disposed when the RPC settled.
  AvailabilityEditorProvider._({
    required AvailabilityEditorFamily super.from,
    required AvailabilityEditorTarget? super.argument,
  }) : super(
         retry: null,
         name: r'availabilityEditorProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$availabilityEditorHash();

  @override
  String toString() {
    return r'availabilityEditorProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<AvailabilityEditorSnapshot?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AvailabilityEditorSnapshot?> create(Ref ref) {
    final argument = this.argument as AvailabilityEditorTarget?;
    return availabilityEditor(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is AvailabilityEditorProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$availabilityEditorHash() =>
    r'4d5e210a606fab2448428d82d17f00a2169b53f2';

/// The editor's server snapshot (`api_get_availability_editor`, `…0124`).
///
/// **autoDispose**, unlike the booking repository it sits beside: it holds a
/// practitioner's configuration and a per-day count of their patients'
/// appointments, so it must not outlive the screen or survive a sign-out. Every
/// WRITE goes through the keepAlive [availabilityRepositoryProvider] directly
/// (M-012) — never through a method on this notifier — because the delegate
/// sheet and the override sheet are transient widgets whose `Ref` would already
/// be disposed when the RPC settled.

final class AvailabilityEditorFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<AvailabilityEditorSnapshot?>,
          AvailabilityEditorTarget?
        > {
  AvailabilityEditorFamily._()
    : super(
        retry: null,
        name: r'availabilityEditorProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The editor's server snapshot (`api_get_availability_editor`, `…0124`).
  ///
  /// **autoDispose**, unlike the booking repository it sits beside: it holds a
  /// practitioner's configuration and a per-day count of their patients'
  /// appointments, so it must not outlive the screen or survive a sign-out. Every
  /// WRITE goes through the keepAlive [availabilityRepositoryProvider] directly
  /// (M-012) — never through a method on this notifier — because the delegate
  /// sheet and the override sheet are transient widgets whose `Ref` would already
  /// be disposed when the RPC settled.

  AvailabilityEditorProvider call(AvailabilityEditorTarget? target) =>
      AvailabilityEditorProvider._(argument: target, from: this);

  @override
  String toString() => r'availabilityEditorProvider';
}

/// The "Add someone" staff search, debounced by the caller.
///
/// autoDispose and family-keyed on the committed query, so a closed sheet stops
/// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
/// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
/// would exhaust it in about a minute, which is why the sheet commits the query
/// on a debounce rather than on every character.

@ProviderFor(delegateCandidates)
final delegateCandidatesProvider = DelegateCandidatesFamily._();

/// The "Add someone" staff search, debounced by the caller.
///
/// autoDispose and family-keyed on the committed query, so a closed sheet stops
/// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
/// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
/// would exhaust it in about a minute, which is why the sheet commits the query
/// on a debounce rather than on every character.

final class DelegateCandidatesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<DelegateCandidate>>,
          List<DelegateCandidate>,
          FutureOr<List<DelegateCandidate>>
        >
    with
        $FutureModifier<List<DelegateCandidate>>,
        $FutureProvider<List<DelegateCandidate>> {
  /// The "Add someone" staff search, debounced by the caller.
  ///
  /// autoDispose and family-keyed on the committed query, so a closed sheet stops
  /// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
  /// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
  /// would exhaust it in about a minute, which is why the sheet commits the query
  /// on a debounce rather than on every character.
  DelegateCandidatesProvider._({
    required DelegateCandidatesFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'delegateCandidatesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$delegateCandidatesHash();

  @override
  String toString() {
    return r'delegateCandidatesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<DelegateCandidate>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<DelegateCandidate>> create(Ref ref) {
    final argument = this.argument as String;
    return delegateCandidates(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is DelegateCandidatesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$delegateCandidatesHash() =>
    r'de046f1d00fac85d86e00e401711f9386dfe5524';

/// The "Add someone" staff search, debounced by the caller.
///
/// autoDispose and family-keyed on the committed query, so a closed sheet stops
/// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
/// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
/// would exhaust it in about a minute, which is why the sheet commits the query
/// on a debounce rather than on every character.

final class DelegateCandidatesFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<DelegateCandidate>>, String> {
  DelegateCandidatesFamily._()
    : super(
        retry: null,
        name: r'delegateCandidatesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The "Add someone" staff search, debounced by the caller.
  ///
  /// autoDispose and family-keyed on the committed query, so a closed sheet stops
  /// holding results. ⚠ The underlying RPC is rate-limited at 120 calls per
  /// rolling hour and charges the budget BEFORE matching — a per-keystroke watch
  /// would exhaust it in about a minute, which is why the sheet commits the query
  /// on a debounce rather than on every character.

  DelegateCandidatesProvider call(String query) =>
      DelegateCandidatesProvider._(argument: query, from: this);

  @override
  String toString() => r'delegateCandidatesProvider';
}
