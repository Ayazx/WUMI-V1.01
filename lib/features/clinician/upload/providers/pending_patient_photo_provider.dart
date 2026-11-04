import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pending_patient_photo_provider.g.dart';

/// A session-scoped hand-off for a patient photo captured at REGISTRATION (Plan 02
/// seam) but not yet uploadable — because a freshly-registered patient gives the
/// registering provider NO has_patient_access grant (D2-06 branch 2 needs an
/// in-progress encounter). The register screen STAGES the compressed bytes here
/// keyed by patient id; the clinician record screen — opened UNDER the treatment
/// grant — drains + uploads them via the same server-reserved photo pipeline.
///
/// In-memory only (never persisted): if the provider never opens the patient this
/// session, the staged photo is dropped honestly (the patient can set it themselves
/// from their profile — the other D4-09 source). No fabricated path is ever created.
@Riverpod(keepAlive: true)
class PendingPatientPhotos extends _$PendingPatientPhotos {
  @override
  Map<String, Uint8List> build() => const {};

  /// Stages the compressed [bytes] as the pending photo for [patientId].
  void stage(String patientId, Uint8List bytes) =>
      state = {...state, patientId: bytes};

  /// The staged bytes for [patientId], or null if none.
  Uint8List? take(String patientId) => state[patientId];

  /// Clears the staged photo for [patientId] (after a successful upload / discard).
  void clear(String patientId) {
    if (!state.containsKey(patientId)) return;
    state = {
      for (final e in state.entries)
        if (e.key != patientId) e.key: e.value,
    };
  }
}
