// Harness-smoke test (DF-40 / M10, Plan 02-08).
//
// The FIRST Patrol test CI (or the local phase-gate runner) executes. Its ONLY
// job is to prove the harness itself still boots the real app against the
// local Supabase stack — a fast, cheap fail-first signal if a Patrol/Android
// SDK/Gradle/`reactivecircus/android-emulator-runner` bump breaks native
// instrumentation, BEFORE burning CI minutes running the full 7-file E2E
// suite (which would fail in a much less diagnosable way).
//
// Run:
//   patrol test --target integration_test/_harness_smoke_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import 'support/patrol_harness.dart';

void main() {
  patrolTest(
    'harness smoke: the real WumiHealthApp boots against local Supabase '
    'and renders the login screen',
    ($) async {
      await bootWumiHealthApp($);

      // The login screen is the redirect target for a signed-out session
      // (app_router.dart's redirect). Two TextFormFields (email, password)
      // plus the "Sign in" CTA prove the real widget tree — not a blank
      // white screen or an uncaught init exception — rendered successfully.
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(find.text('Sign in'), findsOneWidget);
    },
  );
}
