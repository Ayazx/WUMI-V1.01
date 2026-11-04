import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/lab_result_repository.dart';
import '../domain/lab_result_draft.dart';

part 'lab_result_provider.g.dart';

/// The injectable [LabResultRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface every row/sheet write (upsert · amend · attach · soft-remove ·
/// publish) routes through** (never an autoDispose notifier method invoked from a
/// transient sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-05-33). Mirrors
/// [labOrderRepositoryProvider] / `orderRepositoryProvider`.
@Riverpod(keepAlive: true)
LabResultRepository labResultRepository(Ref ref) =>
    LabResultRepository(ref.watch(supabaseClientProvider));

/// The draftable result-form notifier (LAB-03, Locked Composition ③) — the
/// `order_provider` draftable shape, family-keyed by the order id, over an async
/// [LabResultDraft.loadDraft] bootstrap (C4). **keepAlive** so the entered draft
/// survives backgrounding + a "Save draft & close" round-trip (D5-13): the notifier
/// state holds the values while the app is alive; each committed change ALSO
/// write-throughs to the server (the durable store the publish gate reads).
///
/// Row edits go through [updateRow] (state-only, instant flag preview) + [commitRow]
/// (the server upsert). Sheet/CTA writes (attach · soft-remove · publish) are done by
/// the SCREEN against the keepAlive [labResultRepositoryProvider] directly; this
/// notifier only reconciles their state ([addAttachment] / [removeAttachment]).
@Riverpod(keepAlive: true)
class LabResultNotifier extends _$LabResultNotifier {
  /// Keys of rows edited in memory since their last successful [commitRow] (C-1).
  /// A re-edited ALREADY-committed row (e.g. glucose 90→900) has a non-null
  /// `observationId`, so the old publish-flush — which only committed rows whose
  /// `observationId` was still NULL — skipped it and finalized the STALE value.
  /// [commitPending] now flushes every dirty key. Cleared on a fresh [build] (a
  /// reload discards the in-memory edits) and per row on a successful [commitRow].
  final Set<String> _dirty = <String>{};

  /// Specimen (D5-12) is edited in-memory ([updateSpecimen]) and persisted on blur /
  /// before publish ([commitSpecimen]) — NOT per keystroke (W-6: the old setSpecimen
  /// wrote to the server on every keystroke, so on flaky links an out-of-order
  /// completion could persist a stale prefix, e.g. "Seru" after "Serum"). The dirty
  /// flag + an in-flight guard serialize saves (last-write-wins, no overlap).
  bool _specimenDirty = false;
  bool _savingSpecimen = false;

  @override
  Future<LabResultDraft> build(String orderId) async {
    _dirty.clear();
    _specimenDirty = false;
    final repo = ref.read(labResultRepositoryProvider);
    // (1) The panel-seeded base (audited header + get-or-create report + panel_components
    //     seed, C4). A real load failure (offline / not-holding) propagates → error state.
    final base = await repo.loadDraft(orderId);
    // (2) Re-hydrate the already-entered draft (…0090) onto the seed so it survives an app
    //     restart. Defensive: a re-hydration failure NEVER blanks the grid (falls back to base).
    return _rehydrateDraft(repo, base);
  }

  /// Merges the report's already-persisted draft observations (`api_get_lab_result_draft`,
  /// …0090) back onto the panel-seeded [base] so a re-opened draft survives a full app
  /// restart (D5-13): the entered values / units / ranges / interpretations / notes
  /// re-hydrate onto their rows, and any manually-added (non-panel) analyte re-appears as
  /// a new row (a coded one with its value-set dropdown re-fetched, C15 — mirroring
  /// [addAnalyte]). A report with NO observations returns [base] unchanged (no regression),
  /// and an RPC/parse failure falls back to the panel seed — re-hydration must NEVER blank
  /// the entered grid (the durable server store is untouched either way).
  Future<LabResultDraft> _rehydrateDraft(
      LabResultRepository repo, LabResultDraft base) async {
    try {
      final observations =
          await repo.loadDraftObservations(base.diagnosticReportId);
      if (observations.isEmpty) return base;
      // Pre-fetch the coded value set for each manually-added (non-panel) coded analyte so
      // its re-appeared row gets its Reactive/Non-reactive dropdown (C15); matched panel
      // rows keep their already-seeded options.
      final existingKeys = {for (final r in base.rows) r.key};
      final valueSets = <String, List<CodedAnswer>>{};
      for (final o in observations) {
        if (!existingKeys.contains(o.key) &&
            o.valueType == LabValueType.codeable &&
            (o.valueCodeableCode?.isNotEmpty ?? false)) {
          valueSets[o.codeCode] = await repo.loadValueSet(o.codeCode);
        }
      }
      return base.copyWith(
          rows: rehydrateRows(base.rows, observations, valueSets));
    } catch (_) {
      return base; // a re-hydration failure must not blank the entered grid
    }
  }

  LabResultDraft? get _draft => state.value;

  // ── Row edits ───────────────────────────────────────────────────────────────

  /// Applies an in-memory row update (instant auto-flag preview) WITHOUT a network
  /// round-trip — the caller [commitRow]s to persist (onEditingComplete / on a
  /// discrete change). Clears any prior save error.
  void updateRow(AnalyteRow row) {
    final draft = _draft;
    if (draft == null) return;
    _dirty.add(row.key); // an unsaved edit — commitPending must flush it (C-1)
    state = AsyncData(draft.replaceRow(row));
  }

  /// Persists the row for [key] via the keepAlive repository (`api_upsert_result_
  /// observation`, p_note C12). Upserts only a TOUCHED row (a real value, an existing
  /// persisted row, or a note/override) so untouched seeded rows never create blank
  /// observations. Stores the returned observation id (enables [amend]); a failure
  /// sets `saveError` (the entered value is kept).
  Future<void> commitRow(String key) async {
    final draft = _draft;
    if (draft == null) return;
    final row = draft.rowFor(key);
    if (row == null) return;
    final touched = row.hasValue ||
        row.observationId != null ||
        (row.note != null && row.note!.trim().isNotEmpty) ||
        row.interpretationOverridden;
    if (!touched) return;
    try {
      final obsId = await ref.read(labResultRepositoryProvider).upsertObservation(
            serviceRequestId: draft.serviceRequestId,
            diagnosticReportId: draft.diagnosticReportId,
            row: row,
          );
      _dirty.remove(key); // persisted — no longer a pending edit (C-1)
      final current = _draft;
      if (current == null) return;
      final latest = current.rowFor(key);
      if (latest != null && latest.observationId == null) {
        state = AsyncData(current.replaceRow(latest.withObservationId(obsId)));
      }
    } on LabResultException catch (e) {
      final current = _draft;
      if (current != null) {
        state = AsyncData(current.copyWith(saveError: e.kind.name));
      }
    }
  }

  /// Flushes every row with unsaved edits to the server before a publish / save-draft
  /// (idempotent upsert). Catches BOTH a first-time value typed but not yet blurred AND
  /// a RE-EDITED already-committed row (C-1): the sticky Publish/Save button never
  /// unfocuses the field, so no `onEditingComplete`→[commitRow] fires — the corrected
  /// value must still be persisted or the DB finalizes the stale one. Returns false if
  /// any commit failed.
  Future<bool> commitPending() async {
    final draft = _draft;
    if (draft == null) return false;
    for (final row in draft.rows) {
      // Dirty keys cover re-edits of committed rows; the observationId==null clause is a
      // belt-and-suspenders for any first-time value not routed through updateRow.
      if (_dirty.contains(row.key) ||
          (row.hasValue && row.observationId == null)) {
        await commitRow(row.key);
      }
    }
    await commitSpecimen(); // flush a typed-but-unblurred specimen too (W-6)
    return _draft?.saveError == null;
  }

  /// Adds a custom analyte to the grid (D5-06 LOINC picker) — a fresh seeded row
  /// (deduped by LOINC). Fetches the analyte's coded value set (C15) so a
  /// manually-added coded test (e.g. HBsAg) defaults to its Reactive/Non-reactive
  /// dropdown rather than a dead-end numeric line — matching the panel-seed path.
  /// Re-reads + re-dedupes the draft AFTER the await (the network gap could have
  /// mutated it); an analyte with no value set stays a numeric line.
  Future<void> addAnalyte({
    required String system,
    required String code,
    required String display,
  }) async {
    final draft = _draft;
    if (draft == null) return;
    final key = '$system|$code';
    if (draft.rows.any((r) => r.key == key)) return;
    // C15: fetch the coded value set so a manually-added coded test (e.g. HBsAg)
    // defaults to its Reactive/Non-reactive dropdown, not a dead-end numeric line.
    final coded =
        await ref.read(labResultRepositoryProvider).loadValueSet(code);
    final latest = _draft;
    if (latest == null || latest.rows.any((r) => r.key == key)) return;
    state = AsyncData(latest.copyWith(
      rows: [
        ...latest.rows,
        AnalyteRow.seed(
            system: system, code: code, display: display, codedOptions: coded),
      ],
      clearSaveError: true,
    ));
  }

  /// Removes an analyte row from the grid (D5-06). Client-side only — a not-yet-valued
  /// line the lab added or does not want; a persisted value is left server-side (no
  /// delete-observation RPC — it simply is not published unless re-added with a value).
  void removeAnalyte(String key) {
    final draft = _draft;
    if (draft == null) return;
    _dirty.remove(key); // the row is gone — nothing to flush (C-1)
    state = AsyncData(draft.copyWith(
      rows: draft.rows.where((r) => r.key != key).toList(growable: false),
      clearSaveError: true,
    ));
  }

  // ── Specimen ──────────────────────────────────────────────────────────────

  /// Updates the specimen (D5-12) in-memory only — instant preview, NO network. The
  /// screen persists on blur via [commitSpecimen], and [commitPending] flushes it
  /// before publish (W-6: the old setSpecimen wrote per keystroke → out-of-order
  /// stale writes on flaky connectivity).
  void updateSpecimen(LabSpecimen specimen) {
    final draft = _draft;
    if (draft == null) return;
    _specimenDirty = true;
    state = AsyncData(draft.copyWith(specimen: specimen, clearSaveError: true));
  }

  /// Persists the current specimen via the get-or-create-report RPC (the note is
  /// encrypted server-side, C12) — called on blur / a discrete pick / before publish.
  /// Serialized so overlapping saves can't land out of order, and re-saves if the
  /// specimen changed mid-flight (last-write-wins). A no-op when nothing changed.
  Future<void> commitSpecimen() async {
    if (!_specimenDirty || _savingSpecimen) return;
    _savingSpecimen = true;
    try {
      while (_specimenDirty) {
        _specimenDirty = false;
        final draft = _draft;
        if (draft == null) break;
        await ref.read(labResultRepositoryProvider).saveSpecimen(
              serviceRequestId: draft.serviceRequestId,
              specimen: draft.specimen,
            );
      }
    } on LabResultException catch (e) {
      _specimenDirty = true; // unsaved — allow a later retry (blur / publish)
      final current = _draft;
      if (current != null) {
        state = AsyncData(current.copyWith(saveError: e.kind.name));
      }
    } finally {
      _savingSpecimen = false;
    }
  }

  // ── Attachments (state reconcile — the SCREEN does the keepAlive-repo call) ──

  /// Records a newly-saved attachment in the draft (the screen already ran the
  /// keepAlive-repo attach + captured handles before awaits).
  void addAttachment(LabAttachment attachment) {
    final draft = _draft;
    if (draft == null) return;
    state = AsyncData(draft.copyWith(
      attachments: [...draft.attachments, attachment],
      clearSaveError: true,
    ));
  }

  /// Drops a soft-removed attachment from the draft (the screen already ran the
  /// keepAlive-repo soft-remove).
  void removeAttachment(String attachmentId) {
    final draft = _draft;
    if (draft == null) return;
    state = AsyncData(draft.copyWith(
      attachments:
          draft.attachments.where((a) => a.id != attachmentId).toList(growable: false),
      clearSaveError: true,
    ));
  }

  /// Clears the transient save-error flag (after the screen surfaces it).
  void clearSaveError() {
    final draft = _draft;
    if (draft == null) return;
    state = AsyncData(draft.copyWith(clearSaveError: true));
  }

  /// Re-runs the [loadDraft] bootstrap (Retry from the error state).
  void reload() => ref.invalidateSelf();
}

/// Re-hydrates [baseRows] (the panel seed) with the report's persisted draft
/// [observations] (…0090): each observation's typed value / unit / range /
/// interpretation / note is applied onto its matching row (by analyte LOINC), and an
/// observation with NO matching panel row (a manually-added analyte) is APPENDED as a
/// fresh row — a coded one seeded with its [valueSets] options (C15). Panel order is
/// preserved; appended rows follow in observation order. A pure function → directly
/// testable, and the merge stays outside the network layer.
List<AnalyteRow> rehydrateRows(
  List<AnalyteRow> baseRows,
  List<DraftObservation> observations,
  Map<String, List<CodedAnswer>> valueSets,
) {
  if (observations.isEmpty) return baseRows;
  final byKey = {for (final r in baseRows) r.key: r};
  final order = [for (final r in baseRows) r.key];
  for (final obs in observations) {
    final existing = byKey[obs.key];
    if (existing != null) {
      byKey[obs.key] = _applyObservation(existing, obs);
    } else {
      // A manually-added (non-panel) analyte the lab entered — re-appear it as a fresh
      // seeded row (a coded one carries its re-fetched value-set dropdown), then apply.
      final coded = obs.valueType == LabValueType.codeable
          ? (valueSets[obs.codeCode] ?? const <CodedAnswer>[])
          : const <CodedAnswer>[];
      final seed = AnalyteRow.seed(
        system: obs.codeSystem,
        code: obs.codeCode,
        display: (obs.codeDisplay?.trim().isNotEmpty ?? false)
            ? obs.codeDisplay!
            : obs.codeCode,
        codedOptions: coded,
      );
      byKey[obs.key] = _applyObservation(seed, obs);
      order.add(obs.key);
    }
  }
  return [for (final k in order) byKey[k]!];
}

/// Applies one persisted [obs] onto [base] via the targeted `with*` builders (so a field
/// CLEARS unambiguously): value type → unit → range → the typed value (which
/// auto-recomputes the unit-guarded interpretation, D5-11) → a MANUAL override /
/// directional critical (preserved — the auto recompute only ever yields N/L/H, so it
/// would DOWNGRADE a stored LL/HH or overridden-A) → the per-analyte note → the
/// observation id (enables a later amend, D5-18, and marks the row committed).
AnalyteRow _applyObservation(AnalyteRow base, DraftObservation obs) {
  var row = base;
  // The persisted value_type is authoritative (the lab may have switched it). Setting it
  // first CLEARS the value slots but preserves unit / range / note / coded options / id.
  if (row.valueType != obs.valueType) row = row.withValueType(obs.valueType);
  // Unit + range BEFORE the value so the auto-interpretation has them when it recomputes.
  row = row.withUnit(obs.unit);
  row = row.withRange(low: obs.rangeLow, high: obs.rangeHigh, unit: obs.rangeUnit);
  row = switch (obs.valueType) {
    LabValueType.quantity => row.withQuantity(obs.valueQuantity),
    LabValueType.integer => row.withInteger(obs.valueInteger),
    LabValueType.boolean => row.withBoolean(obs.valueBoolean),
    LabValueType.string => row.withStringValue(obs.valueString),
    LabValueType.codeable => (obs.valueCodeableCode?.isNotEmpty ?? false)
        ? row.withCoded(CodedAnswer(
            system: obs.valueCodeableSystem ?? '',
            code: obs.valueCodeableCode!,
            display: (obs.valueCodeableDisplay?.trim().isNotEmpty ?? false)
                ? obs.valueCodeableDisplay!
                : obs.valueCodeableCode!,
          ))
        : row,
  };
  // Preserve a manual override (incl. overridden-'A' ⇒ critical, C11) or a directional
  // critical (LL/HH, stored without the overridden marker) — never let the auto flag win.
  if (obs.interpretationOverridden && obs.interpretation != null) {
    row = row.withOverride(obs.interpretation);
  } else if (obs.interpretation == 'LL' || obs.interpretation == 'HH') {
    row = row.withOverride(obs.interpretation);
  }
  if (obs.note?.trim().isNotEmpty ?? false) row = row.withNote(obs.note);
  return row.withObservationId(obs.id);
}
