import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/access_history_repository.dart';
import '../domain/access_receipt.dart';

part 'access_history_provider.g.dart';

/// The injectable [AccessHistoryRepository] (CONSENT-04). keepAlive — mirrors
/// [reportsRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
AccessHistoryRepository accessHistoryRepository(Ref ref) =>
    AccessHistoryRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the access-history list (UI-SPEC §8).
///
/// [receipts] is the accumulated (paginated) reverse-chron feed for the active
/// [filter]; [hasMore] is true while the last page came back full (so a
/// load-more is worthwhile); [loadingMore] pulses true while the next page is in
/// flight; [actionError] carries a localized load-more failure (the existing
/// list stays visible).
class AccessHistoryState {
  const AccessHistoryState({
    this.receipts = const [],
    this.filter = AccessFilter.all,
    this.hasMore = false,
    this.loadingMore = false,
    this.actionError,
  });

  final List<AccessReceipt> receipts;
  final AccessFilter filter;
  final bool hasMore;
  final bool loadingMore;
  final String? actionError;

  AccessHistoryState copyWith({
    List<AccessReceipt>? receipts,
    AccessFilter? filter,
    bool? hasMore,
    bool? loadingMore,
    String? actionError,
    bool clearActionError = false,
  }) {
    return AccessHistoryState(
      receipts: receipts ?? this.receipts,
      filter: filter ?? this.filter,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? false,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
    );
  }
}

/// Drives the access-history surface (UI-SPEC §8, CONSENT-04): loads the first
/// page of the caller's receipts via [AccessHistoryRepository], and exposes
/// [setFilter] (re-query from offset 0 for the new category) and [loadMore]
/// (append the next page). A READ-ONLY projection — there is no write path here.
@riverpod
class AccessHistoryNotifier extends _$AccessHistoryNotifier {
  @override
  Future<AccessHistoryState> build() async {
    // Pass every named argument explicitly (filter/limit/offset at defaults)
    // so the call shape is IDENTICAL to the re-query/load-more paths below — a
    // single mock stub with `any(named:)` matchers then covers all three.
    final page = await ref.watch(accessHistoryRepositoryProvider).loadHistory(
          errorMessage: null,
          filter: AccessFilter.all,
          limit: AccessHistoryRepository.pageSize,
          offset: 0,
        );
    return AccessHistoryState(
      receipts: page,
      filter: AccessFilter.all,
      hasMore: page.length >= AccessHistoryRepository.pageSize,
    );
  }

  /// Switches the active category [filter] and re-queries from offset 0 (a new
  /// filter is a fresh feed, not an append). [errorMessage] is the localized
  /// string surfaced if the re-query fails (the current list is preserved).
  Future<void> setFilter(
    AccessFilter filter, {
    required String errorMessage,
  }) async {
    final current = state.value;
    if (current == null || current.filter == filter) return;

    // Show the filter as selected immediately (reloading pulse via loadingMore),
    // keeping the current rows visible so the screen never blanks on a switch.
    state = AsyncData(
      current.copyWith(filter: filter, loadingMore: true, clearActionError: true),
    );
    try {
      final page = await ref.read(accessHistoryRepositoryProvider).loadHistory(
            errorMessage: errorMessage,
            filter: filter,
            limit: AccessHistoryRepository.pageSize,
            offset: 0,
          );
      if (!ref.mounted) return;
      state = AsyncData(AccessHistoryState(
        receipts: page,
        filter: filter,
        hasMore: page.length >= AccessHistoryRepository.pageSize,
      ));
    } on AccessHistoryException catch (e) {
      if (!ref.mounted) return;
      // Preserve the previously-loaded rows for the OLD filter is misleading, so
      // reset to the new (empty) filter view with the error — the list shows the
      // error state under the (now-selected) filter.
      state = AsyncData(current.copyWith(filter: filter, actionError: e.message));
    }
  }

  /// Appends the next page for the active filter (load-more / infinite scroll).
  /// A no-op when there is nothing more or a page is already loading.
  Future<void> loadMore({required String errorMessage}) async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;

    state = AsyncData(current.copyWith(loadingMore: true, clearActionError: true));
    try {
      final page = await ref.read(accessHistoryRepositoryProvider).loadHistory(
            errorMessage: errorMessage,
            filter: current.filter,
            limit: AccessHistoryRepository.pageSize,
            offset: current.receipts.length,
          );
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(
        receipts: [...current.receipts, ...page],
        hasMore: page.length >= AccessHistoryRepository.pageSize,
      ));
    } on AccessHistoryException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(actionError: e.message));
    }
  }
}
