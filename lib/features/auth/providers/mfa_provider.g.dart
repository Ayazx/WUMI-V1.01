// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'mfa_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [MfaRepository] (AUTH-10). keepAlive — MFA is account-global.

@ProviderFor(mfaRepository)
final mfaRepositoryProvider = MfaRepositoryProvider._();

/// The injectable [MfaRepository] (AUTH-10). keepAlive — MFA is account-global.

final class MfaRepositoryProvider
    extends $FunctionalProvider<MfaRepository, MfaRepository, MfaRepository>
    with $Provider<MfaRepository> {
  /// The injectable [MfaRepository] (AUTH-10). keepAlive — MFA is account-global.
  MfaRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mfaRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mfaRepositoryHash();

  @$internal
  @override
  $ProviderElement<MfaRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  MfaRepository create(Ref ref) {
    return mfaRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MfaRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MfaRepository>(value),
    );
  }
}

String _$mfaRepositoryHash() => r'da68744def5dba14103dcd146ecbb7ab37ca7769';

/// The user's VERIFIED TOTP factors. Read by the GoRouter redirect to decide the
/// D-50 gate: a staff role with NO factor → /mfa-setup; a factor present while
/// the session is still aal1 → /mfa-challenge (app_router `_redirect`).
///
/// keepAlive so the redirect can read a cached value synchronously
/// (`.valueOrNull`) across navigations; [MfaSetup.verify] / [MfaChallenge]
/// invalidate it after a successful enrollment / challenge so the redirect
/// re-evaluates with fresh factor state.

@ProviderFor(mfaFactors)
final mfaFactorsProvider = MfaFactorsProvider._();

/// The user's VERIFIED TOTP factors. Read by the GoRouter redirect to decide the
/// D-50 gate: a staff role with NO factor → /mfa-setup; a factor present while
/// the session is still aal1 → /mfa-challenge (app_router `_redirect`).
///
/// keepAlive so the redirect can read a cached value synchronously
/// (`.valueOrNull`) across navigations; [MfaSetup.verify] / [MfaChallenge]
/// invalidate it after a successful enrollment / challenge so the redirect
/// re-evaluates with fresh factor state.

final class MfaFactorsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Factor>>,
          List<Factor>,
          FutureOr<List<Factor>>
        >
    with $FutureModifier<List<Factor>>, $FutureProvider<List<Factor>> {
  /// The user's VERIFIED TOTP factors. Read by the GoRouter redirect to decide the
  /// D-50 gate: a staff role with NO factor → /mfa-setup; a factor present while
  /// the session is still aal1 → /mfa-challenge (app_router `_redirect`).
  ///
  /// keepAlive so the redirect can read a cached value synchronously
  /// (`.valueOrNull`) across navigations; [MfaSetup.verify] / [MfaChallenge]
  /// invalidate it after a successful enrollment / challenge so the redirect
  /// re-evaluates with fresh factor state.
  MfaFactorsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mfaFactorsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mfaFactorsHash();

  @$internal
  @override
  $FutureProviderElement<List<Factor>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<Factor>> create(Ref ref) {
    return mfaFactors(ref);
  }
}

String _$mfaFactorsHash() => r'25f9551f1378fa746e864f21f9ede24b4afc4c7d';

/// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
/// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
/// confirms the code (challenge→verify) and, on success, invalidates
/// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
/// flows into the router.

@ProviderFor(MfaSetup)
final mfaSetupProvider = MfaSetupFamily._();

/// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
/// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
/// confirms the code (challenge→verify) and, on success, invalidates
/// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
/// flows into the router.
final class MfaSetupProvider
    extends $AsyncNotifierProvider<MfaSetup, MfaSetupState> {
  /// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
  /// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
  /// confirms the code (challenge→verify) and, on success, invalidates
  /// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
  /// flows into the router.
  MfaSetupProvider._({
    required MfaSetupFamily super.from,
    required ({String email, String enrollError}) super.argument,
  }) : super(
         retry: null,
         name: r'mfaSetupProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$mfaSetupHash();

  @override
  String toString() {
    return r'mfaSetupProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  MfaSetup create() => MfaSetup();

  @override
  bool operator ==(Object other) {
    return other is MfaSetupProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$mfaSetupHash() => r'818f70fec119b24f82bd449a6cae0bb5dd275d82';

/// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
/// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
/// confirms the code (challenge→verify) and, on success, invalidates
/// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
/// flows into the router.

final class MfaSetupFamily extends $Family
    with
        $ClassFamilyOverride<
          MfaSetup,
          AsyncValue<MfaSetupState>,
          MfaSetupState,
          FutureOr<MfaSetupState>,
          ({String email, String enrollError})
        > {
  MfaSetupFamily._()
    : super(
        retry: null,
        name: r'mfaSetupProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
  /// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
  /// confirms the code (challenge→verify) and, on success, invalidates
  /// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
  /// flows into the router.

  MfaSetupProvider call({required String email, required String enrollError}) =>
      MfaSetupProvider._(
        argument: (email: email, enrollError: enrollError),
        from: this,
      );

  @override
  String toString() => r'mfaSetupProvider';
}

/// Drives TOTP enrollment (UI-SPEC 3.1). [build] kicks off `enrollTotp` so the
/// QR is ready on step 1; [advanceToVerify] moves to the code step; [verify]
/// confirms the code (challenge→verify) and, on success, invalidates
/// [mfaFactorsProvider] + [authStateProvider] so the session's new aal2 state
/// flows into the router.

abstract class _$MfaSetup extends $AsyncNotifier<MfaSetupState> {
  late final _$args = ref.$arg as ({String email, String enrollError});
  String get email => _$args.email;
  String get enrollError => _$args.enrollError;

  FutureOr<MfaSetupState> build({
    required String email,
    required String enrollError,
  });
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<MfaSetupState>, MfaSetupState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<MfaSetupState>, MfaSetupState>,
              AsyncValue<MfaSetupState>,
              Object?,
              Object?
            >;
    element.handleCreate(
      ref,
      () => build(email: _$args.email, enrollError: _$args.enrollError),
    );
  }
}

/// Drives the AAL2 login challenge (UI-SPEC 3.2). [build] loads the verified
/// factor id; [challenge] verifies the 6-digit code and, on success, invalidates
/// [authStateProvider] so the now-aal2 session drives the router to the role
/// shell. A wrong code is an INLINE error (the factor id survives for retry).

@ProviderFor(MfaChallenge)
final mfaChallengeProvider = MfaChallengeProvider._();

/// Drives the AAL2 login challenge (UI-SPEC 3.2). [build] loads the verified
/// factor id; [challenge] verifies the 6-digit code and, on success, invalidates
/// [authStateProvider] so the now-aal2 session drives the router to the role
/// shell. A wrong code is an INLINE error (the factor id survives for retry).
final class MfaChallengeProvider
    extends $AsyncNotifierProvider<MfaChallenge, MfaChallengeState> {
  /// Drives the AAL2 login challenge (UI-SPEC 3.2). [build] loads the verified
  /// factor id; [challenge] verifies the 6-digit code and, on success, invalidates
  /// [authStateProvider] so the now-aal2 session drives the router to the role
  /// shell. A wrong code is an INLINE error (the factor id survives for retry).
  MfaChallengeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mfaChallengeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mfaChallengeHash();

  @$internal
  @override
  MfaChallenge create() => MfaChallenge();
}

String _$mfaChallengeHash() => r'565ea5c4d4a9b866350292828a23a2f7f033498d';

/// Drives the AAL2 login challenge (UI-SPEC 3.2). [build] loads the verified
/// factor id; [challenge] verifies the 6-digit code and, on success, invalidates
/// [authStateProvider] so the now-aal2 session drives the router to the role
/// shell. A wrong code is an INLINE error (the factor id survives for retry).

abstract class _$MfaChallenge extends $AsyncNotifier<MfaChallengeState> {
  FutureOr<MfaChallengeState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<MfaChallengeState>, MfaChallengeState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<MfaChallengeState>, MfaChallengeState>,
              AsyncValue<MfaChallengeState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
