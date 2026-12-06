import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/auth/supabase_provider.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/clinical_form_scaffold.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../pharmacist/domain/medication_safety.dart';
import '../../../pharmacist/widgets/interaction_safety_panel.dart';
import '../../record/domain/clinician_summary.dart';
import '../../record/providers/clinician_record_provider.dart';
import '../data/eprescription_pdf_service.dart';
import '../data/prescribe_repository.dart';
import '../domain/prescription_draft.dart';
import '../providers/prescribe_provider.dart';
import 'widgets/allergy_banner.dart';
import 'widgets/dosage_form.dart';
import 'widgets/medicine_picker.dart';

/// The e-prescribe screen (RX-01, approved composition ⑧) — Treatment **A · Calm
/// Clinical** (flat) on the shared [ClinicalFormScaffold]: a PASSIVE amber allergies
/// banner always on top → a medicine search (RxNorm + formulary + free text) → the
/// structured dosage → and, on a drug↔allergen match, an inline red alert with the
/// Prescribe CTA DISABLED until an explicit, RECORDED override checkbox (D4-26).
/// **Doctor-only** — a nurse (no `medication_request.write`) sees the neutral
/// permission-denied copy; the DB is the real boundary (T-04-20). Tokens-only,
/// light + dark AA.
class PrescribeScreen extends ConsumerWidget {
  const PrescribeScreen({
    super.key,
    required this.encounterId,
    required this.patientId,
    this.correlationId,
    this.priorPrescriptionId,
    this.partOfEncounterId,
    this.episodeOfCareId,
  });

  /// The in-progress encounter the prescription attaches to (the RPC derives the
  /// patient/facility FROM it; it can only be written while it is in-progress).
  final String encounterId;

  /// The patient whose allergies (from `api_get_clinician_summary`) feed the D4-26
  /// match — threaded so the passive banner + the match run over the real record.
  final String patientId;

  /// The open's correlation id (from the bootstrap) — threaded so re-reading the
  /// summary REUSES the open's single audited READ (D4-10). Null on a debug deep-link.
  final String? correlationId;

  /// D4-35/36 care-thread links — non-null when this is a REFILL reached "Refill
  /// FROM a visit"; threaded silently (refill→original + follow-up→visit).
  final String? priorPrescriptionId;
  final String? partOfEncounterId;
  final String? episodeOfCareId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final canRx = ref.watch(canPrescribeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.prescribeTitle)),
      body: SafeArea(
        // Doctor-only, cosmetic gate (the DB is the boundary): a resolved `false`
        // (a nurse) shows the permission-denied copy; while loading — and for a
        // doctor — the form renders.
        child: canRx.maybeWhen(
          data: (allowed) => allowed
              ? _PrescribeForm(
                  encounterId: encounterId,
                  patientId: patientId,
                  correlationId: correlationId,
                  priorPrescriptionId: priorPrescriptionId,
                  partOfEncounterId: partOfEncounterId,
                  episodeOfCareId: episodeOfCareId,
                )
              : const _PermissionDenied(),
          orElse: () => _PrescribeForm(
            encounterId: encounterId,
            patientId: patientId,
            correlationId: correlationId,
            priorPrescriptionId: priorPrescriptionId,
            partOfEncounterId: partOfEncounterId,
            episodeOfCareId: episodeOfCareId,
          ),
        ),
      ),
    );
  }
}

class _PrescribeForm extends ConsumerWidget {
  const _PrescribeForm({
    required this.encounterId,
    required this.patientId,
    required this.correlationId,
    this.priorPrescriptionId,
    this.partOfEncounterId,
    this.episodeOfCareId,
  });

  final String encounterId;
  final String patientId;
  final String? correlationId;
  final String? priorPrescriptionId;
  final String? partOfEncounterId;
  final String? episodeOfCareId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final args = (
      encounterId: encounterId,
      priorPrescriptionId: priorPrescriptionId,
      partOfEncounterId: partOfEncounterId,
      episodeOfCareId: episodeOfCareId,
    );

    final state = ref.watch(prescribeProvider(args));
    final notifier = ref.read(prescribeProvider(args).notifier);

    // The patient's allergies (from the record summary — reused, so no extra audited
    // READ in the real flow). SAFETY (D4-26): treat this as THREE distinct states —
    // loaded (data, possibly empty = genuinely no allergies), loading, error — and
    // NEVER let loading/error masquerade as "no allergies on file" (a fail-open that
    // would let a doctor prescribe past an unknown allergy). The DB does NOT enforce
    // the match; this screen is the SOLE enforcement point, so it fails CLOSED.
    final summaryAsync = ref.watch(
      clinicianRecordProvider(patientId, correlationId),
    );
    final bool allergiesLoaded = summaryAsync.hasValue;
    final bool allergiesErrored =
        summaryAsync.hasError && !summaryAsync.hasValue;
    final bool allergiesLoading = !allergiesLoaded && !allergiesErrored;
    final List<String> allergens = allergiesLoaded
        ? _allergenSubstances(summaryAsync.requireValue)
        : const <String>[];

    final matched = matchedAllergens(state.draft.medication, allergens);
    final isMatched = matched.isNotEmpty;

    // D6-09 prescribe-time RX-02 advisory: run the CANDIDATE-set safety check (H7 — no
    // row exists yet) when the pick carries an RxNorm code (the only input candidate
    // mode resolves). A formulary/free-text pick has no rxcui → no panel; the D4-26
    // allergy engine above (which works on the display string) stays the active gate,
    // and we never fabricate an all-clear for an unidentified product. The panel is
    // ADVISORY — it renders findings + lets the doctor record an override, but it does
    // NOT touch the Prescribe CTA (the hard gate is at DISPENSE time, fail-closed).
    final rxcui = candidateRxcuiFor(state.draft.medication);
    final PrescribeSafetyArgs? safetyArgs = rxcui == null
        ? null
        : (patientId: patientId, rxcui: rxcui);
    final safetyAsync = safetyArgs == null
        ? null
        : ref.watch(prescribeSafetyProvider(safetyArgs));
    final SafetyPanelState? safetyState = safetyAsync?.when(
      loading: () => const SafetyLoading(),
      error: (_, __) => const SafetyFailed(),
      data: (r) => SafetyLoaded(r),
    );
    // The recorded override persisted with the prescription (D6-46) — built from the
    // CURRENT gating findings + the recorded acks, exactly like the dispense side.
    final (interactionAck, interactionOverride) = _interactionPayload(
      safetyAsync?.value,
      state.interactionAcks,
    );

    // Surface a write failure as a SnackBar (the draft is always kept).
    ref.listen(prescribeProvider(args), (prev, next) {
      if (next.actionError != null && next.actionError != prev?.actionError) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(_errorMessage(l10n, next.actionError!))),
          );
      }
    });

    // The banner is HONEST in every state: the real allergen list once loaded; a
    // blocking "couldn't check" error (with Retry) on failure; a "checking…" caution
    // while loading — never the absence of a banner reading as "no known allergies".
    final Widget? banner;
    if (allergiesErrored) {
      banner = _bannerPadding(
        dimens,
        AllergyLoadErrorBanner(
          onRetry: () => ref
              .read(clinicianRecordProvider(patientId, correlationId).notifier)
              .refresh(),
        ),
      );
    } else if (allergiesLoading) {
      banner = _bannerPadding(dimens, const AllergyCheckingBanner());
    } else if (allergens.isNotEmpty) {
      banner = _bannerPadding(
        dimens,
        AllergyPassiveBanner(allergens: allergens),
      );
    } else {
      banner = null; // loaded + genuinely empty → no banner
    }

    return ClinicalFormScaffold(
      banner: banner,
      submitting: state.submitting,
      // Prescribe is ONLY enabled once allergies are confirmed loaded (fail closed
      // while loading/errored) AND the dosage is complete AND either there is no
      // match or the recorded override is set AND the visibility target is valid. The
      // advisory RX-02 panel deliberately does NOT contribute to this gate (D6-09).
      submitEnabled:
          allergiesLoaded &&
          state.draft.hasRequiredDosage &&
          state.marketDosageReady &&
          (!isMatched || state.draft.allergyOverride) &&
          state.visibilityValid,
      submitLabel: allergiesLoading
          ? l10n.prescribeCheckingAllergies
          : l10n.prescribeCta,
      submitIcon: Symbols.prescriptions,
      onSubmit: () => _onPrescribe(
        context,
        ref,
        args,
        matched,
        allergiesLoaded,
        interactionAck,
        interactionOverride,
      ),
      sections: [
        // 1 · Medicine (search RxNorm + formulary + free text) + the inline red alert.
        ClinicalFormSection(
          title: l10n.prescribeSectionMedicine,
          children: [
            MedicinePicker(
              encounterId: encounterId,
              selectedMarket: state.marketProduct,
              onSelectMarket: notifier.selectMarketMedication,
              selected: state.draft.medication,
              isMatched: isMatched,
              onSelect: notifier.selectMedication,
              onClear: notifier.clearMedication,
            ),
            AllergyMatchAlert(matched: matched),
          ],
        ),
        // 2 · Dosage (structured typed fields + instructions).
        ClinicalFormSection(
          title: l10n.prescribeSectionDosage,
          children: [
            DosageForm(args: args),
            if (state.marketProduct case final product?) ...[
              TextFormField(
                key: ValueKey(product.id),
                initialValue: state.dispenseUnit,
                onChanged: notifier.setDispenseUnit,
                decoration: InputDecoration(
                  labelText: l10n.prescribeMarketDispenseUnit,
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.prescribeMarketReview(product.route)),
                value: state.marketProductReviewed,
                onChanged: (value) =>
                    notifier.setMarketProductReviewed(value ?? false),
              ),
            ],
          ],
        ),
        // 3 · Safety checks (D6-09 advisory RX-02 — candidate-set) — shown only when
        //     the pick has an RxNorm code to check. The panel supplies its own body;
        //     the section title supplies the header (showHeader: false).
        if (safetyState != null && safetyArgs != null)
          ClinicalFormSection(
            title: l10n.safetyPanelHeader,
            leadingIcon: Symbols.health_and_safety,
            children: [
              InteractionSafetyPanel(
                state: safetyState,
                acks: state.interactionAcks,
                onRecordReason: notifier.recordInteractionAck,
                onRetry: () =>
                    ref.invalidate(prescribeSafetyProvider(safetyArgs)),
                advisory: true,
                showHeader: false,
              ),
            ],
          ),
        // 4 · Allergy acknowledgement (only on a match) — the recorded override gate.
        if (isMatched)
          ClinicalFormSection(
            title: l10n.prescribeSectionAllergyCheck,
            leadingIcon: Symbols.warning,
            children: [
              AllergyOverrideCheck(
                checked: state.draft.allergyOverride,
                onChanged: (v) => notifier.setAllergyOverride(
                  v,
                  reason: l10n.prescribeOverrideReason(matched.join(', ')),
                ),
              ),
            ],
          ),
        // 5 · Send to — the D6-01 pharmacy-visibility target (All / a selected set /
        //     one named pharmacy). NO browsable directory (DF-77).
        ClinicalFormSection(
          title: l10n.prescribeSectionVisibility,
          leadingIcon: Symbols.local_pharmacy,
          children: [
            _VisibilitySelector(
              scope: state.visibilityScope,
              targetIds: state.targetPharmacyIds,
              available: state.availablePharmacies,
              onScope: (s) {
                notifier.setVisibilityScope(s);
                if (s != 'global') notifier.loadPharmacyFacilities();
              },
              onToggle: notifier.toggleTargetPharmacy,
            ),
          ],
        ),
      ],
    );
  }

  /// Builds the D6-46 prescribe-time interaction override payload from the CURRENT
  /// gating findings + the recorded acks — the exact shape the dispense side sends
  /// (`{finding_id, coded_reason}` list + the joined free-text notes), so the
  /// prescriber's decision persists in the same vocabulary the pharmacist reads.
  static (List<Map<String, String>>, String?) _interactionPayload(
    MedicationSafetyResult? safety,
    Map<String, InteractionAck> acks,
  ) {
    if (safety == null) return (const [], null);
    final ackList = <Map<String, String>>[];
    final notes = <String>[];
    for (final f in safety.gatingFindings) {
      final ack = acks[f.findingId];
      if (ack != null && ack.hasCode) {
        ackList.add({'finding_id': f.findingId, 'coded_reason': ack.code});
        final note = ack.note?.trim();
        if (note != null && note.isNotEmpty) {
          final pair = f.b == null ? f.a : '${f.a} + ${f.b}';
          notes.add('$pair: $note');
        }
      }
    }
    return (ackList, notes.isEmpty ? null : notes.join('\n'));
  }

  /// Pads a top banner to match the form's horizontal rhythm.
  Widget _bannerPadding(WumiDimens dimens, Widget child) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: dimens.md,
      end: dimens.md,
      top: dimens.md,
    ),
    child: child,
  );

  Future<void> _onPrescribe(
    BuildContext context,
    WidgetRef ref,
    PrescribeArgs args,
    List<String> matched,
    bool allergiesResolved,
    List<Map<String, String>> interactionAck,
    String? interactionOverride,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await ref
        .read(prescribeProvider(args).notifier)
        .prescribe(
          allergiesResolved: allergiesResolved,
          interactionAck: interactionAck.isEmpty ? null : interactionAck,
          interactionOverride: interactionOverride,
        );
    if (!context.mounted || !ok) return;
    // The draft still holds the prescribed medicine + dosage (prescribe() never
    // clears it) — offer the printable/shareable e-prescription PDF. The OS
    // print/share sheet IS the "B preview" (comp ⑧ / UI-SPEC §8).
    final draft = ref.read(prescribeProvider(args)).draft;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.prescribeCreatedToast),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: l10n.prescribePrintShare,
            onPressed: () => _shareEprescription(context, ref, draft, matched),
          ),
        ),
      );
  }

  /// Assembles the e-prescription PDF from the just-saved draft + the fetched patient
  /// identity + the signed-in prescriber, and opens the OS print/share sheet
  /// (corporate logo, D4-27). A pure client render of already-authorized data.
  Future<void> _shareEprescription(
    BuildContext context,
    WidgetRef ref,
    PrescriptionDraft draft,
    List<String> matched,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final med = draft.medication;
    if (med == null) return;
    // Resolve identity for the document header (an audited read — the prescriber is
    // generating THIS patient's prescription); never block sharing on it.
    Map<String, dynamic> identity = const {};
    try {
      identity = await ref
          .read(clinicianRecordRepositoryProvider)
          .getIdentity(patientId);
    } catch (_) {
      // keep a minimal header on any identity-read failure.
    }
    final prescriber = ref.read(supabaseClientProvider).auth.currentUser;
    final metaName = (prescriber?.userMetadata?['full_name'] as String?)
        ?.trim();
    final data = EprescriptionData(
      patientName: _nameFrom(identity),
      patientMeta: _metaFrom(identity),
      patientAppId: identity['app_id'] as String?,
      medication: med.display,
      doseText: _doseText(draft),
      route: _clean(draft.route),
      frequency: _clean(draft.frequency),
      durationDays: _clean(draft.durationDays),
      quantity: _clean(draft.dispenseQuantity),
      refills: _clean(draft.refillsAllowed),
      instructions: _clean(draft.instructions),
      allergyOverrideNote: (draft.allergyOverride && matched.isNotEmpty)
          ? l10n.prescribeOverrideReason(matched.join(', '))
          : null,
      prescriberName: (metaName != null && metaName.isNotEmpty)
          ? metaName
          : (prescriber?.email ?? l10n.prescribePrescriberFallback),
      issuedAt: DateTime.now(),
    );
    await const EprescriptionPdfService().shareEprescription(data);
  }

  static String? _clean(String s) => s.trim().isEmpty ? null : s.trim();

  static String? _doseText(PrescriptionDraft d) {
    final q = d.doseQuantity.trim();
    final u = d.doseUnit.trim();
    if (q.isEmpty) return null;
    return u.isEmpty ? q : '$q $u';
  }

  static String _nameFrom(Map<String, dynamic> id) {
    final given = (id['given_name'] as String?) ?? '';
    final family = (id['family_name'] as String?) ?? '';
    return [given, family].where((s) => s.isNotEmpty).join(' ').trim();
  }

  static String _metaFrom(Map<String, dynamic> id) {
    final gender = (id['gender'] as String?) ?? '';
    final birth = id['birth_date'] as String?;
    final cnic = _cnicFrom(id);
    return <String>[
      if (birth != null) _fmtDate(birth),
      if (gender.isNotEmpty) gender,
      if (cnic != null) 'CNIC $cnic',
    ].join(' · ');
  }

  static String _fmtDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : AppDateFormat.of('d MMM yyyy').format(d);
  }

  static String? _cnicFrom(Map<String, dynamic> id) {
    final ids = id['identifiers'];
    if (ids is! List) return null;
    for (final item in ids) {
      if (item is Map && item['type'] == 'cnic') {
        return item['value'] as String?;
      }
    }
    return null;
  }

  static List<String> _allergenSubstances(ClinicianSummary summary) => summary
      .allergies
      .map((a) => a.codeDisplay)
      .whereType<String>()
      .where((d) => d.trim().isNotEmpty)
      .toList(growable: false);

  String _errorMessage(AppLocalizations l10n, PrescribeErrorKind kind) =>
      switch (kind) {
        PrescribeErrorKind.offline => l10n.prescribeErrorOffline,
        PrescribeErrorKind.locked => l10n.prescribeErrorLocked,
        PrescribeErrorKind.notFound => l10n.prescribeErrorNotFound,
        PrescribeErrorKind.permissionDenied => l10n.prescribeErrorPermission,
        PrescribeErrorKind.productUnavailable =>
          l10n.prescribeMarketSelectionExpired,
        PrescribeErrorKind.catalogSafety => l10n.prescribeMarketSafetyRefusal,
        PrescribeErrorKind.generic => l10n.prescribeErrorGeneric,
      };
}

/// The neutral, non-blaming permission-denied state (composition ⑧, UI-SPEC §8) —
/// a nurse (no `medication_request.write`) is DB-denied; this cosmetic view routes
/// them to what they CAN do (order tests / record vitals).
class _PermissionDenied extends StatelessWidget {
  const _PermissionDenied();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.medication, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.prescribePermissionDenied,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

/// The D6-01 pharmacy-visibility selector (UI-SPEC §7) — All pharmacies / a selected
/// set / one named pharmacy. Feeds `p_visibility_scope` + `p_target_pharmacy_ids`. The
/// pharmacies come from `api_list_pharmacy_facilities` (a NON-PHI id+name directory) —
/// this is the lighter targeting slice, NOT a browsable pharmacy network (DF-77).
class _VisibilitySelector extends StatelessWidget {
  const _VisibilitySelector({
    required this.scope,
    required this.targetIds,
    required this.available,
    required this.onScope,
    required this.onToggle,
  });

  final String scope;
  final List<String> targetIds;
  final List<PharmacyFacilityOption>? available;
  final ValueChanged<String> onScope;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final scopes = <(String, String)>[
      ('global', l10n.prescribeVisibilityGlobal),
      ('targeted', l10n.prescribeVisibilityTargeted),
      ('named', l10n.prescribeVisibilityNamed),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.prescribeVisibilityHelper,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.sm),
        Wrap(
          spacing: dimens.sm,
          children: [
            for (final (value, label) in scopes)
              ChoiceChip(
                label: Text(label),
                selected: scope == value,
                onSelected: (_) => onScope(value),
              ),
          ],
        ),
        if (scope != 'global') ...[
          SizedBox(height: dimens.md),
          if (available == null)
            Text(
              l10n.prescribeVisibilityLoading,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            )
          else if (available!.isEmpty)
            Text(
              l10n.prescribeVisibilityEmpty,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            )
          else
            Wrap(
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                for (final p in available!)
                  FilterChip(
                    label: Text(p.name),
                    selected: targetIds.contains(p.id),
                    onSelected: (_) => onToggle(p.id),
                  ),
              ],
            ),
          // A non-global scope needs ≥1 pharmacy — else the RPC RAISEs
          // `no_valid_targets` (and the CTA is disabled by state.visibilityValid).
          if (targetIds.isEmpty) ...[
            SizedBox(height: dimens.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Symbols.info, size: 16, color: colors.labCritical),
                SizedBox(width: dimens.xs),
                Expanded(
                  child: Text(
                    l10n.prescribeVisibilityPickPrompt,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: colors.labCritical),
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
