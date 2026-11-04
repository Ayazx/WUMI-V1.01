// Root smoke test for the WumiHealth app scaffold.
//
// Verifies that the app renders without throwing under the ProviderScope.
// The app boots GoRouter → initialLocation /login; the auth-state provider
// resolves to an error (the mock client has no stubbed auth), which the
// router's redirect treats as "go to /login", so the app still renders the
// login placeholder. Full per-feature tests are in test/core/ and
// test/features/.
//
// supabaseClientProvider is overridden with a mocktail mock because it is a
// SYNCHRONOUS provider surfacing `Supabase.instance.client`: without
// `Supabase.initialize` its assertion error puts the provider in an error
// state, and since CR-01 (02-REVIEW.md) wired the outbox replay callback to
// the real client, `WumiHealthApp.build`'s eager
// `ref.watch(outboxReplayServiceProvider)` would rethrow that error
// SYNCHRONOUSLY during widget build (a ProviderException) — unlike the auth
// path, whose async providers contain it as an AsyncError. The override is
// exactly the seam supabase_provider.dart documents for tests; the real
// entrypoints (main_dev/staging/prod) always call `Supabase.initialize`
// before `runApp`, so production keeps the strict fail-fast behavior.
//
// NOTE: The full WumiHealthApp initializes the drift OutboxDatabase
// (driftDatabase() creates a deferred file connection with pending timers).
// We pump with a finite duration to let those initializations settle without
// hitting the "pending timers" invariant assertion from fakeAsync.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:wumi_health/app.dart';
import 'package:wumi_health/core/auth/supabase_provider.dart';

class _MockSupabaseClient extends Mock implements SupabaseClient {}

void main() {
  testWidgets('WumiHealthApp renders without error', (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(_MockSupabaseClient()),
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
