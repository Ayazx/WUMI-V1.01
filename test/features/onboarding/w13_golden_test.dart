import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/features/find_care/presentation/find_care_screens.dart';
import 'package:wumi_health/features/onboarding/data/onboarding_repository.dart';
import 'package:wumi_health/features/onboarding/presentation/welcome_screen.dart';
import 'package:wumi_health/features/onboarding/providers/onboarding_providers.dart';

import 'w13_test_harness.dart';

/// Golden gate (master prompt §12): the branch question and the emergency
/// screen, light and dark, LTR (English) and RTL (Urdu).
///
/// The committed goldens use the test font (layout, direction, colour and
/// spacing; glyphs render as boxes), which is stable across machines.
/// `--dart-define=W13_REVIEW_DIR=<dir>` instead loads the app's real fonts plus
/// an Arabic-script fallback and writes PNGs for human review (no comparison).
const String _reviewDir = String.fromEnvironment('W13_REVIEW_DIR');

class _State extends OnboardingStateNotifier {
  @override
  Future<OnboardingState?> build() async =>
      OnboardingState.fromJson({'next_step': 'answer_entry_question', 'version': 1});
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final bytes = File(p).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _loadReviewFonts() async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  final pubCache = Platform.environment['PUB_CACHE'] ?? '${Platform.environment['HOME']}/.pub-cache';
  final symbols = Directory('$pubCache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .firstWhere((d) => d.path.contains('material_symbols_icons-'));
  await _loadFont('Geist', ['assets/fonts/Geist.ttf']);
  await _loadFont('Figtree', ['assets/fonts/Figtree.ttf']);
  await _loadFont('Inter', ['assets/fonts/Inter.ttf']);
  await _loadFont('Noto Sans', ['assets/fonts/NotoSans.ttf']);
  await _loadFont('Noto Naskh Arabic', ['$flutterRoot/engine/src/flutter/txt/third_party/fonts/NotoNaskhArabic-Regular.ttf']);
  await _loadFont('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  await _loadFont('packages/material_symbols_icons/MaterialSymbolsOutlined',
      ['${symbols.path}/lib/fonts/MaterialSymbolsOutlined.ttf']);
}

Future<void> _shoot(WidgetTester tester, GlobalKey key, String name) async {
  if (_reviewDir.isEmpty) {
    await expectLater(find.byKey(key), matchesGoldenFile('goldens/$name.png'));
    return;
  }
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_reviewDir).create(recursive: true);
    await File('$_reviewDir/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    if (_reviewDir.isNotEmpty) await _loadReviewFonts();
  });

  const contacts = [
    {'label': 'Rescue 1122', 'number': '1122', 'jurisdiction': 'Punjab (all districts)'},
    {'label': 'Edhi', 'number': '115', 'jurisdiction': 'Nationwide'},
  ];

  for (final brightness in Brightness.values) {
    for (final locale in const [Locale('en'), Locale('ur')]) {
      final dir = locale.languageCode == 'ur' ? 'rtl' : 'ltr';
      final suffix = '${brightness.name}_$dir';

      Future<GlobalKey> pump(WidgetTester tester, Widget screen) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: w13App(
            routes: [GoRoute(path: '/g', builder: (_, _) => screen)],
            initialLocation: '/g',
            locale: locale,
            brightness: brightness,
            overrides: [onboardingStateProvider.overrideWith(_State.new)],
            // Arabic-script fallback for the review renders only (devices use the system font).
            fontFallback: _reviewDir.isEmpty ? null : const ['Noto Naskh Arabic'],
          ),
        ));
        await tester.pumpAndSettle();
        return key;
      }

      testWidgets('branch question, $suffix', (tester) async {
        final key = await pump(tester, const WelcomeScreen(step: 'question'));
        expect(Directionality.of(tester.element(find.byType(WelcomeScreen))),
            dir == 'rtl' ? TextDirection.rtl : TextDirection.ltr);
        await _shoot(tester, key, 'branch_question_$suffix');
      });

      testWidgets('emergency screen, $suffix', (tester) async {
        final key = await pump(tester, const EmergencyCareView(contacts: contacts));
        await _shoot(tester, key, 'emergency_$suffix');
      });
    }
  }
}
