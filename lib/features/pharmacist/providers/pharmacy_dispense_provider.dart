import 'dart:math' as math;

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/supabase_provider.dart';
import '../data/pharmacy_dispense_repository.dart';
import '../domain/dispense_draft.dart';
import '../domain/medication_safety.dart';

part 'pharmacy_dispense_provider.g.dart';

/// The injectable [PharmacyDispenseRepository]. keepAlive — the shared convention, and
/// the **keepAlive surface every preview/dispense routes through** (never an
/// autoDispose notifier method invoked from a transient re-auth sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, M-012). Mirrors [labResultRepositoryProvider].
@Riverpod(keepAlive: true)
PharmacyDispenseRepository pharmacyDispenseRepository(Ref ref) =>
    PharmacyDispenseRepository(ref.watch(supabaseClientProvider));

/// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
/// draftable shape, family-keyed by the `medication_requests` id, over a
/// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
/// the in-progress dispense form + the interaction acks survive backgrounding + a
/// failed dispense + a re-auth failure (never-lose-input, FND-07).
///
/// The dispense form has no per-field server write-through (unlike the labs per-row
/// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
/// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
/// holds the form state (always current in memory) and reconciles the safety preview.
@Riverpod(keepAlive: true)
class PharmacyDispenseNotifier extends _$PharmacyDispenseNotifier {
  DispenseDraft? get _draft => state.value;

  @override
  Future<DispenseDraft> build(String medicationRequestId) async {
    final repo = ref.read(pharmacyDispenseRepositoryProvider);

    // (1) The revealed post-claim header (drug + dosage + instructions + age/sex).
    final detail = await repo.openDetail(medicationRequestId);

    // (2) The fill-episode state (the next fill, the balance, the canonical unit).
    final fill = await repo.loadFillState(medicationRequestId);

    // (3) The safety preview. The compute is fail-CLOSED (it PROPAGATES any error), so
    //     a failure here becomes the panel's fail-closed state — the header + form
    //     still load, but the CTA is blocked until Retry succeeds.
    MedicationSafetyResult? safety;
    var safetyFailed = false;
    try {
      safety = await repo.previewSafety(medicationRequestId);
    } catch (_) {
      safetyFailed = true;
    }

    return DispenseDraft(
      medicationRequestId: medicationRequestId,
      detail: detail,
      idempotencyKey: _newIdempotencyKey(),
      scriptDispenseUnit: fill.dispenseUnit,
      fillsAuthorized: fill.fillsAuthorized,
      fillNumberNext: fill.fillNumberNext,
      dispenseCount: fill.dispenseCount,
      dispensedTotal: fill.dispensedTotal,
      balanceThisFill: fill.balanceThisFill,
      prescriptionStatus: fill.prescriptionStatus,
      // The dispense rows so far (each with its id) — the D6-17 correction substrate.
      fills: fill.fills,
      // Pre-fill the quantity with the balance owed within the next fill (D6-12) and
      // the unit with the script's established unit (NOT dose_unit — that is strength).
      quantityValue: fill.balanceThisFill,
      quantityUnit: fill.dispenseUnit,
      safety: safety,
      safetyFailed: safetyFailed,
    );
  }

  // ── Form edits (in-memory; the draft is always current — no server round-trip) ──

  void updateQuantity(num? value) {
    final d = _draft;
    if (d == null) return;
    state = AsyncData(d.copyWith(
      quantityValue: value,
      clearQuantity: value == null,
      dirtyKeys: {...d.dirtyKeys, 'quantity'},
    ));
  }

  void updateUnit(String? value) {
    final d = _draft;
    if (d == null) return;
    final trimmed = value?.trim();
    state = AsyncData(d.copyWith(
      quantityUnit: trimmed,
      clearUnit: trimmed == null || trimmed.isEmpty,
      dirtyKeys: {...d.dirtyKeys, 'unit'},
    ));
  }

  void updateBrand(String? value) {
    final d = _draft;
    if (d == null) return;
    final trimmed = value?.trim();
    state = AsyncData(d.copyWith(
      dispensedBrandText: trimmed,
      clearBrand: trimmed == null || trimmed.isEmpty,
      dirtyKeys: {...d.dirtyKeys, 'brand'},
    ));
  }

  /// Records (or replaces) the coded reason + optional note for one gating finding
  /// (keyed by finding_id — H8). A RE-EDIT overwrites the prior value, so the DIRTY
  /// value is what a later submit sends (the C-1 flush lesson, M-024).
  void recordAck(String findingId, InteractionAck ack) {
    final d = _draft;
    if (d == null) return;
    state = AsyncData(d.copyWith(
      acks: {...d.acks, findingId: ack},
      dirtyKeys: {...d.dirtyKeys, 'ack:$findingId'},
    ));
  }

  void clearAck(String findingId) {
    final d = _draft;
    if (d == null) return;
    final next = {...d.acks}..remove(findingId);
    state = AsyncData(d.copyWith(acks: next));
  }

  /// Re-runs the safety preview against the ACTUALLY-DISPENSED product (H4) — invoked
  /// when the substitution/dispensed product changes, and as the fail-closed Retry.
  /// Prunes acks whose finding_id no longer gates (so a stale ack can never silently
  /// satisfy a gate — the server also rejects it via H8). A failure sets the
  /// fail-CLOSED flag (CTA blocked + Retry), never a blind dispense.
  Future<void> refreshSafety() async {
    final d = _draft;
    if (d == null) return;
    final repo = ref.read(pharmacyDispenseRepositoryProvider);
    try {
      final safety = await repo.previewSafety(
        d.medicationRequestId,
        dispensedIngredientRxcuis: d.dispensedIngredientRxcuis,
      );
      final current = _draft;
      if (current == null) return;
      final gatingIds = {for (final f in safety.gatingFindings) f.findingId};
      final prunedAcks = {
        for (final e in current.acks.entries)
          if (gatingIds.contains(e.key)) e.key: e.value,
      };
      state = AsyncData(current.copyWith(
        safety: safety,
        safetyFailed: false,
        acks: prunedAcks,
      ));
    } catch (_) {
      final current = _draft;
      if (current != null) {
        state = AsyncData(current.copyWith(clearSafety: true, safetyFailed: true));
      }
    }
  }

  /// Corrects a completed dispense — marks it **entered-in-error** (D6-17) through the
  /// keepAlive [pharmacyDispenseRepositoryProvider], then HARD-RELOADS the draft. The
  /// reload is deliberate: a correction can reopen the script (`active`) and change the
  /// fill maths + safety picture, so the whole [build] bootstrap re-runs (fill history +
  /// balance + preview) — the corrected row then renders its entered-in-error state.
  ///
  /// This is invoked from the screen AFTER a transient confirm sheet returns; the RPC
  /// runs through the keepAlive REPOSITORY (M-012 — never an autoDispose method from the
  /// sheet), and the caller captures navigator/messenger handles before the await and
  /// pops the sheet before this invalidates the route (M-032). Rethrows a
  /// [PharmacyDispenseException] so the screen can render the failure without reloading.
  Future<void> correctFill(String dispenseId) async {
    final repo = ref.read(pharmacyDispenseRepositoryProvider);
    await repo.markDispenseEnteredInError(dispenseId);
    reload();
  }

  /// Re-runs the whole [build] bootstrap (a hard reload).
  void reload() => ref.invalidateSelf();

  /// A client-generated, per-draft-session STABLE idempotency key (H2). Kept for the
  /// lifetime of this keepAlive draft, so a retry after a dropped connection replays
  /// idempotently instead of double-dispensing.
  static String _newIdempotencyKey() {
    final rand = math.Random();
    final a = rand.nextInt(1 << 32).toRadixString(16);
    final b = rand.nextInt(1 << 32).toRadixString(16);
    return 'disp-${DateTime.now().microsecondsSinceEpoch}-$a$b';
  }
}
