import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/consent/data/record_sharing_repository.dart';
import 'package:wumi_health/features/consent/presentation/widgets/per_item_share_action.dart';
import 'package:wumi_health/features/consent/providers/record_sharing_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 04-09 Task 2 — the per-item record-sharing actions (UI-SPEC §10):
//   * REVEAL ("Share with my provider") applies directly (non-destructive).
//   * HIDE ("Hide from providers") is destructive → shows the care-safety confirm
//     BEFORE calling the RPC; "Keep visible" cancels without a call.

class _MockRepo extends Mock implements RecordSharingRepository {}

void main() {
  late _MockRepo repo;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockRepo();
    when(() => repo.hideFromProviders(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async {});
    when(() => repo.revealToProviders(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async {});
  });

  Widget app(PerItemShareMode mode) => ProviderScope(
        overrides: [recordSharingRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: Scaffold(
            body: PerItemShareAction(
              mode: mode,
              resourceType: 'observation',
              resourceId: '00000000-0000-0000-0000-0000000000aa',
            ),
          ),
        ),
      );

  testWidgets('reveal applies directly and shows the shared copy', (tester) async {
    await tester.pumpWidget(app(PerItemShareMode.reveal));
    await tester.tap(find.text('Share with my provider'));
    await tester.pumpAndSettle();

    verify(() => repo.revealToProviders(
          resourceType: 'observation',
          resourceId: '00000000-0000-0000-0000-0000000000aa',
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);
    expect(find.textContaining('Shared.'), findsOneWidget);
  });

  testWidgets('hide is destructive — confirm THEN hide', (tester) async {
    await tester.pumpWidget(app(PerItemShareMode.hide));
    await tester.tap(find.text('Hide from providers'));
    await tester.pumpAndSettle();

    // The care-safety confirm appears BEFORE any RPC.
    expect(find.text('Hide from providers?'), findsOneWidget);
    verifyNever(() => repo.hideFromProviders(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));

    await tester.tap(find.text('Hide')); // confirm
    await tester.pumpAndSettle();

    verify(() => repo.hideFromProviders(
          resourceType: 'observation',
          resourceId: '00000000-0000-0000-0000-0000000000aa',
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);
    expect(find.textContaining('Hidden.'), findsOneWidget);
  });

  testWidgets('hide confirm — Keep visible cancels without a call', (tester) async {
    await tester.pumpWidget(app(PerItemShareMode.hide));
    await tester.tap(find.text('Hide from providers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep visible'));
    await tester.pumpAndSettle();

    verifyNever(() => repo.hideFromProviders(
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          errorMessage: any(named: 'errorMessage'),
          notFoundMessage: any(named: 'notFoundMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));
  });
}
