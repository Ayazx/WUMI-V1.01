import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart' as hash;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../auth/account_scope.dart';

import '../auth/supabase_provider.dart';
import 'outbox_database.dart';
import 'outbox_entries.dart';

/// P-05 / G-27 device-side baseline.
///
/// The version is NOT invented: it is `public.patients.updated_at`, the same
/// column `authz.outbox_current_version(jsonb)` reads on the server, converted
/// the same way (microseconds since the Unix epoch). It is always read for ONE
/// explicit patient id — a self-scoped RLS SELECT without an id can still match
/// several rows for an account with dependents, which would capture the wrong
/// token. `0` means no version was captured for that patient and is reported
/// honestly to the server as "unversioned".
typedef PatientBaseVersionReader = Future<int?> Function(
  SupabaseClient supabase,
  String patientId,
);

/// Converts the wire value of `patients.updated_at` into the token the database
/// guard compares. Both sides use UTC microseconds since the epoch.
int patientBaseVersionFromWire(String wire) =>
    DateTime.parse(wire).toUtc().microsecondsSinceEpoch;

Future<int?> _readPatientBaseVersion(
  SupabaseClient supabase,
  String patientId,
) async {
  if (patientId.isEmpty) return null;
  final row = await supabase
      .from('patients')
      .select('updated_at')
      .eq('id', patientId)
      .maybeSingle();
  final wire = row?['updated_at'] as String?;
  return wire == null ? null : patientBaseVersionFromWire(wire);
}

/// Last known baseline PER PATIENT. Scoped to the provider container so a fresh
/// app process starts cleanly; queued rows carry their own encrypted baseline
/// and survive restart on their own.
class PatientBaseVersionCache extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() {
    ref.watch(localAccountIdProvider);
    return const {};
  }

  int forPatient(String patientId) => state[patientId] ?? 0;

  void setForPatient(String patientId, int version) =>
      state = {...state, patientId: version};
}

final patientBaseVersionProvider =
    NotifierProvider<PatientBaseVersionCache, Map<String, int>>(
  PatientBaseVersionCache.new,
);

/// R1 cold-offline path: the in-memory provider is empty after a process restart. Persist the last
/// known good token per patient so a device that goes offline before its next sync still sends a real
/// baseline instead of 0 (which would bypass compare-and-set). Missing plugin (tests) falls back to
/// the in-memory value; a device that has never synced cannot have a baseline, and that is documented.
const _baselineStorage = FlutterSecureStorage(aOptions: AndroidOptions());

String _baselineKey(String actor, String patientId) =>
    'wumi.outbox.base_version.${hash.sha256.convert(utf8.encode('$actor/$patientId'))}';

Future<int> _persistedBaseVersion(String actor, String patientId) async {
  try {
    return int.tryParse(await _baselineStorage.read(key: _baselineKey(actor, patientId)) ?? '') ?? 0;
  } catch (_) {
    return 0;
  }
}

Future<void> _persistBaseVersion(String actor, String patientId, int value) async {
  try {
    await _baselineStorage.write(key: _baselineKey(actor, patientId), value: value.toString());
  } catch (_) {
    // A platform storage failure leaves the in-memory baseline available.
  }
}

/// Captures a fresh baseline for [patientId] when [online], otherwise returns
/// the last known one for that patient. Never throws: a failed read cannot
/// stop an offline write being queued.
Future<int> capturePatientBaseVersion(
  Ref ref, {
  required bool online,
  required String patientId,
  PatientBaseVersionReader reader = _readPatientBaseVersion,
}) async {
  if (patientId.isEmpty) return 0;
  final String? actor;
  try {
    actor = ref.read(localAccountIdProvider);
  } catch (_) {
    // The local store may be unavailable before session initialization.
    return 0;
  }
  if (actor == null) return 0;
  var cached =
      ref.read(patientBaseVersionProvider.notifier).forPatient(patientId);
  if (cached == 0) {
    cached = await _persistedBaseVersion(actor, patientId);
    if (!ref.mounted || ref.read(localAccountIdProvider) != actor) return 0;
    if (cached > 0) {
      ref
          .read(patientBaseVersionProvider.notifier)
          .setForPatient(patientId, cached);
    }
  }
  if (!online) {
    return cached;
  }

  try {
    final live = await reader(ref.read(supabaseClientProvider), patientId);
    if (ref.mounted && ref.read(localAccountIdProvider) == actor && live != null && live > 0) {
      ref
          .read(patientBaseVersionProvider.notifier)
          .setForPatient(patientId, live);
      await _persistBaseVersion(actor, patientId, live);
      return live;
    }
  } catch (_) {
    // Offline or refused read: keep the cached value for this patient.
  }
  return cached;
}

/// Reads the live server version directly without falling back to cache.
Future<int?> readLivePatientBaseVersion(
  Ref ref,
  String patientId, {
  PatientBaseVersionReader reader = _readPatientBaseVersion,
}) async {
  if (patientId.isEmpty) return null;
  try {
    final actor = ref.read(localAccountIdProvider);
    if (actor == null) return null;
    final live = await reader(ref.read(supabaseClientProvider), patientId);
    if (ref.mounted && ref.read(localAccountIdProvider) == actor && live != null && live > 0) {
      ref
          .read(patientBaseVersionProvider.notifier)
          .setForPatient(patientId, live);
      await _persistBaseVersion(actor, patientId, live);
      return live;
    }
  } catch (_) {
    // Live read failed; caller must abort rebase rather than guessing.
  }
  return null;
}

/// The enqueue entry point for the production call sites. Captures the baseline
/// for [patientId] before the row is written, so the token and the patient it
/// belongs to travel inside the same encrypted envelope as the payload.
/// Thrown when an offline patient write is attempted without a synced
/// `base_version` for that patient.
class OfflineBaselineMissingException implements Exception {
  const OfflineBaselineMissingException();

  @override
  String toString() =>
      'OfflineBaselineMissingException: Cannot queue offline write without a synced base_version for patient.';
}

Future<int> enqueuePatientWrite(
  Ref ref, {
  required OutboxDatabase db,
  required OutboxEligibleOp op,
  required String idempotencyKey,
  required String operation,
  required String payload,
  required String patientId,
  required bool online,
  PatientBaseVersionReader reader = _readPatientBaseVersion,
}) async {
  final baseVersion = await capturePatientBaseVersion(
    ref,
    online: online,
    patientId: patientId,
    reader: reader,
  );
  if (!online && patientId.isNotEmpty && baseVersion <= 0) {
    throw const OfflineBaselineMissingException();
  }
  return db.enqueue(
    op: op,
    idempotencyKey: idempotencyKey,
    operation: operation,
    payload: payload,
    baseVersion: baseVersion,
    patientId: patientId,
  );
}
