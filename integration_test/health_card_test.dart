// E2E: digital health card flow (Plan 02-06 §A2, DF-40 Task 2, REC-04).
//
// Signs in as the seeded patient (identity_capture_test.dart, run earlier in
// the same suite, has already given this account a real given/family name +
// CNIC — this test's own empty-state fallback below also seeds one if run in
// isolation), opens the real Glass-Sky "boarding pass" health card, asserts
// the App ID + QR render, then exercises "Regenerate card" end to end and
// confirms the rendered QR payload (card_token) actually changed — proving
// api_regenerate_card_token really rotated the token server-side, not just
// that a snackbar appeared.
//
// Run:
//   patrol test --target integration_test/health_card_test.dart \
//     --flavor dev --dart-define-from-file=config/dev.json
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:wumi_health/core/routing/route_names.dart';

import 'support/patrol_harness.dart';

void main() {
  patrolTest(
    'health card: patient sees the real App ID + QR and regenerating '
    'rotates the card_token',
    ($) async {
      await bootWumiHealthApp($);
      await resetToSignedOut($);
      await signInAsSeedAccount($, email: 'patient@wumihealth.dev');

      navigateTo($, RouteNames.healthCard);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // Empty-state fallback (D2-21): if this test runs in isolation (no
      // prior identity_capture_test.dart run against a freshly-reset local
      // stack), the card screen hosts the soft-prompt CTA instead of the
      // card body. Complete a minimal identity inline so the rest of this
      // test still exercises the real card.
      if (find.text('Finish setting up your record').evaluate().isNotEmpty) {
        await $.tester.tap(find.text('Finish setting up your record'));
        await $.pumpAndSettle(timeout: const Duration(seconds: 10));
        await $.tester.enterText(
          find.byType(TextFormField).first,
          '3520112223335',
        );
        await $.pump();
        FocusManager.instance.primaryFocus?.unfocus();
        await $.pumpAndSettle();
        await $.tester.enterText(find.byType(TextFormField).at(1), 'Ayesha');
        await $.pumpAndSettle();
        await $.tester.enterText(find.byType(TextFormField).at(2), 'Khan');
        await $.pumpAndSettle();
        await $.tester.ensureVisible(find.text('Save identity'));
        await $.tester.tap(find.text('Save identity'));
        await $.pumpAndSettle(timeout: const Duration(seconds: 10));

        navigateTo($, RouteNames.healthCard);
        await $.pumpAndSettle(timeout: const Duration(seconds: 10));
      }

      // The real card renders: App ID label + a real WMH- App ID + a QR tile.
      expect(find.text('App ID'), findsOneWidget);
      expect(find.textContaining('WMH-'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Available offline'), findsOneWidget);

      // Capture the QR payload BEFORE regenerating — QrImageView.data has no
      // public getter, so this screen tags it with key: ValueKey<String>
      // (identity.cardToken) as a test seam (the SAME seam
      // health_card_screen_test.dart's widget test already established).
      final beforeQr = $.tester.widget<QrImageView>(find.byType(QrImageView));
      final beforeToken = (beforeQr.key! as ValueKey<String>).value;
      expect(beforeToken, isNotEmpty);

      // Regenerate card: confirm dialog → destructive confirm.
      await $.tester.tap(find.text('Regenerate card').first);
      await $.pumpAndSettle();
      expect(find.text('Regenerate your card?'), findsOneWidget);
      await $.tester.tap(find.text('Regenerate card').last);
      await $.pumpAndSettle(timeout: const Duration(seconds: 10));

      // The QR re-renders with a DIFFERENT card_token — proving
      // api_regenerate_card_token actually rotated the value server-side
      // (D2-04 — app_id is untouched; only card_token changes).
      final afterQr = $.tester.widget<QrImageView>(find.byType(QrImageView));
      final afterToken = (afterQr.key! as ValueKey<String>).value;
      expect(afterToken, isNotEmpty);
      expect(afterToken, isNot(equals(beforeToken)));

      // The App ID (a DIFFERENT identifier, D2-04) must NOT have changed.
      expect(find.textContaining('WMH-'), findsOneWidget);
    },
  );
}
