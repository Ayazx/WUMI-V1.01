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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  await testMain();
}
