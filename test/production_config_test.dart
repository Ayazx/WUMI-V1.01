import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/config/app_config.dart';

void main() {
  const url = 'https://clinic.example.test';
  String legacy(String role) {
    final payload = base64Url.encode(utf8.encode(jsonEncode({'role': role})));
    return 'header.$payload.signature';
  }

  test('accepts public client keys for an HTTPS project', () {
    AppConfig.validateProduction(url: url, key: 'sb_publishable_example');
    AppConfig.validateProduction(url: url, key: legacy('anon'));
  });

  test('rejects missing, insecure and privileged configuration', () {
    for (final target in [
      '',
      'http://clinic.example.test',
      'https://user@clinic.example.test',
    ]) {
      expect(
        () => AppConfig.validateProduction(
          url: target,
          key: 'sb_publishable_example',
        ),
        throwsStateError,
      );
    }
    for (final key in [
      '',
      'sb_secret_example',
      'invalid',
      legacy('service_role'),
    ]) {
      expect(
        () => AppConfig.validateProduction(url: url, key: key),
        throwsStateError,
      );
    }
  });
}
