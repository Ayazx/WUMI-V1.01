import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/providers/auth_state_provider.dart';
import 'supabase_provider.dart';

/// A concrete facility membership returned by `api_get_my_facilities()`.
class MyFacility {
  const MyFacility({
    required this.organizationId,
    required this.name,
    required this.role,
  });

  final String organizationId;
  final String name;
  final String role;

  factory MyFacility.fromJson(Map<String, dynamic> json) => MyFacility(
        organizationId: (json['organization_id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        role: (json['role'] as String?) ?? '',
      );
}

/// Fetches the signed-in user's active facilities via `api_get_my_facilities()`.
///
/// Watches [authStateProvider] so sign-out or account switching clears any
/// cached facility list.
final myFacilitiesProvider = FutureProvider<List<MyFacility>>((ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  final user = await ref.watch(authStateProvider.future);
  final uid = user?.id ?? supabase.auth.currentUser?.id;
  if (uid == null) return const [];
  final raw = await supabase.rpc('api_get_my_facilities') as List<dynamic>?;
  if (raw == null) return const [];
  return raw
      .whereType<Map<String, dynamic>>()
      .map(MyFacility.fromJson)
      .where((f) => f.organizationId.isNotEmpty)
      .toList();
});

/// Explicitly selected facility ID for multi-facility users.
///
/// Resets when [authStateProvider] changes.
class SelectedFacilityNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authStateProvider);
    return null;
  }

  void select(String? organizationId) => state = organizationId;
}

final selectedFacilityProvider =
    NotifierProvider<SelectedFacilityNotifier, String?>(
  SelectedFacilityNotifier.new,
);

/// Resolves the acting facility for the current user:
/// - 0 memberships -> `null`
/// - 1 membership -> that single facility automatically
/// - >1 memberships -> the explicitly selected facility if still valid, else
///   `null` (fail-closed until the user picks one).
final activeFacilityProvider = Provider<MyFacility?>((ref) {
  final facilities = ref.watch(myFacilitiesProvider).value;
  if (facilities == null || facilities.isEmpty) return null;
  if (facilities.length == 1) return facilities.first;
  final selectedId = ref.watch(selectedFacilityProvider);
  if (selectedId == null) return null;
  for (final f in facilities) {
    if (f.organizationId == selectedId) return f;
  }
  return null;
});
