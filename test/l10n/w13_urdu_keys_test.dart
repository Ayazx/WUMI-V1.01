import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/app.dart';

/// Gate (master prompt §12): every wave-13 string has an Urdu translation, with
/// the same placeholders, so no wave-13 screen falls back to English on an Urdu device.
void main() {
  final en = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>;
  final ur = jsonDecode(File('lib/l10n/app_ur.arb').readAsStringSync()) as Map<String, dynamic>;
  final keys = en.keys.where((k) => k.startsWith('w13')).toList();

  test('Urdu is held back from the advertised locales until the whole app is translated', () {
    expect(kAppSupportedLocales.map((l) => l.languageCode), isNot(contains('ur')));
    expect(kAppSupportedLocales.map((l) => l.languageCode), contains('en'));
  });

  test('wave-13 keys exist', () => expect(keys.length, greaterThan(300)));

  test('every wave-13 key has a non-empty Urdu translation', () {
    final missing = [for (final k in keys) if ((ur[k] as String?)?.trim().isEmpty ?? true) k];
    expect(missing, isEmpty);
  });

  test('Urdu keeps the same placeholders', () {
    final ph = RegExp(r'\{(\w+)\}');
    for (final k in keys) {
      Set<String> names(String s) => {for (final m in ph.allMatches(s)) m.group(1)!};
      expect(names(ur[k] as String), names(en[k] as String), reason: k);
    }
  });

  test('app_ur.arb carries no key the template lacks', () {
    expect(ur.keys.where((k) => k != '@@locale' && !en.containsKey(k)), isEmpty);
  });
}
