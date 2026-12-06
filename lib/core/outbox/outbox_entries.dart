import 'package:drift/drift.dart';

/// The narrow set of operations that may EVER be queued in the offline outbox
/// (DF-02/D2-25, Review M1/L5).
///
/// The outbox is deliberately NOT a general-purpose write queue: only safe,
/// idempotent, single-step writes are eligible. A clinical or claim write (a
/// multi-step, non-idempotent, or high-stakes operation) must NEVER be queued
/// offline — the enqueue API REJECTS (throws) any call that does not pass one
/// of the listed eligible values (see `OutboxDatabase.enqueue`).
/// `patientRegister` is admitted ONLY because `api_register_patient` is
/// server-authoritative + request-idempotent (p_request_id) + no auto-merge (P-12);
/// clinical/claim writes remain non-eligible.
///
/// - [identityEdit]: a patient profile/identity edit (Plan 05,
///   `api_save_patient_identity`).
/// - [consentGrant]: granting provider/facility consent (Plan 06,
///   `api_grant_consent`).
/// - [consentRevoke]: revoking a previously-granted consent (Plan 06,
///   `api_revoke_consent`).
/// - [medicalInfoEdit]: a patient adding/editing/deleting their OWN
///   asserter='patient' allergy / condition / blood-group fact (Plan 03-04,
///   `api_add_my_asserted_fact` / `api_update_my_asserted_fact` /
///   `api_delete_my_asserted_fact`, D3-34). Safe + idempotency-keyed, and only
///   ever writes the caller's own self-asserted rows (PAT-05 is enforced at the
///   DB, never from a queued payload).
enum OutboxEligibleOp {
  identityEdit,
  consentGrant,
  consentRevoke,
  medicalInfoEdit,

  /// [patientRegister]: a new-patient registration via `api_register_patient`
  /// (P-12). Safe + request-idempotent (server p_request_id); server-authoritative
  /// identity; P-09 warning-only; no auto-merge. The client-stable idempotencyKey
  /// is sent as p_request_id. Pending != confirmed; never silently synced.
  patientRegister,

  /// [intakeSectionSave]: one health-history intake section via
  /// `api_save_intake_section` (wave 13, T2/T7). Safe: request-idempotent on
  /// p_request_id (= idempotencyKey), compare-and-set on the section version
  /// (`_base_version`), validated server-side, and it writes only
  /// asserter='patient' rows the caller may write (self or active proxy).
  intakeSectionSave;

  /// The string persisted in [OutboxEntries.eligibleOp]. Stable across app
  /// versions (do NOT rename without a migration — this is stored data).
  String get wireValue => switch (this) {
        OutboxEligibleOp.identityEdit => 'identity_edit',
        OutboxEligibleOp.consentGrant => 'consent_grant',
        OutboxEligibleOp.consentRevoke => 'consent_revoke',
        OutboxEligibleOp.medicalInfoEdit => 'medical_info_edit',
        OutboxEligibleOp.patientRegister => 'patient_register',
        OutboxEligibleOp.intakeSectionSave => 'intake_section_save',
      };

  /// Parses a persisted [wireValue] back to the enum. Returns `null` for an
  /// unrecognized value (defensive — a row written by a future app version
  /// with a new op should not crash an older client).
  static OutboxEligibleOp? fromWireValue(String value) {
    for (final op in OutboxEligibleOp.values) {
      if (op.wireValue == value) return op;
    }
    return null;
  }
}

/// Drift table definition for the offline outbox queue (FND-07 / D-15).
///
/// Every offline action (future Supabase RPC call) is persisted as a row here
/// before it reaches the server.  The [idempotencyKey] column carries a
/// client-generated UUID so the server-side RPC can detect and ignore duplicate
/// replays (T-00-11).
///
/// Status lifecycle:
///   pending → replaying → done
///           ↖──────────↙ (retry_at-gated backoff — DF-02/D2-25/Review HIGH)
///                       ↘ failed  (dead-letter, once attemptCount hits the cap)
///
/// D-15: drift chosen for ACID transactions, reactive .watch() streams,
/// web/WASM support, and type-safe versioned migrations.
class OutboxEntries extends Table {
  /// Auto-incrementing primary key.
  IntColumn get id => integer().autoIncrement()();

  /// Client-generated UUID (v4).  UNIQUE constraint prevents duplicate
  /// inserts for the same logical operation (client-side idempotency guard).
  TextColumn get idempotencyKey => text().unique()();

  /// Name of the server-side RPC operation, e.g. 'create_encounter'.
  TextColumn get operation => text()();

  /// JSON-serialized arguments for the RPC call — stored ENCRYPTED at rest
  /// (P-05 / G-26). `enqueue()` runs the plaintext through ColumnCipher (AES-GCM
  /// with a key kept in Android Keystore / iOS Keychain) before writing this
  /// column, and `decryptPayload()` reverses it at replay time. Raw DB bytes
  /// therefore never contain the queued plaintext.
  ///
  /// The replay baseline (`_base_version`) is embedded in this encrypted JSON,
  /// so it is protected and replayed together with the payload (P-05 / G-27).
  /// MUST NOT contain raw PHI in Phase 0 (T-00-09); Phase 1+ RPCs serialize
  /// only non-PHI identifiers (e.g. encounter_id) into the payload.
  TextColumn get payload => text()();

  /// The [OutboxEligibleOp.wireValue] this entry was enqueued as (DF-02/D2-25,
  /// M1/L5). Persisted so the dead-letter Retry path can re-validate
  /// eligibility and so a future audit/debug view can show what kind of write
  /// is queued. Every row has one — `enqueue()` is the only insertion path and
  /// it REJECTS non-eligible ops before a row is ever written.
  TextColumn get eligibleOp => text()();

  /// How many times the drain loop has attempted (and failed) to replay this
  /// entry.  Drives the exponential backoff schedule and the max-attempts →
  /// `failed` (dead-letter) transition.
  IntColumn get attemptCount =>
      integer().withDefault(const Constant(0))();

  /// Wall-clock time the entry was enqueued.  Used for FIFO ordering in
  /// [dequeueNext].
  DateTimeColumn get createdAt => dateTime()();

  /// Current processing state.  Valid values: 'pending' | 'replaying' |
  /// 'done' | 'failed'.  Default is 'pending'.
  ///
  /// NOTE (DF-02/D2-25): a single failed replay attempt does NOT transition an
  /// entry to 'failed' — it stays 'pending' with [retryAt] pushed into the
  /// future (the backoff schedule). 'failed' is reserved for the terminal
  /// dead-letter state reached only once [attemptCount] hits the max-attempts
  /// cap (see `OutboxReplayService`).
  TextColumn get status =>
      text().withDefault(const Constant('pending'))();

  /// Nullable timestamp gating replay eligibility (Review HIGH — no
  /// head-of-line blocking).
  ///
  /// `NULL` = immediately eligible. A non-null value in the future means this
  /// entry is backed off and must be SKIPPED by the replay-selection query
  /// until that instant passes — so a poison item under backoff can never
  /// block a later, healthy item from draining in the same pass. Cleared
  /// (`NULL`) on a successful Retry re-queue.
  DateTimeColumn get retryAt => dateTime().nullable()();
}

/// A plain, non-drift snapshot of a dead-lettered outbox row for the A5
/// surface (DF-02/D2-25).
///
/// Deliberately NOT the drift-generated `OutboxEntry` row class: riverpod
/// v3's code generator (`@riverpod`) fails to serialize `OutboxEntry`'s type
/// back to source (`InvalidTypeException: The type is invalid and cannot be
/// converted to code`) when it appears as a provider return type — a
/// generator-level incompatibility between `riverpod_generator` 4.0.x and
/// drift's generated row class (which implements the self-referential
/// `Insertable<OutboxEntry>`), reproduced with analyzer 9.0.0 pinned for
/// drift_dev 2.31.0 compatibility (see pubspec.yaml comments). This plain
/// class is the provider-boundary DTO so `outboxDeadLetterProvider` never
/// exposes the drift type to the generator. See `OutboxDatabase.watchDeadLetter`.
class OutboxDeadLetterItem {
  const OutboxDeadLetterItem({
    required this.id,
    required this.operation,
    required this.eligibleOp,
    required this.attemptCount,
    required this.createdAt,
    this.isConflict = false,
  });

  /// Row id — passed back to `retryDeadLetter`/`discardDeadLetter`.
  final int id;

  /// The server-side RPC operation name (e.g. 'api_grant_consent').
  final String operation;

  /// The [OutboxEligibleOp.wireValue] this entry was enqueued as.
  final String eligibleOp;

  /// How many failed attempts were made before this entry dead-lettered.
  final int attemptCount;

  /// When the entry was originally enqueued.
  final DateTime createdAt;

  /// True when this row was refused by the server with `outbox_conflict`
  /// (P-05 / G-27). The write was NOT applied; it is kept here for the human to
  /// review, retry or discard. Rendering uses a sentence plus the code, never a
  /// bare code (API-03).
  final bool isConflict;
}
