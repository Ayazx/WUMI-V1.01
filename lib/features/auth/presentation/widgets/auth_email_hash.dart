import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Computes the throttle key the auth_attempts RPCs expect: the hex-encoded
/// SHA-256 of the normalized email — `SHA-256(lower(trim(email)))` — matching the
/// server's `encode(extensions.digest(lower(trim(email)),'sha256'),'hex')`
/// (migration 007 / D-45). The RAW email is never sent to the throttle RPC; only
/// this hash, so the per-account counter can't be reverse-mapped to an address.
String sha256EmailHash(String email) {
  final normalized = email.trim().toLowerCase();
  return sha256.convert(utf8.encode(normalized)).toString();
}
