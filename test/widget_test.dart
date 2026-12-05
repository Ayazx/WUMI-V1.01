// Root smoke test with the same signed-out auth state the production bootstrap exposes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wumi_health/app.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';

class _MockSupabaseClient extends Mock implements SupabaseClient {}

class _MockAuth extends Mock implements GoTrueClient {}

void main() {
  testWidgets('WumiHealthApp renders without error', (WidgetTester tester) async {
    final client = _MockSupabaseClient();
    final auth = _MockAuth();
    when(() => client.auth).thenReturn(auth);
    when(() => auth.currentUser).thenReturn(null);
    when(() => auth.currentSession).thenReturn(null);
    when(() => auth.onAuthStateChange).thenAnswer((_) => const Stream<AuthState>.empty());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
        ],
        child: const WumiHealthApp(),
      ),
    );
    // Drive the event loop forward to process GoRouter's initial redirect
    // and the OutboxDatabase's deferred connection timer.
    await tester.pump(const Duration(milliseconds: 500));
    // The app booted without throwing.
    expect(find.byType(WumiHealthApp), findsOneWidget);
  });
}
