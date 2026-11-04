import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'auth_claims.freezed.dart';

/// The COSMETIC custom claims injected into the access-token JWT by the
/// `custom_access_token_hook` Postgres function (migration 009).
///
/// The hook writes exactly three fields into **`app_metadata`** (server-
/// controlled), never the client-writable metadata block (which an end-user can
/// edit → privilege escalation, T-01-08 / T-01-23):
///   * `role`         — the coarse role used only to pick the GoRouter shell
///   * `perm_version` — bumped whenever the user's effective permissions change
///                      (drives the D-38 staleness refresh)
///   * `status`       — `active` | `pending` (drives the awaiting-approval gate)
///
/// Charter rule (D-37): "the claim gates pixels; the helper gates data." These
/// claims are for cosmetic UI routing ONLY — the real authorization boundary is
/// the live RLS + `authz.has_permission()` resolver at the database.
@freezed
abstract class AppClaims with _$AppClaims {
  const AppClaims._();

  const factory AppClaims({
    /// Coarse role from `app_metadata.role`. Empty string when absent.
    required String role,

    /// `app_metadata.perm_version`. 0 when absent.
    required int permVersion,

    /// `app_metadata.status` (`active` | `pending`). Defaults to `active`.
    required String status,
  }) = _AppClaims;

  /// Decodes the custom claims from a raw access-token JWT.
  ///
  /// Reads ONLY `payload['app_metadata']` — the client-writable metadata block
  /// is never consulted for any authorization decision (T-01-23). On a malformed
  /// token or an absent
  /// `app_metadata` block it returns the safe defaults
  /// (`role: ''`, `permVersion: 0`, `status: 'active'`) rather than throwing —
  /// a missing claim degrades to a cosmetic routing miss, never an escalation.
  ///
  /// JWT layout: `header.payload.signature` (3 dot-separated base64url segments).
  /// We decode the MIDDLE segment only; we do NOT verify the signature here —
  /// the server already minted and signed it, and these claims are non-security
  /// (the DB re-checks everything). Signature verification on the client would
  /// require the JWT secret, which must never ship in the app.
  factory AppClaims.fromJwt(String accessToken) {
    final payload = _decodeJwtPayload(accessToken);
    if (payload == null) return _defaults;

    final appMetadata = payload['app_metadata'];
    if (appMetadata is! Map) return _defaults;

    return AppClaims(
      role: (appMetadata['role'] as String?) ?? '',
      // perm_version may arrive as int or num; coerce defensively.
      permVersion: _asInt(appMetadata['perm_version']),
      status: (appMetadata['status'] as String?) ?? 'active',
    );
  }

  static const AppClaims _defaults =
      AppClaims(role: '', permVersion: 0, status: 'active');

  /// Decodes the JWT payload (middle segment) to a JSON map, or null if the
  /// token is malformed.
  static Map<String, dynamic>? _decodeJwtPayload(String accessToken) {
    final parts = accessToken.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      // Any base64/utf8/json error → treat as no claims (safe default).
      return null;
    }
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
