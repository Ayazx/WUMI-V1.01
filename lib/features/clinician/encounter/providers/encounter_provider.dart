import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../../../../core/auth/account_scope.dart';
import '../data/encounter_draft_store.dart';
import '../data/encounter_repository.dart';
import '../domain/encounter_draft.dart';
import '../domain/standard_vitals.dart';

export '../../../medical_info/providers/medical_info_provider.dart'
    show codedCatalogRepositoryProvider;

part 'encounter_provider.g.dart';

/// The identifying arguments for one encounter form (the family key). [encounterId]
/// is null when the screen opens on a not-yet-created encounter (the fast-path /
/// debug seed); it is set from the treatment bootstrap when the record's "Document
/// encounter" action opens an already-in-progress encounter.
typedef EncounterArgs = ({
  String? encounterId,
  String patientId,
  String organizationId,
  String? patientName,
  // D4-35 care-thread links — non-null only when this visit is a follow-up booked
  // FROM another visit; threaded silently to api_save_encounter on finalize.
  String? partOfEncounterId,
  String? episodeOfCareId,
});

/// The injectable [EncounterRepository]. keepAlive — the shared convention.
@Riverpod(keepAlive: true)
EncounterRepository encounterRepository(Ref ref) =>
    EncounterRepository(ref.watch(supabaseClientProvider));

/// The injectable ENCRYPTED local draft store (D4-32). keepAlive.
@Riverpod(keepAlive: true)
EncounterDraftStore encounterDraftStore(Ref ref) {
  final auth = ref.watch(supabaseClientProvider).auth;
  return EncounterDraftStore(ownerId: ref.watch(localAccountIdProvider), currentOwner: () => auth.currentUser?.id);
}

/// The immutable state of the encounter documentation form.
class EncounterFormState {
  const EncounterFormState({
    required this.draft,
    this.submitting = false,
    this.actionError,
    this.restorable,
  });

  final EncounterDraft draft;

  /// Pulses true while the finalize/addendum multi-step write is in flight.
  final bool submitting;

  /// The last write failure (localized by the screen); the draft is kept.
  final EncounterErrorKind? actionError;

  /// A restorable draft found in the encrypted local store on open (D4-32) — the
  /// screen shows the "You have an unsaved encounter…" banner offering Resume/Discard.
  /// Null once resolved (resumed or discarded).
  final EncounterDraft? restorable;

  EncounterFormState copyWith({
    EncounterDraft? draft,
    bool? submitting,
    EncounterErrorKind? actionError,
    bool clearActionError = false,
    EncounterDraft? restorable,
    bool clearRestorable = false,
  }) =>
      EncounterFormState(
        draft: draft ?? this.draft,
        submitting: submitting ?? this.submitting,
        actionError: clearActionError ? null : (actionError ?? this.actionError),
        restorable: clearRestorable ? null : (restorable ?? this.restorable),
      );
}

/// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
/// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
/// (Task 3), and the finalize/addendum server writes are online-only. On finalize
/// it persists the header (create/update → mints the …0038 grant), then every
/// diagnosis, then every entered vital, then flips to finished — a single terminal
/// commit (no double-persist; finalize is not repeatable).
@riverpod
class EncounterNotifier extends _$EncounterNotifier {
  late EncounterArgs _args;
  Timer? _saveTimer;
  static const Duration _debounce = Duration(milliseconds: 900);

  @override
  EncounterFormState build(EncounterArgs args) {
    _args = args;
    ref.watch(encounterDraftStoreProvider);
    ref.onDispose(() => _saveTimer?.cancel());
    _loadBands();
    _restore();
    if (args.encounterId != null) {
      _hydrateUpdatedAt(args.encounterId!);
    }
    return EncounterFormState(
      draft: EncounterDraft(
        encounterId: args.encounterId,
        patientId: args.patientId,
        organizationId: args.organizationId,
        patientName: args.patientName,
        vitals: kStandardVitals,
      ),
    );
  }

  Future<String?> _safeFetchUpdatedAt(
      EncounterRepository repo, String encounterId) async {
    try {
      return await repo.fetchEncounterUpdatedAt(encounterId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _hydrateUpdatedAt(String encounterId) async {
    final ts = await _safeFetchUpdatedAt(
        ref.read(encounterRepositoryProvider), encounterId);
    if (!ref.mounted || ts == null) return;
    if (state.draft.updatedAt == null) {
      state = state.copyWith(draft: state.draft.copyWith(updatedAt: ts));
    }
  }

  /// Refreshes the optimistic lock token after an [EncounterErrorKind.conflict].
  Future<void> reloadVersion() async {
    final id = state.draft.encounterId;
    if (id == null) return;
    final ts =
        await _safeFetchUpdatedAt(ref.read(encounterRepositoryProvider), id);
    if (!ref.mounted || ts == null) return;
    state = state.copyWith(
      draft: state.draft.copyWith(updatedAt: ts),
      clearActionError: true,
    );
  }

  /// Loads any saved local draft on open; if it has real content, offers it as a
  /// [EncounterFormState.restorable] (the screen's Resume/Discard banner). Never
  /// auto-overwrites the fresh form.
  Future<void> _restore() async {
    final saved = await ref
        .read(encounterDraftStoreProvider)
        .load(_args.patientId, _args.encounterId);
    if (!ref.mounted || saved == null || !_hasContent(saved)) return;
    state = state.copyWith(restorable: saved);
  }

  static bool _hasContent(EncounterDraft d) =>
      (d.reason?.trim().isNotEmpty ?? false) ||
      (d.note?.trim().isNotEmpty ?? false) ||
      (d.assessment?.trim().isNotEmpty ?? false) ||
      d.diagnoses.isNotEmpty ||
      d.vitals.any((v) => v.value != null);

  /// Applies the restorable draft to the form (the banner's Resume).
  void resumeRestore() {
    final r = state.restorable;
    if (r == null) return;
    state = state.copyWith(draft: r, clearRestorable: true);
  }

  /// Drops the restorable draft + wipes it from the store (the banner's Discard).
  Future<void> discardRestore() async {
    await ref
        .read(encounterDraftStoreProvider)
        .clear(_args.patientId, _args.encounterId);
    state = state.copyWith(clearRestorable: true);
  }

  /// Debounced encrypted auto-save (~900ms) — bounds secure-storage write
  /// amplification (Review LOW) while surviving backgrounding.
  void _scheduleSave() {
    _saveTimer?.cancel();
    final store = ref.read(encounterDraftStoreProvider);
    _saveTimer = Timer(_debounce, () async {
      if (!ref.mounted || !identical(store, ref.read(encounterDraftStoreProvider))) return;
      final d = state.draft;
      if (d.isReadOnly) return;
      await store.save(d);
    });
  }

  /// Merges the non-PHI normal bands (reference_ranges) into the standard vitals
  /// so an entered value can surface the out-of-range chip.
  Future<void> _loadBands() async {
    final bands =
        await ref.read(encounterRepositoryProvider).loadReferenceRanges();
    if (!ref.mounted || bands.isEmpty) return;
    final merged = [
      for (final v in state.draft.vitals)
        bands[v.loincCode] == null
            ? v
            : v.copyWith(
                normalLow: bands[v.loincCode]!.normalLow,
                normalHigh: bands[v.loincCode]!.normalHigh,
              ),
    ];
    state = state.copyWith(draft: state.draft.copyWith(vitals: merged));
  }

  // ── Local edits (auto-saved to the encrypted local draft in Task 3) ─────────

  void setClass(String classCode) => _touch((d) => d.copyWith(classCode: classCode));
  void setReason(String? v) => _touch((d) => d.copyWith(reason: v));
  void setNote(String? v) => _touch((d) => d.copyWith(note: v));
  void setAssessment(String? v) => _touch((d) => d.copyWith(assessment: v));

  void addDiagnosis(EncounterDiagnosis dx) => _touch(
      (d) => d.copyWith(diagnoses: [...d.diagnoses, dx]));

  void removeDiagnosis(int index) => _touch((d) => d.copyWith(
      diagnoses: [...d.diagnoses]..removeAt(index)));

  void addVital(VitalEntry vital) =>
      _touch((d) => d.copyWith(vitals: [...d.vitals, vital]));

  void removeVital(String loincCode) => _touch((d) => d.copyWith(
      vitals: d.vitals.where((v) => v.loincCode != loincCode).toList()));

  /// Sets (or clears, when [value] is null) a vital's value; recomputes BMI when
  /// weight + height are both present (D4-17 "height→BMI").
  void setVitalValue(String loincCode, double? value) {
    _touch((d) {
      final next = [
        for (final v in d.vitals)
          v.loincCode == loincCode
              ? (value == null ? v.cleared() : v.copyWith(value: value))
              : v,
      ];
      return d.copyWith(vitals: _withComputedBmi(next));
    });
  }

  List<VitalEntry> _withComputedBmi(List<VitalEntry> vitals) {
    final weight = _valueFor(vitals, StandardVitalCodes.weight);
    final heightCm = _valueFor(vitals, StandardVitalCodes.height);
    if (weight == null || heightCm == null || heightCm <= 0) return vitals;
    final heightM = heightCm / 100.0;
    final bmi = (weight / (heightM * heightM));
    return [
      for (final v in vitals)
        v.loincCode == StandardVitalCodes.bmi
            ? v.copyWith(value: double.parse(bmi.toStringAsFixed(1)))
            : v,
    ];
  }

  double? _valueFor(List<VitalEntry> vitals, String loinc) {
    for (final v in vitals) {
      if (v.loincCode == loinc) return v.value;
    }
    return null;
  }

  void _touch(EncounterDraft Function(EncounterDraft) mutate) {
    if (state.draft.isReadOnly) return;
    state = state.copyWith(
      draft: mutate(state.draft).copyWith(lastSavedAt: DateTime.now()),
      clearActionError: true,
    );
    _scheduleSave();
  }

  // ── Server writes (online-only, D4-32) ──────────────────────────────────────

  /// Persists the whole encounter then finalizes it. Returns true on success.
  Future<bool> finalize() async {
    final s = state;
    if (s.submitting || s.draft.isReadOnly) return false;
    state = s.copyWith(submitting: true, clearActionError: true);
    final repo = ref.read(encounterRepositoryProvider);
    final d = s.draft;
    try {
      final id = await repo.saveEncounter(
        patientId: d.patientId,
        organizationId: d.organizationId,
        classCode: d.classCode,
        reason: d.reason,
        note: d.note,
        assessment: d.assessment,
        encounterId: d.encounterId,
        // D4-35: thread the source-visit links (silent on a plain visit; the RPC
        // COALESCEs on the UPDATE path so a re-save never clears them).
        partOfEncounterId: _args.partOfEncounterId,
        episodeOfCareId: _args.episodeOfCareId,
        expectedUpdatedAt: d.encounterId != null ? d.updatedAt : null,
      );
      final latestUpdatedAt = await _safeFetchUpdatedAt(repo, id);
      // Idempotency (fix): persist the created id into the draft IMMEDIATELY, before
      // the child diagnosis/vital/finalize RPCs run. If one of them throws, the
      // `on EncounterException` catch keeps the draft — and now that draft carries the
      // real encounterId, so the debounced local save persists it and a retry
      // UPDATEs THIS encounter (idempotent) instead of creating a SECOND in-progress
      // encounter (which would orphan the first with its partial diagnoses).
      state = state.copyWith(
        draft: state.draft.copyWith(
          encounterId: id,
          updatedAt: latestUpdatedAt,
        ),
      );
      var rank = 1;
      for (final dx in d.diagnoses) {
        await repo.addDiagnosis(
          encounterId: id,
          system: dx.codeSystem,
          code: dx.codeCode,
          display: dx.display,
          rank: rank++,
          note: dx.isCoded ? dx.note : (dx.note ?? dx.display),
        );
      }
      for (final v in d.vitals) {
        if (v.value != null) {
          await repo.recordObservation(
            encounterId: id,
            codeSystem: 'http://loinc.org',
            codeCode: v.loincCode,
            codeDisplay: v.label,
            value: v.value!,
            unit: v.unit,
          );
        }
      }
      await repo.finalizeEncounter(encounterId: id);
      // Committed to the server — drop the local draft (and cancel a pending save).
      _saveTimer?.cancel();
      await ref
          .read(encounterDraftStoreProvider)
          .clear(_args.patientId, _args.encounterId);
      if (!ref.mounted) return true;
      state = state.copyWith(
        submitting: false,
        draft: d.copyWith(
            encounterId: id, lifecycle: EncounterLifecycle.finalized),
      );
      return true;
    } on EncounterException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(submitting: false, actionError: e.kind);
      return false;
    }
  }

  /// Discards the whole draft — cancels a pending save and wipes the local blob
  /// (the "Discard draft" destructive action; the screen then pops).
  Future<void> discardDraft() async {
    _saveTimer?.cancel();
    await ref
        .read(encounterDraftStoreProvider)
        .clear(_args.patientId, _args.encounterId);
  }

  /// Appends a timestamped addendum to a finalized encounter (flips to amended).
  Future<bool> addAddendum(String text) async {
    final s = state;
    final id = s.draft.encounterId;
    if (s.submitting || id == null) return false;
    state = s.copyWith(submitting: true, clearActionError: true);
    try {
      await ref.read(encounterRepositoryProvider)
          .addAddendum(encounterId: id, text: text);
      if (!ref.mounted) return true;
      state = state.copyWith(
        submitting: false,
        draft: state.draft.copyWith(lifecycle: EncounterLifecycle.amended),
      );
      return true;
    } on EncounterException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(submitting: false, actionError: e.kind);
      return false;
    }
  }
}
