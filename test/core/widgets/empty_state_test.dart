// ════════════════════════════════════════════════════════════════════════════
// EMPTY STATE — the ONE shared "nothing here" panel (UI-coherency batch misc-3).
// ════════════════════════════════════════════════════════════════════════════
// `EmptyState` replaced five per-file copies that had already drifted apart
// (48dp vs 40dp glyphs, md/sm vs sm/xs gaps, tonal vs full-weight actions).
// This pins the ONE composition so a future copy cannot quietly reintroduce a
// sixth.
//
// Proves:
//   • title, body and the action label all render,
//   • the action really fires,
//   • an action-less / body-less empty renders neither,
//   • nothing truncates and nothing overflows on a 360dp phone.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/empty_state.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  // A real 360x800 phone surface. The test binding's default is 800x600 — wider
  // than any Android device, which is precisely how width defects ship behind a
  // green suite.
  void surface(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: const [Locale('en')],
    home: Scaffold(body: child),
  );

  testWidgets('renders title, body and a working tonal action', (tester) async {
    surface(tester);
    var tapped = 0;

    await tester.pumpWidget(
      host(
        EmptyState(
          icon: Symbols.event_busy,
          title: 'No free times',
          body: 'This clinic publishes nothing that day.',
          action: (label: 'Try the next free day', onPressed: () => tapped++),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('No free times'), findsOneWidget);
    expect(
      find.text('This clinic publishes nothing that day.'),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsOneWidget);

    await tester.tap(find.text('Try the next free day'));
    expect(tapped, 1);
  });

  testWidgets('omits the body and the action when the caller has neither', (
    tester,
  ) async {
    surface(tester);

    await tester.pumpWidget(
      host(const EmptyState(icon: Symbols.search_off, title: 'Nothing yet')),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Nothing yet'), findsOneWidget);
    // No empty frame, no dead button.
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a long title and body WRAP rather than truncate', (
    tester,
  ) async {
    surface(tester);
    const title = 'No doctor at this clinic publishes bookable hours right now';

    await tester.pumpWidget(
      host(
        const EmptyState(
          icon: Symbols.person_off,
          title: title,
          body:
              'Try another clinic, or search by doctor instead — the same '
              'appointment can usually be found somewhere nearby.',
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final rendered = tester.widget<Text>(find.text(title));
    expect(rendered.maxLines, isNull);
    expect(rendered.overflow, isNull);
    // It really did use more than one line.
    expect(tester.getSize(find.text(title)).height, greaterThan(30));
  });
}
