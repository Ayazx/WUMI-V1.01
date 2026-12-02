import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'family_models.dart';
import 'family_repository.dart';

/// Repository provider backed by the shared [supabaseClientProvider].
final familyRepositoryProvider = Provider<FamilyRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return FamilyRepository(supabase);
});

/// Signed-in user's managed family dependents and trusted caregivers
/// (`api_list_my_family_care`).
final myFamilyCareProvider =
    FutureProvider.autoDispose<FamilyCareSummary>((ref) async {
  final repo = ref.watch(familyRepositoryProvider);
  return repo.listMyFamilyCare();
});
