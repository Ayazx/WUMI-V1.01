// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_verify_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Drives the phone add+verify integration point (AUTH-08, D-51).
///
/// PRODUCTION GATE (D-29 / DF-13): real SMS delivery needs a gateway the founder
/// has not yet provisioned. In [kReleaseMode], [sendCode] throws a [StateError]
/// (and the UI disables Send + shows the honest "coming soon" InfoBanner — this
/// is a built-then-STOPPED integration point, NOT a fake-success stub,
/// ENGINEERING.md §2.1). In kDebugMode it uses Supabase **fixed test-OTP** numbers
/// (`[auth.sms.test_otp]` in config.toml, D-56) so the flow is fully exercisable
/// locally with no gateway and no SMS sent.

@ProviderFor(PhoneVerify)
final phoneVerifyProvider = PhoneVerifyProvider._();

/// Drives the phone add+verify integration point (AUTH-08, D-51).
///
/// PRODUCTION GATE (D-29 / DF-13): real SMS delivery needs a gateway the founder
/// has not yet provisioned. In [kReleaseMode], [sendCode] throws a [StateError]
/// (and the UI disables Send + shows the honest "coming soon" InfoBanner — this
/// is a built-then-STOPPED integration point, NOT a fake-success stub,
/// ENGINEERING.md §2.1). In kDebugMode it uses Supabase **fixed test-OTP** numbers
/// (`[auth.sms.test_otp]` in config.toml, D-56) so the flow is fully exercisable
/// locally with no gateway and no SMS sent.
final class PhoneVerifyProvider
    extends $NotifierProvider<PhoneVerify, PhoneVerifyStep> {
  /// Drives the phone add+verify integration point (AUTH-08, D-51).
  ///
  /// PRODUCTION GATE (D-29 / DF-13): real SMS delivery needs a gateway the founder
  /// has not yet provisioned. In [kReleaseMode], [sendCode] throws a [StateError]
  /// (and the UI disables Send + shows the honest "coming soon" InfoBanner — this
  /// is a built-then-STOPPED integration point, NOT a fake-success stub,
  /// ENGINEERING.md §2.1). In kDebugMode it uses Supabase **fixed test-OTP** numbers
  /// (`[auth.sms.test_otp]` in config.toml, D-56) so the flow is fully exercisable
  /// locally with no gateway and no SMS sent.
  PhoneVerifyProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phoneVerifyProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phoneVerifyHash();

  @$internal
  @override
  PhoneVerify create() => PhoneVerify();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhoneVerifyStep value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhoneVerifyStep>(value),
    );
  }
}

String _$phoneVerifyHash() => r'aa15cb80795d52779809792db26685c7b36136bf';

/// Drives the phone add+verify integration point (AUTH-08, D-51).
///
/// PRODUCTION GATE (D-29 / DF-13): real SMS delivery needs a gateway the founder
/// has not yet provisioned. In [kReleaseMode], [sendCode] throws a [StateError]
/// (and the UI disables Send + shows the honest "coming soon" InfoBanner — this
/// is a built-then-STOPPED integration point, NOT a fake-success stub,
/// ENGINEERING.md §2.1). In kDebugMode it uses Supabase **fixed test-OTP** numbers
/// (`[auth.sms.test_otp]` in config.toml, D-56) so the flow is fully exercisable
/// locally with no gateway and no SMS sent.

abstract class _$PhoneVerify extends $Notifier<PhoneVerifyStep> {
  PhoneVerifyStep build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<PhoneVerifyStep, PhoneVerifyStep>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PhoneVerifyStep, PhoneVerifyStep>,
              PhoneVerifyStep,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
