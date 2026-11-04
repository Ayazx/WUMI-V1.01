import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/auth/secure_local_storage.dart';
import 'core/config/app_config.dart';

/// Dev flavor entrypoint.
///
/// Run with:
///   flutter run --flavor dev --target lib/main_dev.dart \
///     --dart-define-from-file=config/dev.json
///
/// The --dart-define-from-file flag injects SUPABASE_URL and SUPABASE_ANON_KEY
/// from the gitignored config/dev.json. Copy config/example.json to
/// config/dev.json and fill in your project's values to run locally.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Assert that --dart-define-from-file was supplied (debug/profile builds only).
  // This fires before Supabase.initialize so the error is immediate and clear.
  // kReleaseMode disables this assert; a missing URL in release causes Supabase
  // to throw at initialize-time instead (also intentional — no silent no-op).
  assert(
    AppConfig.supabaseUrl.isNotEmpty,
    'SUPABASE_URL is empty.\n'
    'Run with: --dart-define-from-file=config/dev.json\n'
    'Copy config/example.json → config/dev.json and fill in your project credentials.',
  );

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    // AUTH-02 (T-01-21 / ENGINEERING.md §11): persist the session in the OS keystore
    // via flutter_secure_storage, NOT the default SharedPreferences store.
    authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
  );

  runApp(const ProviderScope(child: WumiHealthApp()));
}
