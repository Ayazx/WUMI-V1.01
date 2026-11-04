// ════════════════════════════════════════════════════════════════════════════
// Phase-4 · IMAGE-COMPRESSION + cap + de-dupe gate (FILE-01 / D4-29) — GREENED BY
// PLAN 07. The upload pipeline's client-side compression recipe (~1600px / q75),
// the ~10 MB size cap (rejected client-side, re-validated server-side), and the
// sha256 de-dupe are the testable pure units of `UploadRepository`.
// ════════════════════════════════════════════════════════════════════════════

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/clinician/upload/data/upload_repository.dart';

void main() {
  group('Upload image compression + cap + de-dupe (FILE-01 / D4-29)', () {
    test('the client compression recipe is the mandated ~1600px / q75', () {
      // The bandwidth win (RESEARCH Don't-Hand-Roll): flutter_image_compress at
      // ~1600px longest side / quality 75. These constants ARE the recipe the
      // repository applies before every image upload (the real compress runs
      // on-device; the recipe is the locked contract).
      //
      // HONEST NOTE (constants-only): this deliberately asserts the recipe CONSTANTS
      // rather than invoking `compressImage`, because that method calls
      // `FlutterImageCompress.compressWithList` — a native platform channel that is
      // unavailable under `flutter test` (a pure-Dart VM, no engine/plugin), so a real
      // invocation would throw MissingPluginException. Actual compression is exercised
      // on the Android-emulator UAT, not here.
      expect(UploadRepository.kCompressMaxDimension, 1600);
      expect(UploadRepository.kCompressQuality, 75);
    });

    test('a file over ~10 MB is rejected client-side (belt to the server)', () {
      // Cap = 10 MiB (10485760 B). Exactly at the cap is allowed; one byte over
      // is rejected before any network call (the server re-validates too).
      expect(UploadRepository.kMaxUploadBytes, 10 * 1024 * 1024);
      expect(UploadRepository.exceedsSizeCap(10 * 1024 * 1024), isFalse);
      expect(UploadRepository.exceedsSizeCap(10 * 1024 * 1024 + 1), isTrue);
    });

    test('the sha256 of the bytes is computed for de-dupe', () {
      // Known vector: sha256("abc") = ba7816bf…015ad. The repository computes the
      // SAME digest it hands api_create_upload_target / api_save_attachment so the
      // server can de-dupe by (patient, sha256).
      final bytes = Uint8List.fromList(utf8.encode('abc'));
      final expected = sha256.convert(bytes).toString();
      expect(UploadRepository.sha256Hex(bytes), expected);
      expect(
        UploadRepository.sha256Hex(bytes),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });
  });
}
