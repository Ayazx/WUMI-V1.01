// Global test harness. P-05 made the outbox encrypt its payload with a key held in
// flutter_secure_storage; a plain `flutter_test` process has no platform channel for that plugin.
// Mock the channel here so every pre-existing test continues to exercise the real encryption path
// with a fixed key. Production still reads the key from Android Keystore / iOS Keychain.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final testKey = base64Encode(List<int>.generate(32, (i) => (i * 7 + 1) & 0xff));
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    switch (call.method) {
      case 'read':
        return testKey;
      case 'readAll':
        return <String, String>{'wumi_column_cipher_key': testKey};
      case 'write':
      case 'delete':
      case 'deleteAll':
      case 'containsKey':
        return null;
      default:
        return null;
    }
  });

  // R1 cold-offline baselines (`capturePatientBaseVersion`) are persisted in
  // SharedPreferences and read on EVERY identity/consent load. Without a
  // registered plugin the channel call never replies inside testWidgets' fake
  // async zone, so the notifier's build() hangs and pumpAndSettle times out.
  // A fresh, empty store per test also keeps one test's persisted baseline from
  // leaking into the next (M-038). Tests that need seeded prefs still call
  // setMockInitialValues themselves — their setUp/body runs after this one.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  await testMain();
}
