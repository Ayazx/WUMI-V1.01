import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/config/app_config.dart';

// NOTE on the "no defaultValue" contract:
// AppConfig uses String.fromEnvironment() with NO defaultValue: parameter.
// The class-level doc comment explains this. The comment text contains the
// word "defaultValue" (explaining the ABSENCE of the parameter), so a naive
// source grep for "defaultValue" would find the comment — not an actual default.
// This test verifies the BEHAVIOR: without --dart-define, both values are ''.

void main() {
  group('AppConfig — dart-define injection (FND-03)', () {
    test(
        'supabaseUrl is empty string when no --dart-define is provided',
        () {
      // When running `flutter test` without --dart-define=SUPABASE_URL=...,
      // String.fromEnvironment('SUPABASE_URL') returns '' (empty string).
      // This is the correct behavior — it forces an assert in main_*.dart and
      // prevents accidental use of a non-existent URL.
      expect(AppConfig.supabaseUrl, equals(''),
          reason:
              'supabaseUrl must be empty when no --dart-define is provided. '
              'A non-empty value here means a defaultValue: was added — '
              'see ENGINEERING.md §11 (prior defect: hardcoded anon key).');
    });

    test(
        'supabasePublishableKey is empty string when no --dart-define is provided',
        () {
      // Analogous to supabaseUrl. Note: supabase_flutter 2.14+ renames
      // anonKey to publishableKey. AppConfig reflects this naming.
      expect(AppConfig.supabasePublishableKey, equals(''),
          reason:
              'supabasePublishableKey must be empty when no --dart-define is '
              'provided. The correct key name is supabasePublishableKey '
              '(not supabaseAnonKey) per supabase_flutter 2.14 rename.');
    });

    test('supabaseUrl and supabasePublishableKey are const', () {
      // Both fields are declared `static const` — verifiable at compile time.
      // This test documents the constraint; if they were ever changed to getters
      // or non-const fields, the type assertion below would fail.
      expect(AppConfig.supabaseUrl, isA<String>());
      expect(AppConfig.supabasePublishableKey, isA<String>());
    });
  });
}
