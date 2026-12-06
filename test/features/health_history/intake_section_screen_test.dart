import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/health_history/presentation/health_history_screens.dart';
import 'package:wumi_health/features/onboarding/data/w13_rpc.dart';

import '../onboarding/w13_test_harness.dart';

Map<String, dynamic> _intake() => {
      'patient_id': 'p1',
      'acting_as': 'self',
      'sections': [
        {'key': 'allergies', 'status': 'not_started', 'version': 0, 'payload': {'answers': {}, 'items': []}, 'locked_items': [
          {'table': 'allergy_intolerances', 'row_id': 'r1', 'summary': 'Sulfa · rash', 'verification_status': 'confirmed', 'protected': false},
        ]},
      ],
    };

void main() {
  testWidgets('an allergy is added, checked locally, and saved with the section version', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rpc = FakeRpc({
      'api_get_my_intake': (p) => _intake(),
      'api_save_intake_section': (p) => {'section': 'allergies', 'status': 'completed', 'version': 1},
    });
    final router = GoRouter(initialLocation: '/hh', routes: [
      GoRoute(path: RouteNames.healthHistory, builder: (_, _) => const Text('overview')),
      GoRoute(path: '/hh', builder: (_, _) => const IntakeSectionScreen(sectionKey: 'allergies')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(w13App(
      routes: const [],
      initialLocation: '',
      router: router,
      overrides: [w13RpcCallerProvider.overrideWithValue(rpc.call)],
    ));
    await tester.pumpAndSettle();

    // Clinician-checked rows are shown read-only.
    expect(find.text('Sulfa · rash'), findsOneWidget);

    // Saving with no answer: the client validator points at the status field, nothing is sent.
    await tester.tap(find.byKey(const Key('hh_save')));
    await tester.pumpAndSettle();
    expect(rpc.paramsOf('api_save_intake_section'), isEmpty);

    await tester.tap(find.text("Yes, I'll list them"));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hh_addItem')));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byKey(const Key('hh_field_display')), matching: find.byType(TextFormField)), 'Penicillin');
    await tester.tap(find.text('A medicine'));
    await tester.tap(find.text('Rash'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hh_itemDone')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hh_item_0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('hh_save')));
    await tester.pumpAndSettle();

    final p = rpc.paramsOf('api_save_intake_section').single;
    expect(p['p_section'], 'allergies');
    expect(p['p_base_version'], 0);
    expect(p['p_payload'], {
      'answers': {'status': 'has_items'},
      'items': [
        {'display': 'Penicillin', 'category': 'medication', 'reaction': 'rash'},
      ],
      'complete': true,
    });
    expect(find.text('overview'), findsOneWidget, reason: 'a deep-linked section returns to the overview');
  });
}
