import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/consent_repository.dart';
import '../domain/consent_grant.dart';
import '../domain/grantee_search_result.dart';
import 'consent_list_provider.dart';

part 'grantee_search_provider.g.dart';

/// Drives the grantee-directory search the Plan-11 grant sheet's TARGET step
/// consumes (Plan 10 Task 1 — the SC3/CR-02 gap closure): a simple
/// AsyncNotifier over the current `List<GranteeSearchResult>` from
/// `api_search_consent_grantees` via [ConsentRepository.searchGrantees].
///
/// Deliberately DETERMINISTIC for tests: the ~350 ms debounce and the 3-char
/// minimum live in the Plan-11 sheet widget, not here — every [search] call
/// maps 1:1 to one RPC call (the server independently enforces min-length +
/// the 120/rolling-hour rate limit, T-02-60/63).
@riverpod
class GranteeSearchNotifier extends _$GranteeSearchNotifier {
  @override
  Future<List<GranteeSearchResult>> build() async => const [];

  /// Runs one directory search: sets [AsyncLoading], calls the repository,
  /// and lands the results (or the typed [ConsentException] failure) in
  /// state. [type] null searches providers AND facilities; an empty [query]
  /// with [ConsentGranteeType.facility] is the legitimate facility browse.
  /// [rateLimitedMessage] is the distinct calm cooldown copy for the server's
  /// `rate_limited` signal (locked Variant A P2 states, Plan 11).
  Future<void> search({
    required String query,
    ConsentGranteeType? type,
    required String errorMessage,
    String? rateLimitedMessage,
  }) async {
    state = const AsyncLoading();
    try {
      final results = await ref.read(consentRepositoryProvider).searchGrantees(
            query: query,
            type: type,
            errorMessage: errorMessage,
            rateLimitedMessage: rateLimitedMessage,
          );
      if (!ref.mounted) return;
      state = AsyncData(results);
    } on ConsentException catch (e, st) {
      if (!ref.mounted) return;
      state = AsyncError(e, st);
    }
  }

  /// Clears the current results (e.g. when the sheet's target step resets or
  /// the query falls back under the client-side minimum).
  void clear() {
    state = const AsyncData(<GranteeSearchResult>[]);
  }
}
