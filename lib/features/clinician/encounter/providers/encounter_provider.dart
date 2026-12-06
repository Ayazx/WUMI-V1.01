import 'dart:async';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../../../../core/auth/account_scope.dart';
import '../data/encounter_draft_store.dart';
import '../data/encounter_repository.dart';
import '../domain/consultation_document.dart';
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
  return EncounterDraftStore(
    ownerId: ref.watch(localAccountIdProvider),
    currentOwner: () => auth.currentUser?.id,
  );
}

/// The immutable state of the encounter documentation form.
class EncounterFormState {
  const EncounterFormState({
    required this.draft,
    this.submitting = false,
    this.loading = false,
    this.loadFailed = false,
    this.savingLocal = false,
    this.localSaveFailed = false,
    this.actionError,
    this.restorable,
  });

  final EncounterDraft draft;

  final bool loading;
  final bool loadFailed;
  final bool savingLocal;
  final bool localSaveFailed;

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
    bool? loading,
    bool? loadFailed,
    bool? savingLocal,
    bool? localSaveFailed,
    EncounterErrorKind? actionError,
    bool clearActionError = false,
    EncounterDraft? restorable,
    bool clearRestorable = false,
  }) => EncounterFormState(
    draft: draft ?? this.draft,
    submitting: submitting ?? this.submitting,
    loading: loading ?? this.loading,
    loadFailed: loadFailed ?? this.loadFailed,
    savingLocal: savingLocal ?? this.savingLocal,
    localSaveFailed: localSaveFailed ?? this.localSaveFailed,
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
  Future<void> Function()? _pendingAutosave;
  Future<void> _autosaveInFlight = Future.value();
  static const Duration _debounce = Duration(milliseconds: 900);

  @override
  EncounterFormState build(EncounterArgs args) {
    _args = args;
    ref.watch(encounterDraftStoreProvider);
    ref.onDispose(() => unawaited(flushLocalDraft()));
    _loadBands();
    _restore();
    if (args.encounterId != null) {
      unawaited(
        Future<void>.microtask(() async {
          if (!ref.mounted) return;
          await _loadConsultation(args.encounterId!);
        }),
      );
    }
    return EncounterFormState(
      loading: args.encounterId != null,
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
    EncounterRepository repo,
    String encounterId,
  ) async {
    try {
      return await repo.fetchEncounterUpdatedAt(encounterId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadConsultation(String encounterId) async {
    try {
      final snapshot = await ref
          .read(encounterRepositoryProvider)
          .readConsultation(
            encounterId: encounterId,
            organizationId: _args.organizationId,
          );
      if (!ref.mounted) return;
      if (snapshot.patientId != _args.patientId) {
        state = state.copyWith(loading: false, loadFailed: true);
        return;
      }
      state = state.copyWith(
        loading: false,
        loadFailed: false,
        clearActionError: true,
        draft: EncounterDraft(
          encounterId: encounterId,
          patientId: _args.patientId,
          organizationId: _args.organizationId,
          patientName: _args.patientName,
          classCode: snapshot.classCode,
          reason: snapshot.reason,
          note: snapshot.document == null ? snapshot.note : null,
          assessment: snapshot.assessment,
          consultation: snapshot.document,
          lifecycle: switch (snapshot.status) {
            'in-progress' => EncounterLifecycle.draft,
            'amended' => EncounterLifecycle.amended,
            _ => EncounterLifecycle.finalized,
          },
          vitals: state.draft.vitals,
          updatedAt: snapshot.updatedAt,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(loading: false, loadFailed: true);
    }
  }

  /// Loads the saved note and version together. A conflicting draft remains in
  /// the encrypted store and is not silently rebased over another clinician edit.
  Future<void> reloadVersion() async {
    final id = state.draft.encounterId;
    if (id == null || state.loading || state.submitting) return;
    if (!state.loadFailed && state.actionError == EncounterErrorKind.conflict) {
      await _cancelPendingSave();
      if (!ref.mounted) return;
      final local = state.draft;
      await ref.read(encounterDraftStoreProvider).save(local);
      if (!ref.mounted) return;
      state = state.copyWith(restorable: local);
    }
    state = state.copyWith(loading: true, loadFailed: false);
    await _loadConsultation(id);
  }

  /// Loads any saved local draft on open; if it has real content, offers it as a
  /// [EncounterFormState.restorable] (the screen's Resume/Discard banner). Never
  /// auto-overwrites the fresh form.
  Future<void> _restore() async {
    final saved = await ref
        .read(encounterDraftStoreProvider)
        .load(_args.patientId, _args.encounterId);
    if (!ref.mounted ||
        saved == null ||
        saved.patientId != _args.patientId ||
        saved.organizationId != _args.organizationId ||
        !_hasContent(saved)) {
      return;
    }
    state = state.copyWith(restorable: saved);
  }

  static bool _hasContent(EncounterDraft d) =>
      (d.reason?.trim().isNotEmpty ?? false) ||
      (d.note?.trim().isNotEmpty ?? false) ||
      (d.assessment?.trim().isNotEmpty ?? false) ||
      (d.consultation?.fields.isNotEmpty ?? false) ||
      d.diagnoses.isNotEmpty ||
      d.vitals.any((v) => v.value != null);

  /// Applies the restorable draft to the form (the banner's Resume).
  bool get canResumeRestore {
    final saved = state.restorable;
    if (saved == null ||
        state.loading ||
        state.loadFailed ||
        state.draft.isReadOnly) {
      return false;
    }
    return _args.encounterId == null ||
        saved.updatedAt == state.draft.updatedAt;
  }

  void resumeRestore() {
    final r = state.restorable;
    if (r == null || !canResumeRestore) return;
    state = state.copyWith(draft: r, clearRestorable: true);
  }

  /// Drops the restorable draft + wipes it from the store (the banner's Discard).
  Future<void> discardRestore() async {
    await ref
        .read(encounterDraftStoreProvider)
        .clear(_args.patientId, _args.encounterId);
    if (!ref.mounted) return;
    state = state.copyWith(clearRestorable: true);
  }

  /// Debounced encrypted auto-save (~900ms) — bounds secure-storage write
  /// amplification (Review LOW) while surviving backgrounding.
  void _scheduleSave() {
    _saveTimer?.cancel();
    final store = ref.read(encounterDraftStoreProvider);
    final draft = state.draft;
    final entryEncounterId = _args.encounterId;
    _pendingAutosave = () async {
      final saved = draft.copyWith(lastSavedAt: DateTime.now());
      try {
        if (entryEncounterId == null && draft.encounterId != null) {
          await store.saveFromNewEncounter(saved);
        } else {
          await store.save(saved);
        }
        if (ref.mounted && identical(state.draft, draft)) {
          state = state.copyWith(draft: saved, savingLocal: false);
        }
      } catch (_) {
        if (ref.mounted && identical(state.draft, draft)) {
          state = state.copyWith(savingLocal: false, localSaveFailed: true);
        }
      }
    };
    _saveTimer = Timer(_debounce, () => unawaited(flushLocalDraft()));
  }

  /// Writes the latest pending draft immediately on backgrounding or navigation.
  Future<void> flushLocalDraft() {
    _saveTimer?.cancel();
    final pending = _pendingAutosave;
    _pendingAutosave = null;
    if (pending != null) {
      _autosaveInFlight = _autosaveInFlight.then((_) => pending());
    }
    return _autosaveInFlight;
  }

  Future<void> _cancelPendingSave() {
    _saveTimer?.cancel();
    _pendingAutosave = null;
    return _autosaveInFlight;
  }

  /// Merges the non-PHI normal bands (reference_ranges) into the standard vitals
  /// so an entered value can surface the out-of-range chip.
  Future<void> _loadBands() async {
    final bands = await ref
        .read(encounterRepositoryProvider)
        .loadReferenceRanges();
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

  void setClass(String classCode) =>
      _touch((d) => d.copyWith(classCode: classCode));
  void setReason(String? v) => _touch((d) => d.copyWith(reason: v));
  void setNote(String? v) => _touch((d) => d.copyWith(note: v));
  void setAssessment(String? v) => _touch((d) => d.copyWith(assessment: v));

  void setConsultation(ConsultationDocument document) =>
      _touch((d) => d.copyWith(consultation: document));

  void addDiagnosis(EncounterDiagnosis dx) =>
      _touch((d) => d.copyWith(diagnoses: [...d.diagnoses, dx]));

  void removeDiagnosis(int index) =>
      _touch((d) => d.copyWith(diagnoses: [...d.diagnoses]..removeAt(index)));

  void addVital(VitalEntry vital) =>
      _touch((d) => d.copyWith(vitals: [...d.vitals, vital]));

  void removeVital(String loincCode) => _touch(
    (d) => d.copyWith(
      vitals: _withComputedBmi(
        d.vitals.where((v) => v.loincCode != loincCode).toList(),
      ),
    ),
  );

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
    final bmi =
        weight != null &&
            weight.isFinite &&
            weight > 0 &&
            heightCm != null &&
            heightCm.isFinite &&
            heightCm > 0
        ? weight / ((heightCm / 100) * (heightCm / 100))
        : null;
    return [
      for (final v in vitals)
        v.loincCode == StandardVitalCodes.bmi
            ? (bmi != null && bmi.isFinite
                  ? v.copyWith(value: double.parse(bmi.toStringAsFixed(1)))
                  : v.cleared())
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
    if (state.draft.isReadOnly ||
        state.loading ||
        state.loadFailed ||
        state.submitting ||
        state.restorable != null) {
      return;
    }
    state = state.copyWith(
      draft: mutate(state.draft),
      savingLocal: true,
      localSaveFailed: false,
      clearActionError: true,
    );
    _scheduleSave();
  }

  // ── Server writes (online-only, D4-32) ──────────────────────────────────────

  /// Persists the whole encounter then finalizes it. Returns true on success.
  Future<bool> finalize() async {
    final s = state;
    if (s.submitting || s.draft.isReadOnly || s.loading || s.loadFailed) {
      return false;
    }
    state = s.copyWith(submitting: true, clearActionError: true);
    final repo = ref.read(encounterRepositoryProvider);
    final d = s.draft;
    try {
      final document = d.consultation;
      if (document != null) return await _commitStructured(repo, d, document);
      final id = await repo.saveEncounter(
        patientId: d.patientId,
        organizationId: d.organizationId,
        classCode: d.classCode,
        reason: d.reason,
        note: d.note,
        assessment: d.assessment,
        encounterId: d.encounterId,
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
      await _cancelPendingSave();
      if (!ref.mounted) return true;
      await ref
          .read(encounterDraftStoreProvider)
          .clear(_args.patientId, _args.encounterId);
      if (!ref.mounted) return true;
      state = state.copyWith(
        submitting: false,
        draft: d.copyWith(
          encounterId: id,
          lifecycle: EncounterLifecycle.finalized,
        ),
      );
      return true;
    } on EncounterException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(submitting: false, actionError: e.kind);
      _scheduleSave();
      return false;
    }
  }

  Future<bool> _commitStructured(
    EncounterRepository repo,
    EncounterDraft draft,
    ConsultationDocument document,
  ) async {
    await _cancelPendingSave();
    if (!ref.mounted) return false;
    final store = ref.read(encounterDraftStoreProvider);
    final random = Random.secure();
    final requestKey =
        draft.submissionKey ??
        List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final pending = draft.copyWith(submissionKey: requestKey);
    state = state.copyWith(draft: pending);
    // Persist the complete pending request before any server write so a crash
    // and a lost response can be retried with the same key and content.
    try {
      if (_args.encounterId == null && pending.encounterId != null) {
        await store.saveFromNewEncounter(pending);
      } else {
        await store.save(pending);
      }
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(
          submitting: false,
          actionError: EncounterErrorKind.generic,
        );
      }
      return false;
    }
    if (!ref.mounted) return false;

    final legacy = draft.note;
    final committed = legacy == null || legacy.trim().isEmpty
        ? document
        : document.withField('legacy-note', 'Prior narrative note', legacy);
    final id = await repo.commitConsultation(
      draft: pending,
      document: committed,
      requestKey: requestKey,
      partOfEncounterId: _args.partOfEncounterId,
      episodeOfCareId: _args.episodeOfCareId,
    );
    if (!ref.mounted) return true;
    state = state.copyWith(
      submitting: false,
      savingLocal: false,
      localSaveFailed: false,
      draft: pending.copyWith(
        encounterId: id,
        lifecycle: EncounterLifecycle.finalized,
      ),
    );
    // A local keychain failure cannot turn a successful commit into a second
    // signing attempt. Retrying this request is safe if the stale blob remains.
    try {
      await store.clear(_args.patientId, _args.encounterId);
    } catch (_) {}
    return true;
  }

  /// Discards the whole draft — cancels a pending save and wipes the local blob
  /// (the "Discard draft" destructive action; the screen then pops).
  Future<void> discardDraft() async {
    await _cancelPendingSave();
    if (!ref.mounted) return;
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
      await ref
          .read(encounterRepositoryProvider)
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
