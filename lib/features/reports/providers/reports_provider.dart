import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/reports_repository.dart';
import '../domain/report_attachment.dart';

part 'reports_provider.g.dart';

/// The injectable [ReportsRepository] (PAT-04). keepAlive — mirrors
/// [trendsRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ReportsRepository reportsRepository(Ref ref) =>
    ReportsRepository(ref.watch(supabaseClientProvider));

/// The immutable state of the Reports surface (UI-SPEC §3): the current list of
/// the caller's report-file metadata rows. Loading/empty/error are represented by
/// the enclosing `AsyncValue` (the notifier's `build` throws on failure, so the
/// screen renders its error/empty/loading states from the async status + the
/// list emptiness — mirrors the trends surface).
class ReportsState {
  const ReportsState({this.items = const []});

  final List<ReportAttachment> items;

  bool get isEmpty => items.isEmpty;

  ReportsState copyWith({List<ReportAttachment>? items}) =>
      ReportsState(items: items ?? this.items);
}

/// Drives the Reports surface (UI-SPEC §3, PAT-04): loads the caller's OWN
/// report-file metadata via [ReportsRepository]. The list is a READ-ONLY
/// projection — there is no write path here (upload is Phase 4). The open /
/// download-for-offline / PDF-export ACTIONS are stateless one-shots invoked
/// directly on the repository from the screen (each returns its own result / may
/// throw a [ReportsException]), so they are not folded into this state.
@riverpod
class ReportsNotifier extends _$ReportsNotifier {
  @override
  Future<ReportsState> build() async {
    final items = await ref.watch(reportsRepositoryProvider).loadReports(
          // The initial load surfaces the generic list-load error copy on
          // failure (the screen maps the AsyncError to it); the string is
          // supplied by the screen via [reload] for a user-triggered retry.
          errorMessage: _fallbackLoadError,
        );
    return ReportsState(items: items);
  }

  /// Re-loads the list (pull-to-refresh / Retry). [errorMessage] is the localized
  /// list-load error surfaced if the reload fails.
  Future<void> reload({required String errorMessage}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final items = await ref
          .read(reportsRepositoryProvider)
          .loadReports(errorMessage: errorMessage);
      return ReportsState(items: items);
    });
  }

  /// A non-localized fallback used only by the initial [build] (the screen
  /// re-drives with the localized string on retry). Kept internal so no English
  /// leaks to the UI — the screen renders its own localized error copy off the
  /// AsyncError, not this message.
  static const String _fallbackLoadError = 'reports_load_failed';
}
