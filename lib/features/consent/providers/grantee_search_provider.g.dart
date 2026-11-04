// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'grantee_search_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Drives the grantee-directory search the Plan-11 grant sheet's TARGET step
/// consumes (Plan 10 Task 1 — the SC3/CR-02 gap closure): a simple
/// AsyncNotifier over the current `List<GranteeSearchResult>` from
/// `api_search_consent_grantees` via [ConsentRepository.searchGrantees].
///
/// Deliberately DETERMINISTIC for tests: the ~350 ms debounce and the 3-char
/// minimum live in the Plan-11 sheet widget, not here — every [search] call
/// maps 1:1 to one RPC call (the server independently enforces min-length +
/// the 120/rolling-hour rate limit, T-02-60/63).

@ProviderFor(GranteeSearchNotifier)
final granteeSearchProvider = GranteeSearchNotifierProvider._();

/// Drives the grantee-directory search the Plan-11 grant sheet's TARGET step
/// consumes (Plan 10 Task 1 — the SC3/CR-02 gap closure): a simple
/// AsyncNotifier over the current `List<GranteeSearchResult>` from
/// `api_search_consent_grantees` via [ConsentRepository.searchGrantees].
///
/// Deliberately DETERMINISTIC for tests: the ~350 ms debounce and the 3-char
/// minimum live in the Plan-11 sheet widget, not here — every [search] call
/// maps 1:1 to one RPC call (the server independently enforces min-length +
/// the 120/rolling-hour rate limit, T-02-60/63).
final class GranteeSearchNotifierProvider
    extends
        $AsyncNotifierProvider<
          GranteeSearchNotifier,
          List<GranteeSearchResult>
        > {
  /// Drives the grantee-directory search the Plan-11 grant sheet's TARGET step
  /// consumes (Plan 10 Task 1 — the SC3/CR-02 gap closure): a simple
  /// AsyncNotifier over the current `List<GranteeSearchResult>` from
  /// `api_search_consent_grantees` via [ConsentRepository.searchGrantees].
  ///
  /// Deliberately DETERMINISTIC for tests: the ~350 ms debounce and the 3-char
  /// minimum live in the Plan-11 sheet widget, not here — every [search] call
  /// maps 1:1 to one RPC call (the server independently enforces min-length +
  /// the 120/rolling-hour rate limit, T-02-60/63).
  GranteeSearchNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'granteeSearchProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$granteeSearchNotifierHash();

  @$internal
  @override
  GranteeSearchNotifier create() => GranteeSearchNotifier();
}

String _$granteeSearchNotifierHash() =>
    r'4efc1172682be584578199d865e65e18b065edee';

/// Drives the grantee-directory search the Plan-11 grant sheet's TARGET step
/// consumes (Plan 10 Task 1 — the SC3/CR-02 gap closure): a simple
/// AsyncNotifier over the current `List<GranteeSearchResult>` from
/// `api_search_consent_grantees` via [ConsentRepository.searchGrantees].
///
/// Deliberately DETERMINISTIC for tests: the ~350 ms debounce and the 3-char
/// minimum live in the Plan-11 sheet widget, not here — every [search] call
/// maps 1:1 to one RPC call (the server independently enforces min-length +
/// the 120/rolling-hour rate limit, T-02-60/63).

abstract class _$GranteeSearchNotifier
    extends $AsyncNotifier<List<GranteeSearchResult>> {
  FutureOr<List<GranteeSearchResult>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<
              AsyncValue<List<GranteeSearchResult>>,
              List<GranteeSearchResult>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<List<GranteeSearchResult>>,
                List<GranteeSearchResult>
              >,
              AsyncValue<List<GranteeSearchResult>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
