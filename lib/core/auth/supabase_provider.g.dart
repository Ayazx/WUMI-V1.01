// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'supabase_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Exposes the initialized [SupabaseClient] as a Riverpod provider.
///
/// The singleton is created by `Supabase.initialize(...)` in the `main_*.dart`
/// entrypoints; this provider simply surfaces `Supabase.instance.client` so that
/// repositories/checkers can depend on it via `ref` rather than reaching for the
/// global. CRUCIALLY this makes the client OVERRIDABLE in unit tests
/// (`overrideWithValue(mockClient)`), so the auth layer can be tested with a
/// mocked Supabase without a live backend.
///
/// keepAlive: true — there is exactly one client for the whole app lifecycle.

@ProviderFor(supabaseClient)
final supabaseClientProvider = SupabaseClientProvider._();

/// Exposes the initialized [SupabaseClient] as a Riverpod provider.
///
/// The singleton is created by `Supabase.initialize(...)` in the `main_*.dart`
/// entrypoints; this provider simply surfaces `Supabase.instance.client` so that
/// repositories/checkers can depend on it via `ref` rather than reaching for the
/// global. CRUCIALLY this makes the client OVERRIDABLE in unit tests
/// (`overrideWithValue(mockClient)`), so the auth layer can be tested with a
/// mocked Supabase without a live backend.
///
/// keepAlive: true — there is exactly one client for the whole app lifecycle.

final class SupabaseClientProvider
    extends $FunctionalProvider<SupabaseClient, SupabaseClient, SupabaseClient>
    with $Provider<SupabaseClient> {
  /// Exposes the initialized [SupabaseClient] as a Riverpod provider.
  ///
  /// The singleton is created by `Supabase.initialize(...)` in the `main_*.dart`
  /// entrypoints; this provider simply surfaces `Supabase.instance.client` so that
  /// repositories/checkers can depend on it via `ref` rather than reaching for the
  /// global. CRUCIALLY this makes the client OVERRIDABLE in unit tests
  /// (`overrideWithValue(mockClient)`), so the auth layer can be tested with a
  /// mocked Supabase without a live backend.
  ///
  /// keepAlive: true — there is exactly one client for the whole app lifecycle.
  SupabaseClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'supabaseClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$supabaseClientHash();

  @$internal
  @override
  $ProviderElement<SupabaseClient> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SupabaseClient create(Ref ref) {
    return supabaseClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SupabaseClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SupabaseClient>(value),
    );
  }
}

String _$supabaseClientHash() => r'3db2a4c212c7f24cea9810e376225aa1a6cab012';
