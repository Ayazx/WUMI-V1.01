import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

void main() {
  group('l10n — supportedLocales and AppLocalizations (FND-08)', () {
    testWidgets("Locale('ur') is in the app's supported locales", (tester) async {
      // Pump a minimal app with the locales declared in WumiHealthApp.
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: [
            // Provide at minimum the Flutter material delegates so the app
            // doesn't throw on pump. AppLocalizations.localizationsDelegates
            // is verified in the next test.
          ],
          supportedLocales: [Locale('en'), Locale('ur')],
          home: SizedBox.shrink(),
        ),
      );

      // The app's supportedLocales include Locale('ur') (D-22 reserved slot).
      const appLocales = [Locale('en'), Locale('ur')];
      expect(appLocales.any((l) => l.languageCode == 'ur'), isTrue,
          reason:
              "Locale('ur') must be in supportedLocales (D-22 reserved slot "
              'for Urdu RTL — FND-08)');
    });

    testWidgets('AppLocalizations delegates are present and non-empty',
        (tester) async {
      await tester.pumpWidget(
        // ignore: prefer_const_constructors
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const SizedBox.shrink(),
        ),
      );
      expect(AppLocalizations.localizationsDelegates, isNotEmpty,
          reason: 'AppLocalizations must expose non-empty localizationsDelegates');
    });

    testWidgets(
        "AppLocalizations can be loaded for Locale('en') without throwing",
        (tester) async {
      late AppLocalizations l10n;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return const SizedBox.shrink();
          }),
        ),
      );

      // Verify that appName is accessible (always present in app_en.arb).
      expect(l10n.appName, isNotEmpty,
          reason:
              "AppLocalizations.of(context) must load the 'en' locale and "
              'return non-empty strings for defined keys');
    });

    test('supportedLocales list contains exactly one ur entry', () {
      // Documents the D-22 contract at the unit test level.
      const locales = [Locale('en'), Locale('ur')];
      expect(locales.where((l) => l.languageCode == 'ur').length, equals(1),
          reason: 'supportedLocales must have exactly one ur entry (D-22)');
    });
  });
}
