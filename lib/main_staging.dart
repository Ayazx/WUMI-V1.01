import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/auth/secure_local_storage.dart';
import 'core/config/app_config.dart';

/// Staging flavor entrypoint.
///
/// Run with:
///   flutter run --flavor staging --target lib/main_staging.dart \
///     --dart-define-from-file=config/staging.json
///
/// Bundle ID: com.wumihealth.app.staging (side-by-side with dev + prod)
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  assert(
    AppConfig.supabaseUrl.isNotEmpty,
    'SUPABASE_URL is empty.\n'
    'Run with: --dart-define-from-file=config/staging.json\n'
    'Copy config/example.json → config/staging.json and fill in your staging credentials.',
  );

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    // AUTH-02 (T-01-21 / ENGINEERING.md §11): keystore-backed session storage.
    authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
  );

  runApp(const ProviderScope(child: WumiHealthApp()));
}
