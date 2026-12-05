import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wumi_health/core/prefs/wumi_prefs.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/settings/presentation/appearance_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-09 Task 2 — proves the Appearance picker (UI-SPEC §10, D3-32,
// QUAL-04/DF-15): 3 theme swatch/preview cards + a Light/Dark/System segmented
// control, live-apply over the wired themeVariantProvider/themeModeProvider,
// selected theme card = primary border/check, and the ThemeMode now PERSISTS
// (a WumiPrefs write for kThemeMode). The REAL notifiers run over mocked
// SharedPreferences (no override) so the persist path is exercised end-to-end.

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Start with no stored prefs → variant defaults to wumiHealth, mode system.
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestApp() {
    return ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.forVariant(
          ThemeVariant.skyClinical,
          brightness: Brightness.dark,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const AppearanceScreen(),
      ),
    );
  }

  group('AppearanceScreen — UI-SPEC §10 (Plan 03-09 Task 2)', () {
    testWidgets('renders 4 theme cards + the Light/Dark/System control',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      // The 3 theme labels each render on a swatch card.
      expect(find.text(l10n.themeWumiHealth), findsOneWidget);
      expect(find.text(l10n.themeSkyClinical), findsOneWidget);
      expect(find.text(l10n.themeTealNavyGold), findsOneWidget);
      expect(find.text(l10n.themeCyanPeach), findsOneWidget);

      // The Light/Dark/System segmented control renders all three segments.
      expect(find.byType(SegmentedButton<ThemeMode>), findsOneWidget);
      expect(find.text(l10n.appearanceModeLight), findsOneWidget);
      expect(find.text(l10n.appearanceModeDark), findsOneWidget);
      expect(find.text(l10n.appearanceModeSystem), findsOneWidget);
    });

    testWidgets(
        'the default (Clinic Paper / Lagoon Ink) card shows the selected check on load',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // skyClinical is the default → its card has the filled check-circle icon.
      expect(find.byIcon(Symbols.check_circle), findsOneWidget);
      // The other two cards show the unchecked radio.
      expect(find.byIcon(Symbols.radio_button_unchecked), findsNWidgets(3));
    });

    testWidgets(
        'tapping a theme card live-applies (setVariant) + persists the variant',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      // Tap the Cyan · Peach card.
      await tester.ensureVisible(find.text(l10n.themeCyanPeach));
      await tester.tap(find.text(l10n.themeCyanPeach));
      await tester.pumpAndSettle();

      // Persisted through to WumiPrefs (the live-apply write survives restart).
      final prefs = await WumiPrefs.load();
      expect(prefs.getString(WumiPrefs.kThemeVariant),
          equals(ThemeVariant.cyanPeach.name));
    });

    testWidgets(
        'the segmented control live-applies (setMode) + PERSISTS kThemeMode',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      // Select Dark.
      await tester.ensureVisible(find.text(l10n.appearanceModeDark));
      await tester.tap(find.text(l10n.appearanceModeDark));
      await tester.pumpAndSettle();

      // The mode is persisted under kThemeMode (survives a cold restart).
      final prefs = await WumiPrefs.load();
      expect(prefs.getString(WumiPrefs.kThemeMode),
          equals(ThemeMode.dark.name));
    });

    testWidgets('the swatch preview reflects the active mode (dark)',
        (tester) async {
      // Pre-seed dark mode so the previews render in dark.
      SharedPreferences.setMockInitialValues({
        WumiPrefs.kThemeMode: ThemeMode.dark.name,
      });
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The mini preview's primary "app bar" bar uses the dark-mode primary of
      // each theme — assert Sky Clinical's dark primary swatch is present.
      const darkPrimary = AppColorTokens.skyDarkPrimary;
      final barsWithDarkPrimary = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) {
        final d = c.decoration;
        if (d is BoxDecoration) return d.color == darkPrimary;
        return c.color == darkPrimary;
      });
      expect(barsWithDarkPrimary, isNotEmpty,
          reason: 'the dark-mode primary should appear in the previews');
    });
  });
}
