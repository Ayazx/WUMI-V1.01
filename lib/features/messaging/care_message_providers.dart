import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/supabase_provider.dart';
import 'care_message_models.dart';
import 'care_message_repository.dart';

/// Query key for [careMessagesProvider].
typedef CareMessagesQuery = ({
  String? patientId,
  String? facilityId,
  int limit,
});

/// Repository provider backed by the shared [supabaseClientProvider].
final careMessageRepositoryProvider = Provider<CareMessageRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  return CareMessageRepository(supabase);
});

/// Chronological Patient <-> Clinic care message thread
/// (`api_list_care_messages`).
final careMessagesProvider = FutureProvider.autoDispose
    .family<List<CareMessage>, CareMessagesQuery>((ref, query) async {
  final repo = ref.watch(careMessageRepositoryProvider);
  return repo.listMessages(
    patientId: query.patientId,
    facilityId: query.facilityId,
    limit: query.limit,
  );
});
