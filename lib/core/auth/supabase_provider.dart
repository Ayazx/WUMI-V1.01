import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'supabase_provider.g.dart';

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
@Riverpod(keepAlive: true)
SupabaseClient supabaseClient(Ref ref) => Supabase.instance.client;
