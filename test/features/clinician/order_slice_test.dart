import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/features/clinician/orders/data/order_repository.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart';
import 'package:wumi_health/features/clinician/orders/presentation/order_test_screen.dart';
import 'package:wumi_health/features/clinician/orders/providers/order_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

/// Reports a signed-in actor without touching Supabase — the order screen reads
/// the coarse role to resolve WHICH home to fall back to when there is nothing
/// to pop (a `/doctor/...` constant would be a prefix a nurse does not own).
class _StubAuthState extends AuthState {
  _StubAuthState(this._user);
  final AppUser? _user;
  @override
  Future<AppUser?> build() async => _user;
}

// Plan 04-05 Task 2 (TDD) — proves the order-test slice logic behind the
// founder-approved composition ⑦ (search-first coded LOINC; a persistent
// multi-select "Selected (n)" list; a shared priority + encrypted reason; the
// DF-46 patient-fulfillable toggle). The repository is mocked (mocktail) so no
// live Supabase/network call is made — mirrors timeline_screen_test.dart.

class _MockOrderRepository extends Mock implements OrderRepository {}

void main() {
  const encounterId = 'enc-1';
  const args = (encounterId: encounterId, partOfEncounterId: null);

  late _MockOrderRepository repo;

  setUp(() {
    repo = _MockOrderRepository();
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [orderRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  void stubOk() {
    when(() => repo.createOrder(
          encounterId: any(named: 'encounterId'),
          system: any(named: 'system'),
          code: any(named: 'code'),
          display: any(named: 'display'),
          priority: any(named: 'priority'),
          reason: any(named: 'reason'),
          fulfillmentActor: any(named: 'fulfillmentActor'),
        )).thenAnswer((_) async {});
  }

  const cbc = SelectedTest(
    codeSystem: 'http://loinc.org',
    codeCode: '58410-2',
    display: 'CBC panel - Blood by Automated count',
  );
  const lipid = SelectedTest(
    codeSystem: 'http://loinc.org',
    codeCode: '24331-1',
    display: 'Lipid 1996 panel - Serum or Plasma',
  );
  const freeText = SelectedTest(display: 'Special uncatalogued assay');

  group('OrderNotifier — multi-select + place (composition ⑦)', () {
    test('starts empty: no selected tests, routine priority, lab fulfillment', () {
      final c = makeContainer();
      final s = c.read(orderProvider(args));
      expect(s.selected, isEmpty);
      expect(s.priority, OrderPriority.routine);
      expect(s.patientFulfillable, isFalse);
      expect(s.placed, isFalse);
    });

    test('addTest builds a persistent Selected list; duplicates are ignored', () {
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(cbc);
      n.addTest(lipid);
      n.addTest(cbc); // duplicate by (system, code) — ignored
      expect(c.read(orderProvider(args)).selected, [cbc, lipid]);
    });

    test('removeTest removes one entry from the Selected list', () {
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(cbc);
      n.addTest(lipid);
      n.removeTest(cbc);
      expect(c.read(orderProvider(args)).selected, [lipid]);
    });

    test('the free-text fallback is addable (null code + a display)', () {
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(freeText);
      final t = c.read(orderProvider(args)).selected.single;
      expect(t.isFreeText, isTrue);
      expect(t.display, 'Special uncatalogued assay');
    });

    test('a panel test is flagged isPanel (a display containing "panel")', () {
      expect(cbc.isPanel, isTrue);
      expect(freeText.isPanel, isFalse);
    });

    test('placeOrders calls the RPC once per selected test with the shared '
        'priority + reason + lab fulfillment', () async {
      stubOk();
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(cbc);
      n.addTest(lipid);
      n.setPriority(OrderPriority.urgent);
      n.setReason('Fatigue workup');

      final ok = await n.placeOrders();
      expect(ok, isTrue);
      expect(c.read(orderProvider(args)).placed, isTrue);

      verify(() => repo.createOrder(
            encounterId: encounterId,
            system: 'http://loinc.org',
            code: '58410-2',
            display: 'CBC panel - Blood by Automated count',
            priority: 'urgent',
            reason: 'Fatigue workup',
            fulfillmentActor: 'lab',
          )).called(1);
      verify(() => repo.createOrder(
            encounterId: encounterId,
            system: 'http://loinc.org',
            code: '24331-1',
            display: 'Lipid 1996 panel - Serum or Plasma',
            priority: 'urgent',
            reason: 'Fatigue workup',
            fulfillmentActor: 'lab',
          )).called(1);
    });

    test('the patient-fulfillable toggle sends fulfillment_actor=patient (DF-46)',
        () async {
      stubOk();
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(cbc);
      n.setPatientFulfillable(true);
      await n.placeOrders();

      verify(() => repo.createOrder(
            encounterId: encounterId,
            system: any(named: 'system'),
            code: any(named: 'code'),
            display: any(named: 'display'),
            priority: any(named: 'priority'),
            reason: any(named: 'reason'),
            fulfillmentActor: 'patient',
          )).called(1);
    });

    test('a free-text order sends a null system + null code + the display',
        () async {
      stubOk();
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(freeText);
      await n.placeOrders();

      verify(() => repo.createOrder(
            encounterId: encounterId,
            system: null,
            code: null,
            display: 'Special uncatalogued assay',
            priority: 'routine',
            reason: any(named: 'reason'),
            fulfillmentActor: 'lab',
          )).called(1);
    });

    test('placeOrders surfaces the locked error + KEEPS the selection when the '
        'encounter is finalized', () async {
      when(() => repo.createOrder(
            encounterId: any(named: 'encounterId'),
            system: any(named: 'system'),
            code: any(named: 'code'),
            display: any(named: 'display'),
            priority: any(named: 'priority'),
            reason: any(named: 'reason'),
            fulfillmentActor: any(named: 'fulfillmentActor'),
          )).thenThrow(const OrderException(OrderErrorKind.locked));

      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      n.addTest(cbc);
      final ok = await n.placeOrders();
      expect(ok, isFalse);
      expect(c.read(orderProvider(args)).actionError, OrderErrorKind.locked);
      expect(c.read(orderProvider(args)).selected, [cbc]); // never loses the work
    });

    test('placeOrders with no selected tests is a no-op (returns false, no RPC)',
        () async {
      final c = makeContainer();
      final n = c.read(orderProvider(args).notifier);
      final ok = await n.placeOrders();
      expect(ok, isFalse);
      verifyNever(() => repo.createOrder(
            encounterId: any(named: 'encounterId'),
            system: any(named: 'system'),
            code: any(named: 'code'),
            display: any(named: 'display'),
            priority: any(named: 'priority'),
            reason: any(named: 'reason'),
            fulfillmentActor: any(named: 'fulfillmentActor'),
          ));
    });
  });

  group('OrderTestScreen — leaving after a successful place', () {
    testWidgets(
      'F5 — "Place 1 order" with NOTHING to pop GOES to the actor\'s OWN home '
      'instead of throwing GoError("There is nothing to pop")',
      (tester) async {
        stubOk();
        const nurse = AppUser(
          id: 'u-1',
          email: 'nurse@example.test',
          role: 'nurse',
          status: 'active',
          permVersion: 1,
          requiresMfa: true,
          hasMfaVerified: true,
        );

        // The DEBUG-JUMP stack: `/clinician/encounter/:id/order` is a TOP-LEVEL
        // route the debug menu enters with `context.go`, so exactly ONE page is
        // on the stack and there is nothing to pop. BOTH homes are mounted so a
        // wrong-rail fallback would land visibly on the wrong one.
        final router = GoRouter(
          initialLocation: RouteNames.clinicianOrderTestPath(encounterId),
          routes: [
            GoRoute(
              path: RouteNames.nurseHome,
              builder: (_, _) => const Scaffold(body: Text('NURSE HOME')),
            ),
            GoRoute(
              path: RouteNames.doctorHome,
              builder: (_, _) => const Scaffold(body: Text('DOCTOR HOME')),
            ),
            // Mounted so an unresolved role lands somewhere NAMED rather than on
            // an unmatched location — the failure then says which branch fired.
            GoRoute(
              path: RouteNames.login,
              builder: (_, _) => const Scaffold(body: Text('LOGIN')),
            ),
            GoRoute(
              path: RouteNames.clinicianOrderTest,
              builder: (_, state) => OrderTestScreen(
                encounterId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
        );

        await tester.pumpWidget(ProviderScope(
          overrides: [
            orderRepositoryProvider.overrideWithValue(repo),
            authStateProvider.overrideWith(() => _StubAuthState(nurse)),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();

        // Select a test through the notifier rather than walking the LOINC
        // picker: what is under test is the LEAVING, not the search.
        final container =
            ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
        // Resolve the session BEFORE the tap, as the app always has it: the
        // router's redirect reads `authStateProvider` on every navigation, so by
        // the time any clinician screen is on screen its future has completed.
        // Read cold, `.value` would still be null and the role-resolved fallback
        // would correctly bail to /login.
        await container.read(authStateProvider.future);
        container.read(orderProvider(args).notifier).addTest(cbc);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Place 1 order'));
        await tester.pumpAndSettle();

        // Pre-fix this ran a bare `context.pop()` on an empty back stack, which
        // go_router 17.3.0 throws on. Landing on the NURSE home is what proves
        // both the guard AND that the fallback is role-resolved: a hardcoded
        // `/doctor/home` would be a prefix this actor does not own.
        expect(tester.takeException(), isNull);
        expect(find.text('NURSE HOME'), findsOneWidget);
        expect(find.text('DOCTOR HOME'), findsNothing);
      },
    );
  });
}
