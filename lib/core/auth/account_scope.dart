import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'supabase_provider.dart';

/// Synchronous identity for local stores. Token refreshes retain the same scope.
class LocalAccountId extends Notifier<String?> {
  @override
  String? build() {
    final auth = ref.watch(supabaseClientProvider).auth;
    final subscription = auth.onAuthStateChange.listen((event) {
      final next = event.session?.user.id;
      if (state != next) state = next;
    });
    ref.onDispose(subscription.cancel);
    return auth.currentUser?.id;
  }
}

final localAccountIdProvider = NotifierProvider<LocalAccountId, String?>(
  LocalAccountId.new,
);
