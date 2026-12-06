import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/net/offline_detection.dart';

/// One RPC call: `public.<fn>(params)` → decoded JSON. Repositories take this
/// instead of a [SupabaseClient] so widget tests can answer with fixtures.
typedef RpcCaller = Future<dynamic> Function(
  String fn,
  Map<String, dynamic> params,
);

/// The shared [RpcCaller] for every wave-13 repository (onboarding, intake,
/// find care, labs, practice onboarding).
final w13RpcCallerProvider = Provider<RpcCaller>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return (fn, params) => client.rpc(fn, params: params);
});

/// A refusal from a wave-13 RPC (`RAISE EXCEPTION '<code>' USING ERRCODE = 'P0001'`)
/// or a connectivity failure. [code] is the frozen refusal code from
/// WAVE13-CONTRACTS.md §3 (for example `version_conflict`); screens map it to copy
/// with `w13ErrorText`. [detail] carries the key path for `invalid_section_payload`.
class W13Failure implements Exception {
  const W13Failure(this.code, {this.detail, this.offline = false});

  final String code;
  final String? detail;
  final bool offline;

  @override
  String toString() => 'W13Failure($code)';
}

final RegExp _codePattern = RegExp(r'^[a-z][a-z0-9_]{2,62}$');

/// Calls [fn] and returns its JSON object. A server refusal becomes a
/// [W13Failure] carrying the code; an unreachable server becomes
/// `W13Failure('offline', offline: true)`. No payload is ever logged.
Future<Map<String, dynamic>> w13Rpc(
  RpcCaller call,
  String fn, [
  Map<String, dynamic> params = const {},
]) async {
  final result = await w13RpcRaw(call, fn, params);
  return result is Map ? Map<String, dynamic>.from(result) : const <String, dynamic>{};
}

/// [w13Rpc] for an RPC whose result is not a JSON object (for example a bare uuid).
Future<Object?> w13RpcRaw(
  RpcCaller call,
  String fn, [
  Map<String, dynamic> params = const {},
]) async {
  try {
    return await call(fn, params);
  } on PostgrestException catch (e) {
    final message = e.message.trim();
    final detail = e.details?.toString();
    throw W13Failure(
      _codePattern.hasMatch(message) ? message : 'request_failed',
      detail: detail,
    );
  } catch (e) {
    if (e is W13Failure) rethrow;
    if (looksOffline(e)) throw const W13Failure('offline', offline: true);
    throw const W13Failure('request_failed');
  }
}

/// A v4 UUID for `p_request_id`: one per user action, reused on retry so the
/// server replays instead of writing twice.
String newRequestId() {
  final rnd = Random.secure();
  final b = List<int>.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-'
      '${hex(6)}${hex(7)}-${hex(8)}${hex(9)}-'
      '${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}';
}

/// Reads `value` as a list of JSON objects (missing or wrong type → empty).
List<Map<String, dynamic>> w13List(Object? value) => value is List
    ? [for (final e in value) if (e is Map) Map<String, dynamic>.from(e)]
    : const [];

/// Reads `value` as a JSON object (missing or wrong type → null).
Map<String, dynamic>? w13Map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;
