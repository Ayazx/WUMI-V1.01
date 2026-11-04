import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart';
import 'package:wumi_health/features/lab/data/lab_inbox_repository.dart'
    show LabAcceptResult;
import 'package:wumi_health/features/lab/data/lab_order_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_inbox.dart';
import 'package:wumi_health/features/lab/domain/lab_order_detail.dart';
import 'package:wumi_health/features/lab/presentation/lab_order_detail_screen.dart';
import 'package:wumi_health/features/lab/providers/lab_inbox_provider.dart';
import 'package:wumi_health/features/lab/providers/lab_order_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 05-05 — proves the LAB-02 order-detail (Composition ②) at the logic +
// render layer (the LabOrderRepository is mocked with mocktail; no live Supabase):
//   • LabOrderDetail parses the api_get_lab_order_detail jsonb (reason 🔓 + age/sex,
//     D5-32/33) and is defensive on absent fields.
//   • The screen renders the MINIMAL pre-claim view (App-ID · test · priority + a big
//     Accept + "details unlock"; NO reason, NO age/sex — D5-31) for an unaccepted
//     inbox row, and the POST-CLAIM revealed view (Accepted-by-you + decrypted reason
//     + age/sex + Enter results / hold / reject) once the audited open succeeds.

class _MockLabOrderRepository extends Mock implements LabOrderRepository {}

/// Stands in for the keepAlive realtime inbox notifier every ACTION on the detail
/// screen reconciles through (`_accept` / `_reject` / `_hold` all
/// `ref.read(labInboxProvider.notifier).refresh()`).
///
/// The real notifier reaches for `supabaseClientProvider` and mounts a
/// `postgres_changes` channel; stubbing the notifier itself keeps these render
/// tests free of a Supabase fake while still letting the action paths run.
class _StubLabInbox extends LabInboxNotifier {
  int refreshCalls = 0;

  @override
  Future<LabInbox> build() async => const LabInbox.empty();

  @override
  Future<void> refresh() async => refreshCalls++;
}

void main() {
  Widget host({LabOrderRepository? repo, required Widget child}) => ProviderScope(
        overrides: [
          if (repo != null) labOrderRepositoryProvider.overrideWithValue(repo),
          labInboxProvider.overrideWith(_StubLabInbox.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: child,
        ),
      );

  /// The DEBUG-JUMP stack: `/lab/order/:id` is a TOP-LEVEL route and the debug
  /// menu enters it with `context.go`, so exactly ONE page is on the stack and
  /// there is nothing to pop. `/lab/home` is mounted as the landing marker.
  Widget routedHost({
    required LabOrderRepository repo,
    required String orderId,
    LabOrderRow? initial,
  }) {
    final router = GoRouter(
      initialLocation: RouteNames.labOrderDetailPath(orderId),
      routes: [
        GoRoute(
          path: RouteNames.labHome,
          builder: (_, _) => const Scaffold(body: Text('LAB INBOX')),
        ),
        GoRoute(
          path: RouteNames.labOrderDetail,
          builder: (_, state) => LabOrderDetailScreen(
            orderId: state.pathParameters['id'] ?? '',
            initial: initial,
          ),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        labOrderRepositoryProvider.overrideWithValue(repo),
        labInboxProvider.overrideWith(_StubLabInbox.new),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: router,
      ),
    );
  }

  group('LabOrderDetail.fromJson', () {
    test('parses the audited api_get_lab_order_detail shape', () {
      final d = LabOrderDetail.fromJson(const {
        'id': 'o1',
        'patient_app_id': 'WMI-0007',
        'code_system': 'http://loinc.org',
        'code_code': '58410-2',
        'code_display': 'CBC panel',
        'priority': 'urgent',
        'status': 'active',
        'authored_on': '2026-07-12T09:20:00Z',
        'accepted_by_org': '00000000-0000-0000-0000-0000000000fa',
        'reason': 'Rule out anemia; fatigue 2 weeks.',
        'patient_age': 42,
        'patient_sex': 'female',
      });

      expect(d.id, 'o1');
      expect(d.appIdLabel, 'WMI-0007');
      expect(d.testLabel, 'CBC panel');
      expect(d.priority, OrderPriority.urgent);
      expect(d.reasonOrNull, 'Rule out anemia; fatigue 2 weeks.');
      expect(d.patientAge, 42);
      expect(d.patientSex, 'female');
      expect(d.authoredOn, isNotNull);
    });

    test('is defensive on absent fields (dash labels, routine default)', () {
      final d = LabOrderDetail.fromJson(const {'id': 'o2'});
      expect(d.testLabel, '—');
      expect(d.appIdLabel, '—');
      expect(d.priority, OrderPriority.routine);
      expect(d.reasonOrNull, isNull);
      expect(d.patientAge, isNull);
    });

    test('reasonOrNull trims and nulls a blank reason', () {
      final blank = LabOrderDetail.fromJson(const {'id': 'o3', 'reason': '   '});
      expect(blank.reasonOrNull, isNull);
      final code = LabOrderDetail.fromJson(
          const {'id': 'o4', 'code_code': '2093-3'});
      expect(code.testLabel, '2093-3'); // falls back to the raw code
    });
  });

  group('LabOrderDetailScreen', () {
    testWidgets('pre-claim shows minimal + Accept, and hides the reason (D5-31)',
        (tester) async {
      final repo = _MockLabOrderRepository();
      const row = LabOrderRow(
        id: 'o2',
        patientAppId: 'WMI-0008',
        codeDisplay: 'Lipid panel',
        priority: OrderPriority.stat,
        status: 'active',
        accepted: false,
      );

      await tester.pumpWidget(host(
        repo: repo,
        child: const LabOrderDetailScreen(orderId: 'o2', initial: row),
      ));
      await tester.pump(); // run the post-frame _load
      await tester.pumpAndSettle();

      expect(find.text('Lipid panel'), findsOneWidget);
      expect(find.text('STAT'), findsOneWidget);
      expect(find.text('WMI-0008'), findsOneWidget);
      expect(find.text('Accept order'), findsOneWidget);
      expect(find.textContaining('Details unlock'), findsOneWidget);
      // Pre-claim MUST NOT reveal the clinical reason or the accepted chip.
      expect(find.text('Clinical reason'), findsNothing);
      expect(find.text('Accepted by you'), findsNothing);
      // A known-unaccepted row renders WITHOUT any audited read.
      verifyNever(() => repo.openDetail(any(),
          errorMessage: any(named: 'errorMessage')));
    });

    testWidgets('post-claim reveals reason + age/sex + Enter results',
        (tester) async {
      final repo = _MockLabOrderRepository();
      when(() => repo.openDetail(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const LabOrderDetail(
                id: 'o1',
                patientAppId: 'WMI-0007',
                codeDisplay: 'CBC panel',
                priority: OrderPriority.urgent,
                status: 'active',
                reason: 'Rule out anemia; fatigue 2 weeks.',
                patientAge: 42,
                patientSex: 'female',
              ));

      await tester.pumpWidget(host(
        repo: repo,
        child: const LabOrderDetailScreen(orderId: 'o1'),
      ));
      await tester.pump(); // post-frame _load → openDetail
      await tester.pumpAndSettle();

      expect(find.text('Accepted by you'), findsOneWidget);
      expect(find.text('CBC panel'), findsOneWidget);
      expect(find.textContaining('Rule out anemia'), findsOneWidget);
      expect(find.textContaining('42 yrs'), findsOneWidget);
      expect(find.text('Enter results'), findsOneWidget);
      expect(find.text('Put on hold'), findsOneWidget);
      expect(find.text('Reject…'), findsOneWidget);
      verify(() => repo.openDetail('o1',
          errorMessage: any(named: 'errorMessage'))).called(1);
    });

    testWidgets(
      'F1 — a LOSING claim with NOTHING to pop says so IN PLACE instead of '
      'popping the last page (the debug-jump `context.go` stack)',
      (tester) async {
        final repo = _MockLabOrderRepository();
        when(() => repo.accept(any(), errorMessage: any(named: 'errorMessage')))
            .thenAnswer((_) async => const LabAcceptResult(claimed: false));

        const row = LabOrderRow(
          id: 'o9',
          patientAppId: 'WMI-0009',
          codeDisplay: 'Lipid panel',
          priority: OrderPriority.routine,
          status: 'active',
          accepted: false,
        );

        await tester.pumpWidget(host(
          repo: repo,
          child: const LabOrderDetailScreen(orderId: 'o9', initial: row),
        ));
        await tester.pump();
        await tester.pumpAndSettle();

        // The premise, asserted rather than assumed: ONE page on the stack, so a
        // bare `pop()` here removes the last one.
        final navigator =
            Navigator.of(tester.element(find.byType(Scaffold).first));
        expect(navigator.canPop(), isFalse);

        await tester.tap(find.text('Accept order'));
        await tester.pumpAndSettle();

        // The screen must still BE there. Pre-fix, the unguarded pop emptied the
        // navigator — the on-device black screen — and this finder returns
        // nothing. `verify(repo.accept)` alone would pass either way.
        expect(find.byType(LabOrderDetailScreen), findsOneWidget);
        // …and it says why, in the screen's own error state (the Retry affordance
        // is what proves the error PHASE rendered, not just a stray SnackBar).
        expect(
          find.text('Another lab just accepted this order.'),
          findsWidgets,
        );
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'F1 — Reject with NOTHING to pop GOES to the lab inbox instead of '
      'emptying the navigator (the comment claimed "never the last route")',
      (tester) async {
        final repo = _MockLabOrderRepository();
        when(() => repo.openDetail(any(),
                errorMessage: any(named: 'errorMessage')))
            .thenAnswer((_) async => const LabOrderDetail(
                  id: 'o7',
                  patientAppId: 'WMI-0007',
                  codeDisplay: 'CBC panel',
                  priority: OrderPriority.routine,
                  status: 'active',
                  acceptedByOrg: 'org-1',
                ));
        when(() => repo.reject(any(), any(),
            errorMessage: any(named: 'errorMessage'))).thenAnswer((_) async {});

        await tester.pumpWidget(routedHost(repo: repo, orderId: 'o7'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('Reject…'), findsOneWidget);
        await tester.tap(find.text('Reject…'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField),
          'Specimen haemolysed on arrival',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reject order'));
        await tester.pumpAndSettle();

        verify(() => repo.reject('o7', 'Specimen haemolysed on arrival',
            errorMessage: any(named: 'errorMessage'))).called(1);
        // Landed on the inbox — NOT on an emptied navigator, and NOT stranded on
        // the stale detail of an order that is now rejected.
        expect(find.text('LAB INBOX'), findsOneWidget);
        expect(find.byType(LabOrderDetailScreen), findsNothing);
      },
    );
  });
}
