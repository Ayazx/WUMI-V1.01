// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'revealed_vault_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(RevealedVault)
final revealedVaultProvider = RevealedVaultProvider._();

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
final class RevealedVaultProvider
    extends $NotifierProvider<RevealedVault, Set<String>> {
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
  RevealedVaultProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'revealedVaultProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$revealedVaultHash();

  @$internal
  @override
  RevealedVault create() => RevealedVault();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$revealedVaultHash() => r'43c5ee3c1dcfbe114f41471c97beb59ac3908718';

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

abstract class _$RevealedVault extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
