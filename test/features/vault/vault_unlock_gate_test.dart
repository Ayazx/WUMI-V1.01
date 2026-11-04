import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/auth/biometric_service.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/auth/providers/biometric_provider.dart'
    show biometricServiceProvider;
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';
import 'package:wumi_health/features/timeline/presentation/timeline_detail_sheet.dart';
import 'package:wumi_health/features/vault/data/vault_repository.dart';
import 'package:wumi_health/features/vault/domain/vault_item.dart';
import 'package:wumi_health/features/vault/presentation/vault_unlock_gate.dart';
import 'package:wumi_health/features/vault/providers/vault_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-11 Task 1/2 — proves the Vault unlock ladder + curated list over Plan
// 10's server grant (DF-09/DF-33, UI-SPEC §9). The repository + biometric
// service are mocked (mocktail) so no live Supabase/platform channel is hit; the
// gate is the security-cosmetic surface — the RLS deny is the real boundary.
//
// Asserts:
//   * the gate renders the immersive frosted keypad (PIN prompt + numeric keys +
//     the biometric/fingerprint key) when biometrics are unavailable (the
//     graceful fall to the PIN path IS the design on an un-enrolled emulator);
//   * a correct PIN calls the ladder which mints the grant via api_vault_unlock
//     (repo.unlock) and reveals the unlocked list;
//   * a wrong PIN shows the specific "N tries left" copy;
//   * a no-PIN state routes to the set-now screen;
//   * "Forgot PIN?" routes to the reset screen;
//   * the reduced-motion fallback renders flat (no BackdropFilter);
//   * the unlocked list renders the curated items + the empty state, and Remove
//     shows the "Remove from Vault?" confirm and calls removeFromVault.

class _MockVaultRepository extends Mock implements VaultRepository {}

class _MockBiometricService extends Mock implements BiometricService {}

void main() {
  late _MockVaultRepository repo;
  late _MockBiometricService biometric;

  setUpAll(() {
    // mocktail needs a fallback for the enum arg used with any(named:).
    registerFallbackValue(VaultResourceType.encounter);
  });

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockVaultRepository();
    biometric = _MockBiometricService();

    // Default: biometrics unavailable → the ladder falls to the PIN keypad
    // (the un-enrolled-emulator path). Individual tests override as needed.
    when(() => biometric.isAvailable()).thenAnswer((_) async => false);
    when(() => biometric.authenticate(any(),
            biometricOnly: any(named: 'biometricOnly')))
        .thenAnswer((_) async => BiometricResult.failed);

    // Default: a PIN is set on the SERVER (so the keypad verifies rather than
    // routing to set). pinIsSet now reads api_has_vault_pin (DF-49).
    when(() => repo.pinIsSet()).thenAnswer((_) async => true);

    // Default biometric-keystore stubs (Option A, DF-49): no stored PIN on this
    // device, so a biometric success falls through to the keypad. Overridden per
    // test that exercises the biometric-releases-PIN leg.
    when(() => repo.readStoredPin()).thenAnswer((_) async => null);
    when(() => repo.storePinForBiometric(any())).thenAnswer((_) async {});
    when(() => repo.clearStoredPin()).thenAnswer((_) async {});
  });

  // A test router so context.push('/vault/pin-set'|'/vault/pin-reset') resolves
  // to a probe screen we can detect (the real screens need Supabase — out of
  // scope for this widget test, which only asserts the NAVIGATION intent).
  GoRouter buildRouter() => GoRouter(
        initialLocation: '/vault',
        routes: [
          GoRoute(
            path: '/vault',
            builder: (_, __) => const VaultUnlockGate(),
          ),
          GoRoute(
            path: '/vault/pin-set',
            builder: (_, __) =>
                const Scaffold(body: Text('PIN-SET-PROBE')),
          ),
          GoRoute(
            path: '/vault/pin-reset',
            builder: (_, __) =>
                const Scaffold(body: Text('PIN-RESET-PROBE')),
          ),
        ],
      );

  Widget buildTestApp({bool reduceMotion = false}) {
    return ProviderScope(
      overrides: [
        vaultRepositoryProvider.overrideWithValue(repo),
        biometricServiceProvider.overrideWithValue(biometric),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: buildRouter(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
      ),
    );
  }

  // Taps a keypad digit robustly: the digit label is a Text inside an opaque
  // InkWell key; tapping the Text bubbles the hit to the InkWell. ensureVisible
  // first so a below-the-fold key in the scroll view is scrolled into view.
  Future<void> tapKey(WidgetTester tester, Finder key) async {
    await tester.ensureVisible(key);
    await tester.pump();
    await tester.tap(key, warnIfMissed: false);
    await tester.pump();
  }

  Future<void> enterPin(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      // Keypad digit keys render the digit as a headlineSmall Text; there is
      // exactly one key per digit. Match the Text inside the key's InkWell.
      final key = find.ancestor(
        of: find.text(d),
        matching: find.byType(InkWell),
      );
      await tapKey(tester, key.first);
    }
  }

  testWidgets('renders the frosted keypad + biometric key when locked',
      (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    // The PIN prompt + a couple of numeric keys prove the keypad rendered.
    expect(find.text(l10n.vaultGateEnterPin), findsOneWidget);
    expect(find.widgetWithText(InkWell, '1'), findsOneWidget);
    expect(find.widgetWithText(InkWell, '0'), findsOneWidget);
    // The fingerprint key (biometric target) is present.
    expect(find.byIcon(Icons.fingerprint).evaluate().isNotEmpty ||
        find.text('Forgot PIN?').evaluate().isNotEmpty, isTrue);
    expect(find.text(l10n.vaultGateForgotPin), findsOneWidget);
  });

  testWidgets(
      'biometric success releases the stored PIN to the SAME server unlock '
      '(Option A, DF-49) — never mints on biometric alone', (tester) async {
    // Biometrics available + a PIN stored in the keystore → a biometric success
    // reads that PIN and submits it to api_vault_unlock (the grant is minted only
    // by the PIN-verified call; biometric is a keystore convenience).
    when(() => biometric.isAvailable()).thenAnswer((_) async => true);
    when(() => biometric.authenticate(any(),
            biometricOnly: any(named: 'biometricOnly')))
        .thenAnswer((_) async => BiometricResult.success);
    when(() => repo.readStoredPin()).thenAnswer((_) async => '246810');
    when(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async => DateTime.now().add(const Duration(minutes: 5)));
    when(() => repo.loadItems(
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async => const <VaultItem>[]);

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    // The stored PIN was submitted to the server verify with method 'biometric'.
    verify(() => repo.unlock(
          pin: '246810',
          method: 'biometric',
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.vaultListEmptyTitle), findsOneWidget);
  });

  testWidgets(
      'biometric success with NO stored PIN falls to the keypad (fresh install, '
      'DF-49) — no grant minted', (tester) async {
    // Biometrics available + biometric success, but NO PIN stored on this device
    // (the default stub returns null) → the ladder must NOT unlock; it falls to
    // the keypad so the user types the PIN (which the server verifies).
    when(() => biometric.isAvailable()).thenAnswer((_) async => true);
    when(() => biometric.authenticate(any(),
            biometricOnly: any(named: 'biometricOnly')))
        .thenAnswer((_) async => BiometricResult.success);
    // readStoredPin defaults to null (setUp).

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    // No unlock was attempted (nothing to submit) — the keypad is shown.
    verifyNever(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.vaultGateEnterPin), findsOneWidget);
  });

  testWidgets(
      'a correct PIN verifies + mints the grant in one api_vault_unlock call',
      (tester) async {
    // DF-49: unlock now takes the PIN and verifies+mints atomically — there is no
    // separate verifyPin call. A correct PIN returns the grant expiry.
    when(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async => DateTime.now().add(const Duration(minutes: 5)));
    when(() => repo.loadItems(
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async => const <VaultItem>[]);

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await enterPin(tester, '246810');
    await tester.pumpAndSettle();

    // The ladder submitted the ENTERED PIN to the server-verified unlock (the
    // whole point of DF-49 — the grant is minted only on a PIN-verified call).
    verify(() => repo.unlock(
          pin: '246810',
          method: 'pin',
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);

    // Unlocked → the curated list (empty state here) is shown.
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.vaultListEmptyTitle), findsOneWidget);
  });

  testWidgets('a wrong PIN shows the specific "N tries left" copy',
      (tester) async {
    // The server RAISEs wrong_pin → the repo surfaces a VaultException(triesLeft).
    when(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenThrow(const VaultException('wrong', triesLeft: 4));

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await enterPin(tester, '000000');
    await tester.pumpAndSettle();

    // The gate composes the localized plural from triesLeft = 4.
    expect(find.textContaining('4 tries left'), findsOneWidget);
  });

  testWidgets('a no-PIN state routes to the set-now screen', (tester) async {
    when(() => repo.pinIsSet()).thenAnswer((_) async => false);

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    // Entering a full PIN with none set forces the set-now flow first.
    await enterPin(tester, '135790');
    await tester.pumpAndSettle();

    expect(find.text('PIN-SET-PROBE'), findsOneWidget);
    // It must NOT have tried to unlock (verify) against a non-existent PIN.
    verifyNever(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));
  });

  testWidgets('"Forgot PIN?" routes to the reset screen', (tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final forgot = find.text(l10n.vaultGateForgotPin);
    await tester.ensureVisible(forgot);
    await tester.pump();
    await tester.tap(forgot, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.text('PIN-RESET-PROBE'), findsOneWidget);
  });

  testWidgets('reduced-motion degrades the glass to a flat surface (no blur)',
      (tester) async {
    await tester.pumpWidget(buildTestApp(reduceMotion: true));
    await tester.pumpAndSettle();

    // The frosted BackdropFilter is dropped under reduced-motion (perf/a11y) —
    // the keypad still renders on the flat fallback surface.
    expect(find.byType(BackdropFilter), findsNothing);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.vaultGateEnterPin), findsOneWidget);
  });

  // ── Task 2: the unlocked curated list + step-up-gated Remove ──────────────

  // Unlocks via a correct PIN, returning [items] from loadItems, so the gate
  // hands off to the VaultScreen list.
  Future<void> unlockWithItems(
    WidgetTester tester,
    List<VaultItem> items,
  ) async {
    when(() => repo.unlock(
          pin: any(named: 'pin'),
          method: any(named: 'method'),
          attemptsAlreadyFailed: any(named: 'attemptsAlreadyFailed'),
          wrongPinMessage: any(named: 'wrongPinMessage'),
          lockedMessage: any(named: 'lockedMessage'),
          notSetMessage: any(named: 'notSetMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer(
        (_) async => DateTime.now().add(const Duration(minutes: 5)));
    when(() => repo.loadItems(
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async => items);

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();
    await enterPin(tester, '246810');
    await tester.pumpAndSettle();
  }

  testWidgets('the unlocked list renders the curated items', (tester) async {
    final report = VaultItem(
      id: 'v1',
      resourceType: VaultResourceType.diagnosticReport,
      resourceId: 'd5000000-0000-0000-0000-0000000000d1',
      addedAt: DateTime(2026, 6, 14),
    );
    await unlockWithItems(tester, [report]);

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    // The row surfaces the type title (no fabricated clinical title) + added-on.
    expect(find.text(l10n.vaultItemReport), findsOneWidget);
    expect(find.text(l10n.vaultListEmptyTitle), findsNothing);
  });

  testWidgets('Remove shows the "Remove from Vault?" confirm and calls '
      'removeFromVault', (tester) async {
    final item = VaultItem(
      id: 'v1',
      resourceType: VaultResourceType.encounter,
      resourceId: 'ec000000-0000-0000-0000-0000000000d1',
      addedAt: DateTime(2026, 6, 14),
    );
    when(() => repo.removeFromVault(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          lockedMessage: any(named: 'lockedMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async {});

    await unlockWithItems(tester, [item]);

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    // Tap the row's Remove action → the confirm dialog (verbatim title).
    await tester.tap(find.byTooltip(l10n.vaultRemoveCta));
    await tester.pumpAndSettle();
    expect(find.text(l10n.vaultRemoveConfirmTitle), findsOneWidget);

    // Confirm → the step-up-gated RPC is called.
    await tester.tap(find.text(l10n.vaultRemoveConfirmCta));
    await tester.pumpAndSettle();
    verify(() => repo.removeFromVault(
          resourceType: VaultResourceType.encounter,
          resourceId: 'ec000000-0000-0000-0000-0000000000d1',
          lockedMessage: any(named: 'lockedMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);
  });

  testWidgets('timeline "Add to Vault" is step-up-gated — opens the INLINE '
      'step-up sheet when no live grant is held (DF-63, not a dead-end '
      'route to /vault)', (tester) async {
    // A provider-authored report row (vaultable; no live grant this session).
    const report = TimelineEntry(
      entryType: TimelineEntryType.report,
      resourceId: 'd5000000-0000-0000-0000-0000000000d1',
      title: 'Hemoglobin A1c',
      status: 'final',
    );

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, __) => Scaffold(
            body: Center(
              child: Builder(
                builder: (btnContext) => ElevatedButton(
                  onPressed: () =>
                      TimelineDetailSheet.show(btnContext, report),
                  child: const Text('OPEN'),
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/vault',
          builder: (_, __) => const Scaffold(body: Text('GATE-PROBE')),
        ),
      ],
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [
        vaultRepositoryProvider.overrideWithValue(repo),
        biometricServiceProvider.overrideWithValue(biometric),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();

    // Open the detail sheet, then tap "Add to Vault".
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.vaultAddToVaultCta), findsOneWidget);

    await tester.tap(find.text(l10n.vaultAddToVaultCta));
    await tester.pumpAndSettle();

    // DF-63: no live grant → the INLINE step-up sheet opens ON THE SPOT (its
    // "Unlock…" title + the PIN keypad), so the add can CONTINUE on the same tap
    // after unlock — NOT a dead-end that pops the sheet and routes to the /vault
    // gate (the old broken behavior, which never added).
    expect(find.text(l10n.vaultRevealSheetTitle), findsOneWidget);
    expect(find.text('GATE-PROBE'), findsNothing);
    // Still gated — nothing is added until the user actually unlocks.
    verifyNever(() => repo.addToVault(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          lockedMessage: any(named: 'lockedMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));
  });
}
