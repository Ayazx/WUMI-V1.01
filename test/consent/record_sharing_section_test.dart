import 'package:wumi_health/core/auth/account_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/consent/data/record_sharing_repository.dart';
import 'package:wumi_health/features/consent/domain/record_sharing.dart';
import 'package:wumi_health/features/consent/presentation/record_sharing_section.dart';
import 'package:wumi_health/features/consent/providers/record_sharing_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 04-09 Task 2 — proves the patient Record-sharing section (UI-SPEC §10,
// approved comp ⑩): two selectable posture option-cards + the Vault-hidden row,
// and the STEP-UP-gated posture change (the change routes through the AUTH-07
// password prompt BEFORE the RPC — never a bare RPC call). The repository is
// mocked (mocktail) so no live Supabase is hit; the RLS deny is the real boundary.

class _FixtureActor extends LocalAccountId {
  @override
  String? build() => 'first';
}

class _MockRepo extends Mock implements RecordSharingRepository {}

void main() {
  late _MockRepo repo;

  setUpAll(() => registerFallbackValue(RecordSharingPosture.private));

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockRepo();
    when(() => repo.loadPosture())
        .thenAnswer((_) async => RecordSharingPosture.private);
    when(() => repo.setPosture(
          any(),
          stepUpPassword: any(named: 'stepUpPassword'),
          errorMessage: any(named: 'errorMessage'),
          stepUpFailedMessage: any(named: 'stepUpFailedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenAnswer((_) async {});
  });

  Widget app() => ProviderScope(
        overrides: [
        localAccountIdProvider.overrideWith(_FixtureActor.new),recordSharingRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const RecordSharingSection(),
        ),
      );

  Future<void> pickOpen(WidgetTester tester, {required String password}) async {
    await tester.tap(find.text('Open to my providers'));
    await tester.pumpAndSettle();
    // The AUTH-07 step-up prompt must appear BEFORE any RPC.
    expect(find.text("Confirm it's you"), findsOneWidget);
    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
  }

  testWidgets('renders both posture option-cards + the Vault-hidden row (comp ⑩)',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Private'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('Open to my providers'), findsOneWidget);
    expect(
      find.textContaining("Providers see only what you've granted"),
      findsOneWidget,
    );
    expect(
      find.textContaining('can see your whole record'),
      findsOneWidget,
    );
    expect(find.text('Vault stays hidden in both'), findsOneWidget);
  });

  testWidgets('changing to Open invokes the step-up gate THEN calls setPosture(open)',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await pickOpen(tester, password: 'hunter2');

    // The RPC is called with the Open posture + the step-up password captured
    // by the prompt (the posture change is never a bare RPC call).
    verify(() => repo.setPosture(
          RecordSharingPosture.open,
          stepUpPassword: 'hunter2',
          errorMessage: any(named: 'errorMessage'),
          stepUpFailedMessage: any(named: 'stepUpFailedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).called(1);
    expect(find.text('Saved.'), findsOneWidget);
  });

  testWidgets('cancelling the step-up prompt does NOT call the RPC',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open to my providers'));
    await tester.pumpAndSettle();
    expect(find.text("Confirm it's you"), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    verifyNever(() => repo.setPosture(
          any(),
          stepUpPassword: any(named: 'stepUpPassword'),
          errorMessage: any(named: 'errorMessage'),
          stepUpFailedMessage: any(named: 'stepUpFailedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ));
  });

  testWidgets('a rejected step-up reverts the posture and shows the failure copy',
      (tester) async {
    when(() => repo.setPosture(
          any(),
          stepUpPassword: any(named: 'stepUpPassword'),
          errorMessage: any(named: 'errorMessage'),
          stepUpFailedMessage: any(named: 'stepUpFailedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        )).thenThrow(const RecordSharingException(
      "That password didn't match. Your record sharing wasn't changed.",
      stepUpFailed: true,
    ));

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await pickOpen(tester, password: 'wrong');

    expect(
      find.textContaining("didn't match"),
      findsOneWidget,
    );
    // The optimistic flip was reverted → Private stays selected (Recommended visible).
    expect(find.text('Recommended'), findsOneWidget);
  });
}
