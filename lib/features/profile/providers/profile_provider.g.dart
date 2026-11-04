// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'profile_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ProfileRepository] (PAT-02 / D3-13). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.

@ProviderFor(profileRepository)
final profileRepositoryProvider = ProfileRepositoryProvider._();

/// The injectable [ProfileRepository] (PAT-02 / D3-13). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.

final class ProfileRepositoryProvider
    extends
        $FunctionalProvider<
          ProfileRepository,
          ProfileRepository,
          ProfileRepository
        >
    with $Provider<ProfileRepository> {
  /// The injectable [ProfileRepository] (PAT-02 / D3-13). keepAlive — mirrors
  /// [medicalInfoRepositoryProvider]'s convention.
  ProfileRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'profileRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$profileRepositoryHash();

  @$internal
  @override
  $ProviderElement<ProfileRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ProfileRepository create(Ref ref) {
    return profileRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProfileRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProfileRepository>(value),
    );
  }
}

String _$profileRepositoryHash() => r'ae38b14b12f65cba9317db127821ef29f957fd3f';

/// Drives the profile surface (UI-SPEC §5/§7, PAT-02): loads the caller's
/// profile via [ProfileRepository] and exposes [saveEmergencyContact] (the FREE
/// tier). The email/phone OTP change is driven from the change sheet directly
/// against the repository (a two-step verify), then a [refresh] reloads the hub.

@ProviderFor(ProfileNotifier)
final profileProvider = ProfileNotifierProvider._();

/// Drives the profile surface (UI-SPEC §5/§7, PAT-02): loads the caller's
/// profile via [ProfileRepository] and exposes [saveEmergencyContact] (the FREE
/// tier). The email/phone OTP change is driven from the change sheet directly
/// against the repository (a two-step verify), then a [refresh] reloads the hub.
final class ProfileNotifierProvider
    extends $AsyncNotifierProvider<ProfileNotifier, ProfileState> {
  /// Drives the profile surface (UI-SPEC §5/§7, PAT-02): loads the caller's
  /// profile via [ProfileRepository] and exposes [saveEmergencyContact] (the FREE
  /// tier). The email/phone OTP change is driven from the change sheet directly
  /// against the repository (a two-step verify), then a [refresh] reloads the hub.
  ProfileNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'profileProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$profileNotifierHash();

  @$internal
  @override
  ProfileNotifier create() => ProfileNotifier();
}

String _$profileNotifierHash() => r'a3d974238fd73107f7aec7216286651065a22621';

/// Drives the profile surface (UI-SPEC §5/§7, PAT-02): loads the caller's
/// profile via [ProfileRepository] and exposes [saveEmergencyContact] (the FREE
/// tier). The email/phone OTP change is driven from the change sheet directly
/// against the repository (a two-step verify), then a [refresh] reloads the hub.

abstract class _$ProfileNotifier extends $AsyncNotifier<ProfileState> {
  FutureOr<ProfileState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<ProfileState>, ProfileState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ProfileState>, ProfileState>,
              AsyncValue<ProfileState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
