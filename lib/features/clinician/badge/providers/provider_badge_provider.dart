import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../data/provider_badge_repository.dart';
import '../domain/provider_badge.dart';

part 'provider_badge_provider.g.dart';

/// The injectable [ProviderBadgeRepository] (DF-45). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.
@Riverpod(keepAlive: true)
ProviderBadgeRepository providerBadgeRepository(Ref ref) =>
    ProviderBadgeRepository(ref.watch(supabaseClientProvider));

/// The provider-side badge screen state (UI-SPEC §4). [badge] is the loaded
/// badge; [saving] pulses true during a rotation; [actionError] carries a
/// localized rotate/rate-limit failure (inline — the LOAD error renders via the
/// notifier's `AsyncError`, like the health-card screen).
class ProviderBadgeState {
  const ProviderBadgeState({
    this.badge,
    this.saving = false,
    this.actionError,
  });

  final ProviderBadge? badge;
  final bool saving;
  final String? actionError;

  ProviderBadgeState copyWith({
    ProviderBadge? badge,
    bool? saving,
    String? actionError,
    bool clearActionError = false,
  }) {
    return ProviderBadgeState(
      badge: badge ?? this.badge,
      saving: saving ?? this.saving,
      actionError: clearActionError ? null : (actionError ?? this.actionError),
    );
  }
}

/// Drives the provider's own badge (UI-SPEC §4, DF-45): `build()` issues/loads
/// the badge via `api_get_my_provider_badge`; [regenerate] rotates the token via
/// `api_regenerate_provider_badge_token` (the OLD token stops resolving) and
/// swaps the new one in. A rate-limited rotation surfaces the distinct cooldown
/// message without touching the current token.
@riverpod
class ProviderBadgeNotifier extends _$ProviderBadgeNotifier {
  @override
  Future<ProviderBadgeState> build() async {
    final badge = await ref.watch(providerBadgeRepositoryProvider).getMyBadge();
    return ProviderBadgeState(badge: badge);
  }

  /// Rotates the caller's badge token. On success the state's token becomes the
  /// rotated value; on a `rate_limited` RAISE, [rateLimitedMessage] lands in
  /// [ProviderBadgeState.actionError] and the current token is unchanged.
  Future<void> regenerate({
    required String errorMessage,
    String? rateLimitedMessage,
  }) async {
    final current = state.value;
    if (current == null) return;

    state = AsyncData(current.copyWith(saving: true, clearActionError: true));
    try {
      final newToken =
          await ref.read(providerBadgeRepositoryProvider).regenerateBadge(
                errorMessage: errorMessage,
                rateLimitedMessage: rateLimitedMessage,
              );
      if (!ref.mounted) return;
      final rotated = current.badge?.copyWith(badgeToken: newToken);
      state = AsyncData(current.copyWith(badge: rotated, saving: false));
    } on ProviderBadgeException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(saving: false, actionError: e.message));
    }
  }
}

/// The patient-side scan surface's discrete states (UI-SPEC §4).
enum ScanBadgeStatus { idle, resolving, found, notFound, error }

/// The immutable state of the scan-provider-badge surface. [grantee] is the
/// resolved provider when [status] is `found` — its `granteeUserId` threads into
/// the STANDARD `api_grant_consent` (no forked grant path).
class ScanBadgeState {
  const ScanBadgeState({
    this.status = ScanBadgeStatus.idle,
    this.grantee,
    this.errorMessage,
  });

  final ScanBadgeStatus status;
  final ProviderBadgeGrantee? grantee;
  final String? errorMessage;
}

/// Drives the patient-side scan-provider-badge surface (UI-SPEC §4, DF-45):
/// [resolve] resolves a scanned badge token via `api_resolve_provider_badge` and
/// routes found → `found` (holding the grantee the grant confirm consumes), a
/// miss → `notFound`, a failure → `error`. Online-only (the DB is the boundary).
@riverpod
class ProviderBadgeScanNotifier extends _$ProviderBadgeScanNotifier {
  @override
  ScanBadgeState build() => const ScanBadgeState();

  Future<void> resolve(String token, {required String errorMessage}) async {
    state = const ScanBadgeState(status: ScanBadgeStatus.resolving);
    try {
      final grantee = await ref
          .read(providerBadgeRepositoryProvider)
          .resolveBadge(token, errorMessage: errorMessage);
      if (!ref.mounted) return;
      state = grantee.found
          ? ScanBadgeState(status: ScanBadgeStatus.found, grantee: grantee)
          : const ScanBadgeState(status: ScanBadgeStatus.notFound);
    } on ProviderBadgeException catch (e) {
      if (!ref.mounted) return;
      state = ScanBadgeState(status: ScanBadgeStatus.error, errorMessage: e.message);
    }
  }

  /// Resets to idle (e.g. re-arming the scanner after a cancelled confirm).
  void reset() => state = const ScanBadgeState();
}
