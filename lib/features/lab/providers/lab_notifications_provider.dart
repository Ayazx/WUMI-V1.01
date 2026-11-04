import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';

part 'lab_notifications_provider.g.dart';

/// The unread notification COUNT for the signed-in recipient (LAB-04 / the Phase-10
/// NOTIF-01 seed). Reads `api_list_my_notifications` (…0077 — recipient-only RLS,
/// so a recipient only ever counts their OWN rows) and counts rows with
/// `read_at IS NULL`.
///
/// **COSMETIC ONLY this phase** — it drives the lab-home header bell's unread dot.
/// There is deliberately NO notification-list screen and NO route for one: Phase 10
/// (NOTIF-01) builds the notification center on this exact schema. A failed read
/// NEVER surfaces an error (the bell is decorative) — it shows no dot.
@riverpod
Future<int> labUnreadNotificationCount(Ref ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  try {
    final rows = await supabase.rpc('api_list_my_notifications');
    if (rows is! List) return 0;
    return rows.whereType<Map>().where((r) => r['read_at'] == null).length;
  } catch (_) {
    return 0; // cosmetic — never error the header on a failed count
  }
}
