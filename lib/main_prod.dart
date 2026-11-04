import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/auth/secure_local_storage.dart';
import 'core/config/app_config.dart';

/// Production flavor entrypoint.
///
/// Run with:
///   flutter build apk --flavor prod --target lib/main_prod.dart \
///     --dart-define-from-file=config/prod.json \
///     --release --obfuscate --split-debug-info=build/debug_info --split-per-abi
///
/// Bundle ID: com.wumihealth.app (no suffix — the store-distributed ID)
/// config/prod.json must NEVER be committed (gitignored); CI uses repo secrets.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  assert(
    AppConfig.supabaseUrl.isNotEmpty,
    'SUPABASE_URL is empty.\n'
    'Run with: --dart-define-from-file=config/prod.json\n'
    'In CI: inject via repo secrets, not a committed file.',
  );

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    // AUTH-02 (T-01-21 / ENGINEERING.md §11): keystore-backed session storage.
    authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
  );

  runApp(const ProviderScope(child: WumiHealthApp()));
}
