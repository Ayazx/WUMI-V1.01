import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/care_thread_repository.dart';
import '../domain/care_thread.dart';

part 'care_thread_provider.g.dart';

/// The injectable [CareThreadRepository] (D4-35/36). keepAlive — mirrors
/// [clinicianRecordRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
CareThreadRepository careThreadRepository(Ref ref) =>
    CareThreadRepository(ref.watch(supabaseClientProvider));

/// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
/// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
/// carrying [CareThreadException] which the screen renders as the specific error +
/// Retry.
@riverpod
class CareThreadNotifier extends _$CareThreadNotifier {
  @override
  Future<CareThread> build(String encounterId) {
    return ref.watch(careThreadRepositoryProvider).loadThread(encounterId);
  }

  /// Retry / reload after an action (Name-this-episode, Book-follow-up) — re-runs
  /// [build] so a newly-formed link appears in the spine.
  void refresh() => ref.invalidateSelf();
}
