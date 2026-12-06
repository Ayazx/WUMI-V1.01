import '../../onboarding/data/w13_rpc.dart';
import '../domain/intake_validator.dart';

/// One intake section as `api_get_my_intake` returns it.
class IntakeSection {
  const IntakeSection({
    required this.key,
    required this.status,
    required this.version,
    required this.answers,
    required this.items,
    required this.lockedItems,
  });

  factory IntakeSection.fromJson(Map<String, dynamic> j) {
    final payload = w13Map(j['payload']) ?? const {};
    return IntakeSection(
      key: j['key'] as String? ?? '',
      status: j['status'] as String? ?? 'not_started',
      version: (j['version'] as num?)?.toInt() ?? 0,
      answers: w13Map(payload['answers']) ?? <String, dynamic>{},
      items: w13List(payload['items']),
      lockedItems: w13List(j['locked_items']),
    );
  }

  final String key;

  /// not_started | in_progress | completed | skipped | declined
  final String status;
  final int version;
  final Map<String, dynamic> answers;

  /// Editable patient-reported rows (still `unconfirmed`).
  final List<Map<String, dynamic>> items;

  /// Rows a clinician already reviewed, or that the Vault protects:
  /// `{table, row_id, summary, verification_status, protected}`. Read-only here.
  final List<Map<String, dynamic>> lockedItems;

  bool get isFinished => const {'completed', 'skipped', 'declined'}.contains(status);
}

/// The whole intake for one patient (self, or a dependant through an active proxy).
class IntakeOverview {
  const IntakeOverview({
    required this.patientId,
    required this.actingAs,
    required this.submittedAt,
    required this.shareWithFutureProviders,
    required this.sections,
  });

  factory IntakeOverview.fromJson(Map<String, dynamic> j) => IntakeOverview(
        patientId: j['patient_id'] as String?,
        actingAs: j['acting_as'] as String? ?? 'self',
        submittedAt: DateTime.tryParse(j['submitted_at'] as String? ?? ''),
        shareWithFutureProviders: j['share_with_future_providers'] == true,
        sections: [for (final s in w13List(j['sections'])) IntakeSection.fromJson(s)],
      );

  final String? patientId;

  /// 'self' or 'proxy'; `api_submit_intake` takes it back as `p_mode`.
  final String actingAs;
  final DateTime? submittedAt;
  final bool shareWithFutureProviders;
  final List<IntakeSection> sections;

  IntakeSection? section(String key) {
    for (final s in sections) {
      if (s.key == key) return s;
    }
    return null;
  }

  /// The 14 answerable sections, in order (the server also returns `review`).
  List<IntakeSection> get answerable =>
      [for (final k in kIntakeSections) section(k) ?? IntakeSection.fromJson({'key': k})];
}

/// What happened to a section save.
class IntakeSaveResult {
  const IntakeSaveResult({required this.version, required this.queued});

  /// The section's version after the write (expected version when queued).
  final int version;

  /// True when the device was offline and the save waits in the encrypted outbox.
  final bool queued;
}

/// Puts one `api_save_intake_section` call in the outbox (see outbox_provider.dart).
typedef IntakeEnqueue = Future<void> Function({
  required String requestId,
  required Map<String, dynamic> params,
  required int baseVersion,
  required String patientId,
});

class IntakeRepository {
  IntakeRepository(this._call, {IntakeEnqueue? enqueue}) : _enqueue = enqueue;

  final RpcCaller _call;
  final IntakeEnqueue? _enqueue;

  /// Version each section will have once this device's queued saves replay, so a
  /// second offline save of the same section chains onto the first instead of
  /// conflicting with it. Cleared for a section on `version_conflict`.
  final Map<String, int> _expected = {};

  Future<IntakeOverview> load(String? patientId) async => IntakeOverview.fromJson(
        await w13Rpc(_call, 'api_get_my_intake', {'p_patient_id': patientId}),
      );

  /// Saves one section: online first; offline, the same call (same request id,
  /// so a late duplicate replays instead of writing twice) goes to the outbox.
  /// The caller validates first with [validateIntakeSection].
  Future<IntakeSaveResult> saveSection({
    required String? patientId,
    required String section,
    required Map<String, dynamic> answers,
    required List<Map<String, dynamic>> items,
    required int serverVersion,
    String? requestId,
  }) async {
    final expected = _expected[section];
    final base = expected != null && expected > serverVersion ? expected : serverVersion;
    final id = requestId ?? newRequestId();
    final params = <String, dynamic>{
      'p_patient_id': patientId,
      'p_section': section,
      'p_payload': {'answers': answers, 'items': items, 'complete': true},
    };
    try {
      final r = await w13Rpc(_call, 'api_save_intake_section', {
        ...params,
        'p_base_version': base,
        'p_request_id': id,
      });
      _expected.remove(section);
      return IntakeSaveResult(version: (r['version'] as num?)?.toInt() ?? base + 1, queued: false);
    } on W13Failure catch (e) {
      if (e.code == 'version_conflict') _expected.remove(section);
      final enqueue = _enqueue;
      if (!e.offline || enqueue == null) rethrow;
      await enqueue(requestId: id, params: params, baseVersion: base, patientId: patientId ?? '');
      _expected[section] = base + 1;
      return IntakeSaveResult(version: base + 1, queued: true);
    }
  }

  /// Marks a section skipped or declined ("Prefer not to say"). Online only.
  Future<void> setStatus({
    required String? patientId,
    required String section,
    required String status,
  }) =>
      w13Rpc(_call, 'api_set_intake_section_status', {
        'p_patient_id': patientId,
        'p_section': section,
        'p_status': status,
        'p_request_id': newRequestId(),
      });

  /// Sends the intake to the clinic. [mode] is `acting_as` from the overview.
  Future<void> submit({
    required String? patientId,
    required String mode,
    required bool shareWithFutureProviders,
    String? requestId,
  }) =>
      w13Rpc(_call, 'api_submit_intake', {
        'p_patient_id': patientId,
        'p_mode': mode,
        'p_share_with_future_providers': shareWithFutureProviders,
        'p_request_id': requestId ?? newRequestId(),
      });
}

/// Keeps only the keys the section schema allows on [item] and drops nulls, so
/// a row read back from the server (which may carry extra keys) saves cleanly.
Map<String, dynamic> cleanIntakeItem(String section, Map<String, dynamic> item) {
  final allowed = intakeItemFields(section, item);
  return {
    for (final e in item.entries)
      if (allowed.containsKey(e.key) && e.value != null && e.value != '') e.key: e.value,
  };
}

