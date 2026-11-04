import 'package:freezed_annotation/freezed_annotation.dart';

part 'record_sharing.freezed.dart';

/// The per-patient record-sharing DEFAULT (D4-13, migration …0065) — mirrors
/// `patients.record_sharing_posture`.
///
/// - [private] — the ship default (PDPB opt-in): providers see only what the
///   patient has granted + the current visit (facility-scoped). Everything else
///   stays hidden.
/// - [open] — a provider treating the patient at their facility can see the whole
///   record; the patient can still hide any single item, and the Vault stays
///   hidden in both postures.
///
/// The wire vocabulary is CLOSED — an unrecognized value maps to the safe
/// [private] default (a truthful, fail-closed decode; never a fabricated posture).
enum RecordSharingPosture {
  private,
  open;

  /// Parses the `record_sharing_posture` wire value; anything but `'open'`
  /// (incl. null / unknown) fails closed to [private] (the safe PDPB default).
  static RecordSharingPosture fromWire(String? wire) =>
      wire == 'open' ? RecordSharingPosture.open : RecordSharingPosture.private;

  /// The wire value the RPC expects (`api_set_record_sharing_posture`).
  String get wire => this == RecordSharingPosture.open ? 'open' : 'private';
}

/// The immutable state of the patient Record-sharing section (UI-SPEC §10, comp ⑩).
///
/// [posture] is the current per-patient default; [saving] pulses while a
/// (step-up-gated) posture change is in flight; [error] carries a localized,
/// user-safe failure (the step-up-failed / offline / generic messages).
@freezed
abstract class RecordSharingState with _$RecordSharingState {
  const factory RecordSharingState({
    @Default(RecordSharingPosture.private) RecordSharingPosture posture,
    @Default(false) bool saving,
    String? error,
  }) = _RecordSharingState;
}
