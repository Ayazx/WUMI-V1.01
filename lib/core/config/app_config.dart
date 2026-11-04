/// Application configuration injected at build time via --dart-define-from-file.
///
/// Usage: flutter run --flavor dev --dart-define-from-file=config/dev.json
///
/// SECURITY: NO defaultValue parameters anywhere in this file.
/// Running without --dart-define-from-file produces empty strings, which
/// triggers the assert in main_*.dart (debug) or causes Supabase.initialize
/// to fail (release) — both are intentional early-failure signals.
///
/// This is the corrected pattern for the prior build's defect where
/// env_config.dart hardcoded a real anon key as defaultValue.
abstract final class AppConfig {
  /// Supabase project URL — injected via --dart-define-from-file=config/{env}.json
  /// Empty string when running without --dart-define (fires assert in main_*.dart).
  // ignore: do_not_use_environment
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase publishable (anon) key — injected via --dart-define-from-file=config/{env}.json
  /// Named per supabase_flutter 2.14+ API (publishableKey; anonKey is deprecated).
  /// Empty string when running without --dart-define (fires assert in main_*.dart).
  // ignore: do_not_use_environment
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_ANON_KEY');
}
