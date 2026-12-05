import 'dart:convert';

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
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  /// Validate the client configuration in optimized builds as well as debug.
  static void validateProduction({
    String url = supabaseUrl,
    String key = supabasePublishableKey,
  }) {
    final target = Uri.tryParse(url);
    if (target == null ||
        target.scheme != 'https' ||
        target.host.isEmpty ||
        target.userInfo.isNotEmpty ||
        target.hasQuery ||
        target.hasFragment) {
      throw StateError('Production requires an HTTPS Supabase project URL.');
    }
    if (key.startsWith('sb_publishable_') &&
        key.length > 'sb_publishable_'.length) {
      return;
    }
    final parts = key.split('.');
    if (parts.length == 3) {
      try {
        final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        );
        if (payload is Map && payload['role'] == 'anon') return;
      } on FormatException {
        // Fall through to a message that never includes the supplied key.
      }
    }
    throw StateError(
      'Production requires a publishable or legacy anon client key.',
    );
  }
}
