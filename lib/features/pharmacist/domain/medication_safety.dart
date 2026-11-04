/// The client contract for `public.api_check_medication_safety` (migrations
/// …0104 / …0110 / …0111) — the RX-02 fail-CLOSED safety compute. The dispense
/// screen previews it (06-11) and the dispense RPC re-runs it as the fail-closed
/// gate (06-07), so the panel's gating decision MIRRORS the server's: a divergence
/// is a patient-safety defect.
///
/// The server returns (verified against …0111):
/// ```
/// { all_clear, checked:{allergies,active_meds},
///   coverage:{active_meds_in_union, excluded_vault, excluded_hidden,
///             excluded_unknown_window, record_access, record_access_basis,
///             allergy_access},
///   verification:{fully_resolved, unresolved:[{label,role}]},
///   honesty:{scope, note, signed_off},
///   result_digest,
///   findings:[{finding_id, rule_id, tier, kind, a, b, reason, action, source,
///              cross_reactivity?, unverified?}] }   // highest-tier-first
/// ```
///
/// Plain-immutable classes with defensive `fromJson` (mirrors [PharmacyPrescriptionDetail]
/// / [AnalyteRow] — deliberately NOT `@freezed`, the Freezed-3 manual-fromJson
/// delegation trap).
library;

/// The four severity tiers the compute emits (…0103 `severity` CHECK: contraindicated
/// / major / moderate / minor). `kind='unresolved'` findings ride at [major] (M4).
///
/// The tier drives BEHAVIOUR, never colour alone (D6-45 — a11y): [contraindicated]
/// hard-stops; [major] gates until a coded reason is recorded; [moderate] RENDERS but
/// NEVER gates and carries no ack affordance (D6-43); [minor] is DATA-ONLY and is
/// NEVER RENDERED (D6-41 — the passive chip is retired).
enum SafetyTier {
  contraindicated,
  major,
  moderate,
  minor,
  unknown;

  static SafetyTier fromWire(String? wire) => switch (wire) {
        'contraindicated' => SafetyTier.contraindicated,
        'major' => SafetyTier.major,
        'moderate' => SafetyTier.moderate,
        'minor' => SafetyTier.minor,
        _ => SafetyTier.unknown,
      };

  /// True iff a finding of this tier HOLDS the Dispense CTA — exactly the set the
  /// server gate names (`contraindicated_blocked` / `unacknowledged_interaction`).
  /// [moderate] and [minor] appear in that gate ZERO times, so they never gate.
  bool get gates =>
      this == SafetyTier.contraindicated || this == SafetyTier.major;

  /// True iff a finding of this tier is drawn in the panel. [minor] is filtered out
  /// before render (D6-41); everything else renders.
  bool get isRendered => this != SafetyTier.minor && this != SafetyTier.unknown;
}

/// The recorded acknowledgement for ONE gating finding (D6-44): a SHORT CODED reason
/// (what satisfies the server gate — `interaction_ack` keyed by finding_id) plus an
/// OPTIONAL free-text note (encrypted at rest as `interaction_override_reason_cipher`;
/// NOT load-bearing — a note alone never satisfies the gate).
class InteractionAck {
  const InteractionAck({required this.code, this.note});

  /// The coded reason (the per-pair picker selection). Non-blank ⇒ the gate is
  /// satisfied for this finding_id (mirrors the server's `btrim(coded_reason) <> ''`).
  final String code;

  /// The optional free-text note. Never required; never satisfies the gate on its own.
  final String? note;

  bool get hasCode => code.trim().isNotEmpty;

  InteractionAck copyWith({String? code, String? note, bool clearNote = false}) =>
      InteractionAck(
        code: code ?? this.code,
        note: clearNote ? null : (note ?? this.note),
      );
}

/// One safety finding. `a`/`b` are the pair (drug×drug, drug×allergen, duplicate
/// ingredient/class, or a single unresolved product with `b == null`). [reason] is
/// the mechanism (the "risk" line); [action] is the curated per-pair management line
/// (D6-45's ONC 7th element — "what to do instead").
class SafetyFinding {
  const SafetyFinding({
    required this.findingId,
    required this.tier,
    required this.kind,
    required this.a,
    this.b,
    this.reason,
    this.action,
    this.source,
    this.crossReactivity,
    this.unverified = false,
  });

  /// The stable per-finding id (H8) — a coded reason recorded for this id satisfies
  /// the server gate for THIS finding only. Deterministic md5 over (kind, rule,
  /// ordered pair) server-side; never the bare rule id.
  final String findingId;
  final SafetyTier tier;

  /// `allergy` | `ddi` | `duplicate` | `unresolved`.
  final String kind;

  /// The pair labels. `a` is the target/prescribed product (or the allergen for an
  /// allergy finding); `b` is the other party (null for an unresolved product).
  final String a;
  final String? b;

  /// The mechanism ("why") — rendered as the risk line.
  final String? reason;

  /// The curated management / action line (…0103 `management`; D6-45 action element).
  final String? action;

  /// The exact source locator (SPL setid / MED-RT relation / computed).
  final String? source;

  /// Cross-reactivity note (allergy findings only).
  final String? crossReactivity;

  /// True when this is a name-only (unverified) duplicate — neither product resolved.
  final bool unverified;

  /// True iff this finding holds the CTA (contraindicated + major, incl. unresolved).
  bool get gates => tier.gates;

  factory SafetyFinding.fromJson(Map<String, dynamic> json) => SafetyFinding(
        findingId: json['finding_id'] as String? ?? '',
        tier: SafetyTier.fromWire(json['tier'] as String?),
        kind: json['kind'] as String? ?? 'ddi',
        a: (json['a'] as String?)?.trim().isNotEmpty == true
            ? json['a'] as String
            : '—',
        b: (json['b'] as String?)?.trim().isNotEmpty == true
            ? json['b'] as String
            : null,
        reason: json['reason'] as String?,
        action: json['action'] as String?,
        source: json['source'] as String?,
        crossReactivity: json['cross_reactivity'] as String?,
        unverified: json['unverified'] == true,
      );
}

/// The `coverage` block — WHAT the check could actually see (D6-37 / DF-85 / DF-86).
/// Surfaced HONESTLY: `checked.allergies == 0` while [recordAccessGranted] is false
/// means "we were not allowed to look", NOT "no known allergies".
class SafetyCoverage {
  const SafetyCoverage({
    this.activeMedsInUnion = 0,
    this.excludedVault = 0,
    this.excludedHidden = 0,
    this.excludedUnknownWindow = 0,
    this.recordAccess = 'denied',
    this.recordAccessBasis = 'none',
    this.allergyAccess = 'denied',
  });

  final int activeMedsInUnion;

  /// Vaulted meds excluded from the union (D6-37 — partial exclusion, PROCEEDS).
  final int excludedVault;

  /// Provider-hidden meds excluded from the union (D6-37 — partial, PROCEEDS).
  final int excludedHidden;

  /// Dispensed courses whose window is unknowable (NULL duration) — M-030.
  final int excludedUnknownWindow;

  /// 'granted' iff the medication read-back was permitted. When 'denied' the union is
  /// empty because the read was NOT permitted (the server fails CLOSED on this —
  /// `safety_check_failed`), never because the patient takes nothing else.
  final String recordAccess;

  /// Which authority permitted the read ('clinical_access' | 'pharmacy_safety_claim'
  /// | 'none').
  final String recordAccessBasis;

  /// 'granted' iff the allergy read-back was permitted (D6-50). Kept even when it
  /// always mirrors [recordAccess], so a future narrowing can never masquerade as
  /// "no allergies found".
  final String allergyAccess;

  /// The MEDICATION read-back was permitted — the server's gate for fail-closed.
  bool get recordAccessGranted => recordAccess == 'granted';

  /// The allergy read-back was permitted (D6-50).
  bool get allergyAccessGranted => allergyAccess == 'granted';

  /// D6-37: any hidden/vaulted record was excluded → the panel warns passively
  /// (WITHOUT revealing what/which) and dispensing PROCEEDS.
  bool get hasExcludedHiddenRecords => (excludedVault + excludedHidden) > 0;

  factory SafetyCoverage.fromJson(Map<String, dynamic> json) => SafetyCoverage(
        activeMedsInUnion: _int(json['active_meds_in_union']),
        excludedVault: _int(json['excluded_vault']),
        excludedHidden: _int(json['excluded_hidden']),
        excludedUnknownWindow: _int(json['excluded_unknown_window']),
        recordAccess: json['record_access'] as String? ?? 'denied',
        recordAccessBasis: json['record_access_basis'] as String? ?? 'none',
        allergyAccess: json['allergy_access'] as String? ?? 'denied',
      );
}

/// The whole safety-check result the panel renders and the CTA gate reads.
class MedicationSafetyResult {
  const MedicationSafetyResult({
    required this.allClear,
    required this.checkedAllergies,
    required this.checkedActiveMeds,
    required this.coverage,
    required this.findings,
    required this.resultDigest,
    this.honestyNote,
    this.fullyResolved = true,
  });

  /// The server's own boolean: nothing found AND everything resolved. NOT used to
  /// decide the panel's all-clear RENDER (that uses [renderedFindings]) because a
  /// minor-only result has `all_clear == false` yet renders as all-clear (D6-41).
  final bool allClear;
  final int checkedAllergies;
  final int checkedActiveMeds;
  final SafetyCoverage coverage;

  /// Every finding, highest-tier-first (server-ordered). Includes minor findings —
  /// filter with [renderedFindings] before drawing.
  final List<SafetyFinding> findings;

  /// The digest of the GATING set — sent back as `p_expected_result_digest` so the
  /// server rejects a preview→submit drift (`safety_findings_changed`).
  final String? resultDigest;
  final String? honestyNote;
  final bool fullyResolved;

  /// The findings the panel DRAWS — everything except minor (D6-41: minor is
  /// data-only, never rendered).
  List<SafetyFinding> get renderedFindings =>
      findings.where((f) => f.tier.isRendered).toList(growable: false);

  /// The findings that GATE — contraindicated + major (major includes every
  /// unresolved, M4). Moderate/minor never appear here.
  List<SafetyFinding> get gatingFindings =>
      findings.where((f) => f.gates).toList(growable: false);

  /// The contraindicated finding to HOIST (D6-45), if any.
  SafetyFinding? get contraindicated {
    for (final f in findings) {
      if (f.tier == SafetyTier.contraindicated) return f;
    }
    return null;
  }

  bool get hasContraindicated => contraindicated != null;

  /// The major/unresolved findings that need a recorded coded reason.
  List<SafetyFinding> get majorFindings =>
      findings.where((f) => f.tier == SafetyTier.major).toList(growable: false);

  /// True iff there is nothing to render (all-clear OR only minor findings — D6-41).
  bool get rendersAllClear => renderedFindings.isEmpty;

  factory MedicationSafetyResult.fromJson(Map<String, dynamic> json) {
    final checked = json['checked'] as Map<String, dynamic>? ?? const {};
    final honesty = json['honesty'] as Map<String, dynamic>? ?? const {};
    final rawFindings = json['findings'];
    return MedicationSafetyResult(
      allClear: json['all_clear'] == true,
      checkedAllergies: _int(checked['allergies']),
      checkedActiveMeds: _int(checked['active_meds']),
      coverage: SafetyCoverage.fromJson(
          json['coverage'] as Map<String, dynamic>? ?? const {}),
      findings: rawFindings is List
          ? rawFindings
              .whereType<Map<String, dynamic>>()
              .map(SafetyFinding.fromJson)
              .toList(growable: false)
          : const [],
      resultDigest: json['result_digest'] as String?,
      honestyNote: honesty['note'] as String?,
      fullyResolved:
          (json['verification'] as Map<String, dynamic>?)?['fully_resolved'] ==
              true,
    );
  }
}

/// The PURE gating decision the panel shows and the dispense CTA reads — it MIRRORS
/// the server's fail-CLOSED contract (…0105) EXACTLY, so the UI can never enable a
/// dispense the server would refuse (a divergence is a patient-safety defect):
///
///   * the check could not run (null [result]) → BLOCKED (fail-closed;
///     server `safety_check_failed`);
///   * `coverage.record_access != 'granted'` → BLOCKED (fail-closed; the server
///     RAISEs `safety_check_failed` with `record_access_denied`);
///   * any contraindicated finding → BLOCKED (server `contraindicated_blocked`);
///   * any major/unresolved without a recorded coded reason for its EXACT finding_id
///     → BLOCKED (server `unacknowledged_interaction`).
///
/// Moderate and minor findings, and the D6-37 coverage warning, NEVER affect this.
bool canDispense(
  MedicationSafetyResult? result,
  Map<String, InteractionAck> acks,
) {
  if (result == null) return false; // fail-closed: the check could not run
  if (!result.coverage.recordAccessGranted) return false; // fail-closed
  if (result.hasContraindicated) return false; // hard stop
  for (final f in result.gatingFindings) {
    if (f.tier == SafetyTier.contraindicated) return false;
    final ack = acks[f.findingId];
    if (ack == null || !ack.hasCode) return false; // major/unresolved unacknowledged
  }
  return true;
}

int _int(dynamic v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? 0,
      _ => 0,
    };
