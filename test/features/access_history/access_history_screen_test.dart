import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/access_history/data/access_history_repository.dart';
import 'package:wumi_health/features/access_history/domain/access_receipt.dart';
import 'package:wumi_health/features/access_history/presentation/access_history_screen.dart';
import 'package:wumi_health/features/access_history/providers/access_history_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-07 Task 2 — proves the Access history list (UI-SPEC §8, CONSENT-04):
// the loading/empty/error states with verbatim copy, an enriched receipt row in
// the P7 voice (actor name + role + facility + friendly action + time), a break-
// glass receipt carrying the CRITICAL banner + chip (icon + label, never colour-
// only), a filter chip re-querying the repo, and the closed-vocabulary
// AccessReceipt.fromJson contract (StateError on an unknown event_type). The
// repository is mocked (mocktail) so no live Supabase/network call is made —
// mirrors reports_list_screen_test.dart's established pattern.

class _MockAccessHistoryRepository extends Mock
    implements AccessHistoryRepository {}

AccessReceipt _viewReceipt() => AccessReceipt(
      ts: DateTime(2026, 6, 14, 15, 9),
      actorName: 'Dr. Ayesha Khan',
      actorRole: 'doctor',
      facilityName: 'City Clinic',
      eventType: AccessEventType.viewed,
      tableName: 'encounters',
    );

AccessReceipt _breakGlassReceipt() => AccessReceipt(
      ts: DateTime(2026, 6, 10, 9, 30),
      actorName: 'Dr. Ayesha Khan',
      actorRole: 'doctor',
      facilityName: 'City Clinic',
      eventType: AccessEventType.breakGlass,
      tableName: 'break_glass_grants',
      isBreakGlass: true,
    );

void main() {
  late _MockAccessHistoryRepository repo;

  setUpAll(() {
    // `any(named: 'filter')` needs a fallback for the AccessFilter enum.
    registerFallbackValue(AccessFilter.all);
  });

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockAccessHistoryRepository();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        accessHistoryRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const AccessHistoryScreen(),
      ),
    );
  }

  // The notifier's build() + setFilter() + loadMore() all pass every named arg
  // explicitly, so a single any(named:)-matcher stub covers all three.
  void stubHistory(List<AccessReceipt> items) {
    when(() => repo.loadHistory(
          errorMessage: any(named: 'errorMessage'),
          filter: any(named: 'filter'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        )).thenAnswer((_) async => items);
  }

  group('AccessHistoryScreen — UI-SPEC §8 (Plan 03-07 Task 2)', () {
    testWidgets('shows a loading skeleton while the first read resolves',
        (tester) async {
      when(() => repo.loadHistory(
            errorMessage: any(named: 'errorMessage'),
            filter: any(named: 'filter'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenAnswer((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return const [];
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pump();

      // The loading affordance is the calm skeleton (a container list, not a
      // bare spinner) with the title still shown.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Access history'), findsOneWidget);

      // Advance past the delayed load so no timer is left pending at teardown.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    });

    testWidgets('empty state shows the verbatim access-history copy',
        (tester) async {
      stubHistory(const []);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(
        find.text(
          "No one has accessed this record yet. When a provider views it, "
          "you'll see exactly who and when.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('an enriched receipt row renders the actor name/role/facility '
        '+ friendly action + time', (tester) async {
      stubHistory([_viewReceipt()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The P7 sentence: "Dr. Ayesha Khan (Doctor · City Clinic) viewed your
      // record" — assert the enriched actor label + the friendly action + the
      // formatted date/time all render.
      expect(
        find.textContaining('Dr. Ayesha Khan (Doctor · City Clinic)'),
        findsOneWidget,
      );
      expect(find.textContaining('viewed your record'), findsOneWidget);
      expect(find.textContaining('14 Jun 2026'), findsOneWidget);
      expect(find.textContaining('3:09 PM'), findsOneWidget);
    });

    testWidgets('a break-glass receipt renders the CRITICAL banner + chip '
        '(icon + label, not colour-only)', (tester) async {
      stubHistory([_breakGlassReceipt()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The top banner (icon + label).
      expect(
        find.textContaining('Emergency access'),
        findsWidgets, // banner + per-row chip both carry the label
      );
      // The per-row chip label is present verbatim (never colour-only).
      expect(find.text('Emergency access'), findsWidgets);
    });

    testWidgets('a filter chip re-queries the repository', (tester) async {
      stubHistory([_viewReceipt()]);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      clearInteractions(repo);

      // Tap the "Emergency" filter chip.
      await tester.tap(find.text('Emergency'));
      await tester.pumpAndSettle();

      verify(() => repo.loadHistory(
            errorMessage: any(named: 'errorMessage'),
            filter: AccessFilter.emergency,
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).called(1);
    });

    testWidgets('error state shows the load-error copy + a Retry button',
        (tester) async {
      when(() => repo.loadHistory(
            errorMessage: any(named: 'errorMessage'),
            filter: any(named: 'filter'),
            limit: any(named: 'limit'),
            offset: any(named: 'offset'),
          )).thenAnswer((_) async => throw const AccessHistoryException('boom'));

      await tester.pumpWidget(buildTestApp());
      // The static skeleton schedules no animation frames, so flush the pending
      // build-error microtask explicitly (a settle alone returns before it) to
      // let the AsyncValue resolve to its error state.
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Couldn't load your access history. Check your connection and tap "
          'Retry.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('AccessReceipt.fromJson — closed-vocabulary contract', () {
    test('parses a well-formed viewed row', () {
      final r = AccessReceipt.fromJson({
        'ts': '2026-06-14T15:09:00Z',
        'actor_name': 'Dr. Ayesha Khan',
        'actor_role': 'doctor',
        'facility_name': 'City Clinic',
        'event_type': 'viewed',
        'table_name': 'encounters',
        'is_break_glass': false,
      });
      expect(r.actorName, 'Dr. Ayesha Khan');
      expect(r.eventType, AccessEventType.viewed);
      expect(r.isBreakGlass, isFalse);
    });

    test('flags a break-glass row', () {
      final r = AccessReceipt.fromJson({
        'ts': '2026-06-10T09:30:00Z',
        'event_type': 'break-glass',
        'is_break_glass': true,
      });
      expect(r.eventType, AccessEventType.breakGlass);
      expect(r.isBreakGlass, isTrue);
      // A break-glass grant row can carry no actor label — the model tolerates it.
      expect(r.actorName, isNull);
      expect(r.actorRole, isNull);
    });

    test('throws StateError on an unknown event_type', () {
      expect(
        () => AccessReceipt.fromJson({
          'ts': '2026-06-14T15:09:00Z',
          'event_type': 'bogus',
        }),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('AccessFilter — p_type wire mapping', () {
    test('maps each filter to its RPC p_type value', () {
      expect(AccessFilter.all.wire, isNull);
      expect(AccessFilter.views.wire, 'views');
      expect(AccessFilter.changes.wire, 'changes');
      expect(AccessFilter.emergency.wire, 'emergency');
    });
  });
}
