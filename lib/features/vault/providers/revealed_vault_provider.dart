import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'revealed_vault_provider.g.dart';

/// The set of Vault `resource_id`s the patient has explicitly REVEALED this app
/// session (founder per-item model, 2026-07-10). A vaulted timeline row is a
/// masked "Protected record" placeholder UNLESS its id is in this set — so
/// unlocking ONE item reveals only THAT item (it resolves to a normal card + a
/// "Vault item" tag), while every OTHER vaulted item stays masked and needs its
/// OWN PIN to reveal. Cleared by "Lock vault", by the per-record lock, on the
/// 5-minute auto-relock timer, and reset on app restart (keepAlive, never
/// persisted).
///
/// This is a UI reveal-state layer ON TOP OF the server grant — NOT a security
/// boundary. The real boundary is the RLS deny on the 7 vaulted tables (…0055);
/// this only decides which of the owner's OWN records the owner has chosen to
/// show un-masked right now. A row only ever renders un-masked when it is BOTH in
/// this set AND the server actually returned its real content (`is_vaulted=false`,
/// i.e. a live grant), so a stale entry after the grant expires safely re-masks.
///
/// Auto-relock (founder 2026-07-10): the server grant lasts 5 minutes and is
/// refreshed on every unlock, so [reveal] (re)starts a single 5-minute timer that
/// [clear]s the whole set when it fires — every revealed row re-masks together,
/// matching the grant's own expiry. Manual "Lock vault" / per-record lock clear it
/// sooner; the timer is cancelled on dispose so no work leaks.
@Riverpod(keepAlive: true)
class RevealedVault extends _$RevealedVault {
  Timer? _relockTimer;

  /// How long a reveal survives before the auto-relock fires — mirrors the server
  /// grant window (`interval '5 minutes'` in api_vault_unlock, …0056).
  static const Duration relockAfter = Duration(minutes: 5);

  @override
  Set<String> build() {
    ref.onDispose(() => _relockTimer?.cancel());
    return const {};
  }

  /// Marks [resourceId] as revealed (shown un-masked in the timeline) and
  /// (re)starts the 5-minute auto-relock timer.
  void reveal(String resourceId) {
    if (!state.contains(resourceId)) {
      state = {...state, resourceId};
    }
    _relockTimer?.cancel();
    _relockTimer = Timer(relockAfter, clear);
  }

  /// Un-reveals [resourceId] — the per-record lock, or after it is removed from
  /// the Vault. Stops the timer once nothing is revealed.
  void unreveal(String resourceId) {
    if (state.contains(resourceId)) {
      state = {...state}..remove(resourceId);
    }
    if (state.isEmpty) _relockTimer?.cancel();
  }

  /// Re-masks EVERY vaulted row at once ("Lock vault", or the auto-relock timer).
  void clear() {
    _relockTimer?.cancel();
    if (state.isNotEmpty) state = const {};
  }
}
