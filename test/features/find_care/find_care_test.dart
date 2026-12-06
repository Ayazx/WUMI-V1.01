import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/find_care/data/find_care_repository.dart';
import 'package:wumi_health/features/find_care/presentation/find_care_screens.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

import '../onboarding/w13_test_harness.dart';

const _contacts = [
  {'label': 'Rescue 1122', 'number': '1122', 'jurisdiction': 'Punjab (all districts)'},
  {'label': 'Edhi', 'number': '115', 'jurisdiction': 'Nationwide'},
];

Map<String, dynamic> _config() => {
      'ai_enabled': false,
      'red_flags': [
        {'code': 'chest_pain', 'label': 'Chest pain or pressure'},
        {'code': 'stroke_signs', 'label': 'Face drooping or slurred speech'},
      ],
      'categories': [
        {'key': 'teeth_gums', 'label': 'Toothache, gums or mouth', 'care_setting': 'dentist'},
      ],
      'questions': [
        {'id': 'duration', 'label': 'How long has it been?', 'answer_type': 'single_choice', 'options': [
          {'value': 'days_1_3', 'label': '1 to 3 days'},
        ]},
      ],
      'emergency_contacts': _contacts,
    };

void main() {
  testWidgets('a warning sign ends in the emergency screen with call buttons and no booking', (tester) async {
    final rpc = FakeRpc({
      'api_get_symptom_navigator_config': (p) => _config(),
      'api_start_symptom_navigation': (p) => {
            'session_id': 's1',
            'gate': 'emergency',
            'emergency': {'contacts': _contacts, 'instruction': 'Go now.'},
          },
    });
    await tester.pumpWidget(w13App(
      routes: [GoRoute(path: '/fc', builder: (_, _) => const FindCareScreen())],
      initialLocation: '/fc',
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fc_flag_chest_pain')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fc_redFlagsContinue')));
    await tester.pumpAndSettle();

    expect(rpc.paramsOf('api_start_symptom_navigation').single['p_red_flags'], ['chest_pain']);
    expect(find.byType(EmergencyCareView), findsOneWidget);
    expect(find.byKey(const Key('fc_call_1122')), findsOneWidget);
    expect(find.byKey(const Key('fc_call_115')), findsOneWidget);
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.w13FcBookTitle), findsNothing);
    expect(find.byKey(const Key('fc_browseDirectory')), findsNothing);
    expect(rpc.paramsOf('api_submit_symptom_answers'), isEmpty);
  });

  testWidgets('a dental answer leads to dentists in the directory', (tester) async {
    final rpc = FakeRpc({
      'api_get_symptom_navigator_config': (p) => _config(),
      'api_start_symptom_navigation': (p) => {'session_id': 's1', 'gate': 'clear'},
      'api_submit_symptom_answers': (p) => (p['p_payload'] as Map).containsKey('category_key')
          ? {'next_questions': ['duration'], 'done': false}
          : {'next_questions': [], 'done': true},
      'api_finalize_symptom_navigation': (p) => {
            'urgency': 'routine',
            'care_setting': 'dentist',
            'specialty_codes': [{'code': 'family-dentistry', 'display': 'Family Dentistry'}],
            'disclaimer_key': 'guidance_not_diagnosis',
          },
      'api_public_search_care': (p) => {'items': [], 'next_cursor': null},
    });
    final router = GoRouter(initialLocation: '/fc', routes: [
      GoRoute(path: '/fc', builder: (_, _) => const FindCareScreen()),
      GoRoute(
        path: RouteNames.findCareResults,
        builder: (_, s) => CareResultsScreen(
          specialtyCode: s.uri.queryParameters['specialty'],
          kind: s.uri.queryParameters['kind'],
        ),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(w13App(
      routes: const [],
      initialLocation: '',
      router: router,
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fc_redFlagsContinue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fc_cat_teeth_gums')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 to 3 days'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fc_disclaimer')), findsOneWidget);
    await tester.tap(find.byKey(const Key('fc_spec_family-dentistry')));
    await tester.pumpAndSettle();

    final search = rpc.paramsOf('api_public_search_care').single;
    expect(search['p_specialty_code'], 'family-dentistry');
    expect(search['p_kind'], 'dentist');
  });

  testWidgets('the directory shows "coming soon" when the flag is off', (tester) async {
    final rpc = FakeRpc({'api_public_search_care': (p) => throw const W13Failure('feature_disabled')});
    await tester.pumpWidget(w13App(
      routes: [GoRoute(path: '/r', builder: (_, _) => const CareResultsScreen())],
      initialLocation: '/r',
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l.w13FcComingSoonTitle), findsOneWidget);
  });

  test('fees format as rupees', () {
    expect(formatFee({'amount_minor': 150000, 'currency': 'PKR'}), 'Rs 1,500');
    expect(formatFee(null), isNull);
  });
}
