import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/onboarding/data/onboarding_repository.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';
import 'package:wumi_health/features/onboarding/presentation/onboarding_home_card.dart';
import 'package:wumi_health/features/onboarding/presentation/welcome_screen.dart';
import 'package:wumi_health/features/onboarding/providers/onboarding_providers.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

import 'w13_test_harness.dart';

Map<String, dynamic> stateJson(String nextStep, {int version = 1}) => {
      'status': 'in_progress',
      'next_step': nextStep,
      'version': version,
      'has_patient_row': true,
      'has_minimum_identity': false,
    };

class _State extends OnboardingStateNotifier {
  _State(this.initial);
  final OnboardingState? initial;
  @override
  Future<OnboardingState?> build() async => initial;
}

void main() {
  group('OnboardingState', () {
    test('maps every unfinished next_step to a welcome slug', () {
      for (final step in OnboardingHomeCard.unfinishedSteps) {
        final s = OnboardingState.fromJson(stateJson(step));
        expect(s.isDone, isFalse, reason: step);
        expect(s.slug, kWelcomeSlugByStep[step], reason: step);
        expect(WelcomeScreen.steps, contains(s.slug), reason: step);
      }
    });

    test('an unknown next_step from a newer server is treated as done', () {
      final s = OnboardingState.fromJson(stateJson('some_future_step'));
      expect(s.isDone, isTrue);
      expect(s.slug, isNull);
    });

    test('identifier normalisation keeps 13 digits only', () {
      expect(normalizeIdentifier('35202-1234567-1'), '3520212345671');
      expect(normalizeIdentifier('12345'), isNull);
    });
  });

  group('firstRunRedirect', () {
    final unfinished = AsyncValue<OnboardingState?>.data(OnboardingState.fromJson(stateJson('find_record')));
    test('redirects an unfinished patient to their step', () {
      expect(firstRunRedirect(unfinished, const AsyncData(false)), '/patient/welcome/find');
    });
    test('does not redirect after "Not now"', () {
      expect(firstRunRedirect(unfinished, const AsyncData(true)), isNull);
    });
    test('does not redirect while either read is loading or has failed', () {
      expect(firstRunRedirect(const AsyncLoading(), const AsyncData(false)), isNull);
      expect(firstRunRedirect(unfinished, const AsyncLoading()), isNull);
      expect(
        firstRunRedirect(const AsyncError<OnboardingState?>(W13Failure('request_failed'), StackTrace.empty),
            const AsyncData(false)),
        isNull,
      );
    });
    test('does not redirect a finished patient', () {
      expect(firstRunRedirect(AsyncData(OnboardingState.fromJson(stateJson('done'))), const AsyncData(false)), isNull);
    });
  });

  test('wave-13 routes mirror the web paths', () {
    expect(RouteNames.welcome, '/patient/welcome');
    expect(RouteNames.welcomeStepPath('find'), '/patient/welcome/find');
    expect(RouteNames.healthHistorySectionPath('allergies'), '/patient/health-history/allergies');
    expect(RouteNames.findCare, '/patient/find-care');
    expect(RouteNames.practitionerProfilePath('dr a'), '/patient/find-care/doctors/dr%20a');
    expect(RouteNames.labSearch, '/patient/lab-tests');
    expect(RouteNames.patientLabProfilePath('city-lab'), '/patient/lab-tests/labs/city-lab');
    expect(RouteNames.practiceOnboarding, '/practice/setup');
    expect(RouteNames.practiceOnboardingStatus, '/practice/setup/status');
  });

  test('the home card has copy for every unfinished step', () {
    final l = lookupAppLocalizations(const Locale('en'));
    for (final step in OnboardingHomeCard.unfinishedSteps) {
      final (title, body, action) = OnboardingHomeCard.cardCopy(l, step);
      expect([title, body, action].every((s) => s.isNotEmpty), isTrue, reason: step);
    }
  });

  testWidgets('answering the branch question saves it and moves to the next step', (tester) async {
    final rpc = FakeRpc({
      'api_set_onboarding_answer': (p) => stateJson('find_record', version: 2),
    });
    final router = GoRouter(
      initialLocation: RouteNames.welcomeStepPath('question'),
      routes: [
        GoRoute(
          path: RouteNames.welcomeStep,
          builder: (_, s) => WelcomeScreen(key: ValueKey(s.uri.toString()), step: s.pathParameters['step']!),
        ),
        GoRoute(path: RouteNames.patientHome, builder: (_, _) => const Text('home')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(w13App(
      routes: const [],
      initialLocation: '',
      router: router,
      overrides: [
        w13RpcCallerProvider.overrideWithValue(rpc.call),
        onboardingStateProvider.overrideWith(() => _State(OnboardingState.fromJson(stateJson('answer_entry_question')))),
      ],
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('welcome_answer_visited_before')));
    await tester.pumpAndSettle();

    final sent = rpc.paramsOf('api_set_onboarding_answer').single;
    expect(sent['p_entry_answer'], 'visited_before');
    expect(sent['p_base_version'], 1);
    expect(sent['p_request_id'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(router.routeInformationProvider.value.uri.path, '/patient/welcome/find');
    expect(find.byKey(const Key('welcome_identifierField')), findsOneWidget);
  });

  testWidgets('a refusal is shown as plain language, not a code', (tester) async {
    final rpc = FakeRpc({
      'api_set_onboarding_answer': (p) => throw const W13Failure('rate_limited'),
    });
    await tester.pumpWidget(w13App(
      routes: [
        GoRoute(path: '/w', builder: (_, _) => const WelcomeScreen(step: 'question')),
      ],
      initialLocation: '/w',
      overrides: [
        w13RpcCallerProvider.overrideWithValue(rpc.call),
        onboardingStateProvider.overrideWith(() => _State(OnboardingState.fromJson(stateJson('answer_entry_question')))),
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('welcome_answer_never_visited')));
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.w13ErrRateLimited), findsOneWidget);
    expect(find.textContaining('rate_limited'), findsNothing);
  });
}
