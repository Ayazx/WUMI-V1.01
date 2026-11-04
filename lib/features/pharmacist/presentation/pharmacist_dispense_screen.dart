import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/clinical_form_scaffold.dart';
import '../../../core/widgets/icon_meta_pair.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../data/pharmacy_dispense_repository.dart';
import '../domain/dispense_draft.dart';
import '../domain/dispense_fill.dart';
import '../domain/pharmacy_prescription_detail.dart';
import '../providers/pharmacy_dispense_provider.dart';
import '../widgets/interaction_safety_panel.dart';

/// The dense pharmacy **dispense screen** (RX-02 + RX-04, UI-SPEC §3, Treatment
/// **A · Calm Clinical**) — the surface that hosts the net-new RX-02
/// [InteractionSafetyPanel] above the dispense form, built on the shared
/// [ClinicalFormScaffold] (mirrors the labs result-entry grid). The safety panel is
/// the client preview of `api_check_medication_safety`; the TRUE gate is the
/// server-verified `api_dispense_medication` (re-auth + fail-CLOSED). The CTA reads
/// the panel's gate (`draft.safetyGateOk`) so the UI never enables a dispense the
/// server would refuse.
///
/// Every write routes through the **keepAlive** [pharmacyDispenseRepositoryProvider]
/// directly (never an autoDispose notifier method from the re-auth sheet — M-012);
/// the navigator/messenger are captured BEFORE the awaits and the pop happens after
/// (M-032). Draftable — the in-progress form + acks survive backgrounding + a failed
/// write (never-lose-input, FND-07). Tokens-only; light + dark AA.
class PharmacistDispenseScreen extends ConsumerStatefulWidget {
  const PharmacistDispenseScreen({super.key, required this.prescriptionId});

  /// The `medication_requests` id (the route `:id`) — the claimed script.
  final String prescriptionId;

  @override
  ConsumerState<PharmacistDispenseScreen> createState() =>
      _PharmacistDispenseScreenState();
}

class _PharmacistDispenseScreenState
    extends ConsumerState<PharmacistDispenseScreen> {
  final Map<String, TextEditingController> _controllers = {};
  bool _dispensing = false;

  TextEditingController _ctl(String id, String initial) =>
      _controllers.putIfAbsent(id, () => TextEditingController(text: initial));

  PharmacyDispenseNotifier get _notifier =>
      ref.read(pharmacyDispenseProvider(widget.prescriptionId).notifier);

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async =
        ref.watch(pharmacyDispenseProvider(widget.prescriptionId));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pharmacyDispenseTitle),
        actions: [
          Padding(
            padding: EdgeInsetsDirectional.only(end: context.wumiDimens.md),
            child: Center(
              child: StatusPill(
                label: l10n.pharmacyDispenseAcceptedChip,
                fg: context.wumiColors.labNormal,
                lightTint: context.wumiColors.labNormalBg,
                icon: Symbols.check,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _ErrorView(
            message: l10n.pharmacyDispenseLoadError,
            onRetry: _notifier.reload,
          ),
          data: (draft) => _buildForm(context, draft),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, DispenseDraft draft) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final contra = draft.safety?.contraindicated;

    return ClinicalFormScaffold(
      submitting: _dispensing,
      submitLabel: l10n.pharmacyDispenseCta,
      submitIcon: Symbols.lock,
      submitEnabled: draft.safetyGateOk,
      onSubmit: () => _dispense(context, draft),
      secondary: TextButton.icon(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Symbols.save, size: 18),
        label: Text(l10n.pharmacyDispenseSaveClose),
      ),
      // D6-45: the contraindicated hard stop is PINNED under the app bar so it
      // cannot be scrolled past.
      banner: contra != null
          ? Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: ContraindicatedHoist(finding: contra),
            )
          : null,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Symbols.check_circle, size: 16,
                  color: context.wumiColors.labNormal),
              SizedBox(width: dimens.xs),
              // Expanded for the same reason as the refill-context row below:
              // this note is short today, but the icon+bare-Text shape is what
              // overflows once a translation or a text scale makes it longer.
              Expanded(
                child: Text(
                  l10n.pharmacyDispenseDraftSaved,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.wumiColors.textSecondary,
                      ),
                ),
              ),
            ],
          ),
          SizedBox(height: dimens.sm),
          _PrescriptionHeader(detail: draft.detail),
          SizedBox(height: dimens.md),
          InteractionSafetyPanel(
            state: _panelState(draft),
            acks: draft.acks,
            renderHoist: false, // the hoist is pinned in the scaffold banner
            onRecordReason: _notifier.recordAck,
            onRetry: _notifier.refreshSafety,
          ),
        ],
      ),
      sections: [
        ClinicalFormSection(
          title: l10n.pharmacyDispenseFormSection,
          leadingIcon: Symbols.medication,
          children: [_dispenseFields(context, draft)],
        ),
        ClinicalFormSection(
          title: l10n.pharmacyDispenseSubstitutionSection,
          leadingIcon: Symbols.swap_horiz,
          children: [_substitutionField(context, draft)],
        ),
        // The fill history + the D6-17 "Correct a dispense" affordance (UI-SPEC §3).
        // Rendered only once this script has at least one dispense row; newest first.
        if (draft.fills.isNotEmpty)
          ClinicalFormSection(
            title: l10n.pharmacyDispenseFillsSection,
            leadingIcon: Symbols.history,
            children: [
              for (final fill in draft.fills.reversed)
                _FillRow(
                  fill: fill,
                  onCorrect: () => _correctFill(context, fill),
                ),
            ],
          ),
      ],
    );
  }

  SafetyPanelState _panelState(DispenseDraft draft) {
    if (draft.safetyFailed) return const SafetyFailed();
    final s = draft.safety;
    return s == null ? const SafetyLoading() : SafetyLoaded(s);
  }

  Widget _dispenseFields(BuildContext context, DispenseDraft draft) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final openEnded = draft.detail.dispenseQuantity == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: _LabelledField(
                label: l10n.pharmacyDispenseQuantityLabel,
                controller: _ctl('qty', _numText(draft.quantityValue)),
                hint: l10n.pharmacyDispenseQuantityHint,
                numeric: true,
                validator: (v) => _quantityValidator(l10n, v),
                onChanged: (v) =>
                    _notifier.updateQuantity(num.tryParse(v.trim())),
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: _LabelledField(
                label: l10n.pharmacyDispenseUnitLabel,
                controller: _ctl('unit', draft.quantityUnit ?? ''),
                hint: l10n.pharmacyDispenseUnitHint,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.pharmacyDispenseUnitRequired
                    : null,
                onChanged: _notifier.updateUnit,
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        // Refill context (D6-13/16). For a fixed-quantity script: "Fill X of N".
        // For an open-ended repeat script: the "Dispensed n×" counter.
        // Expanded around the Text (as in interaction_safety_panel's
        // _GateNote / _HonestyNote / _CoverageWarning): a bare Row lays its
        // non-flex children out at their natural width and clips the excess as
        // a RenderFlex overflow instead of wrapping it.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.refresh, size: 16, color: colors.textSecondary),
            SizedBox(width: dimens.xs),
            Expanded(
              child: Text(
                openEnded
                    ? l10n.pharmacyDispenseDispensedCount(draft.dispenseCount)
                    : l10n.pharmacyDispenseRefillContext(
                        draft.fillNumberNext, draft.fillsAuthorized),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        if (!openEnded && draft.fillNumberNext > draft.fillsAuthorized) ...[
          SizedBox(height: dimens.xs),
          // The clinical STOP a pharmacist reads before dispensing. Icons do
          // not scale with textScaler but text does, so "No refills left on
          // this prescription." (37 chars ≈ 231px at bodySmall) crosses the
          // ~308dp the section leaves it at roughly 1.33x — inside the range
          // Android's own Display/Font-size setting reaches. Overflowing here
          // CLIPS the stop, so the Text wraps instead.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Symbols.block, size: 16, color: colors.labCritical),
              SizedBox(width: dimens.xs),
              Expanded(
                child: Text(
                  l10n.pharmacyDispenseNoRefills,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.labCritical),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _substitutionField(BuildContext context, DispenseDraft draft) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LabelledField(
          label: l10n.pharmacyDispenseSubstitutionLabel,
          controller: _ctl('brand', draft.dispensedBrandText ?? ''),
          onChanged: _notifier.updateBrand,
          // H4: changing the actually-dispensed product re-previews the safety
          // check against it (the dispensed ingredient set is unioned server-side).
          onCommit: _notifier.refreshSafety,
        ),
        SizedBox(height: dimens.xs),
        Text(
          l10n.pharmacyDispenseSubstitutionHelper,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }

  // ── Dispense (server-verified re-auth, D6-18/AUTH-07) ───────────────────────
  Future<void> _dispense(BuildContext context, DispenseDraft draft) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    final latest =
        ref.read(pharmacyDispenseProvider(widget.prescriptionId)).value ??
            draft;
    // Belt over the disabled button: never present a fail-OPEN path the server would
    // reject confusingly (UI gating MUST match server gating).
    if (!latest.safetyGateOk ||
        latest.quantityValue == null ||
        latest.effectiveUnit == null) {
      return;
    }

    final password = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReauthSheet(drugLabel: latest.detail.drugLabel),
    );
    if (password == null || !context.mounted) return;

    // Capture handles BEFORE the awaits (M-032); call the keepAlive REPOSITORY
    // directly (M-012), never an autoDispose notifier method from the sheet. The
    // keepAlive NOTIFIER is captured too, so the post-success fill-state reload can
    // run after this screen has popped (the notifier outlives the pop — its Ref is
    // the provider's, not this widget's).
    final navigator = Navigator.of(context);
    final repo = ref.read(pharmacyDispenseRepositoryProvider);
    final notifier = _notifier;

    // Build the ack payload from the CURRENT gating findings only — a stale ack for a
    // finding that no longer gates is never sent (the server also rejects it, H8).
    final gating = latest.safety?.gatingFindings ?? const [];
    final ackList = <Map<String, String>>[];
    final notes = <String>[];
    for (final f in gating) {
      final ack = latest.acks[f.findingId];
      if (ack != null && ack.hasCode) {
        ackList.add({'finding_id': f.findingId, 'coded_reason': ack.code});
        final note = ack.note?.trim();
        if (note != null && note.isNotEmpty) {
          final pair = f.b == null ? f.a : '${f.a} + ${f.b}';
          notes.add('$pair: $note');
        }
      }
    }

    setState(() => _dispensing = true);
    try {
      final result = await repo.dispense(
        medicationRequestId: latest.medicationRequestId,
        quantityValue: latest.quantityValue!,
        quantityUnit: latest.effectiveUnit!,
        dispensedBrandText: latest.dispensedBrandText,
        dispensedIngredientRxcuis: latest.dispensedIngredientRxcuis,
        interactionAck: ackList,
        interactionOverrideNote: notes.isEmpty ? null : notes.join('\n'),
        expectedResultDigest: latest.resultDigest,
        idempotencyKey: latest.idempotencyKey,
        stepupPassword: password,
      );
      if (!mounted) return;
      setState(() => _dispensing = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(result.fillComplete
              ? l10n.pharmacyDispensedFullToast
              : l10n.pharmacyDispensedPartialToast),
        ));
      // Pop back to the detail FIRST, THEN hard-reload the keepAlive draft so the
      // next open reflects this fill — the "Dispensed n×" counter, the Dispense
      // history (incl. this new fill + its D6-17 correction affordance), and the
      // reopened balance/draft. Pop-before-reload is correctFill's M-032 ordering:
      // never invalidateSelf() a route still mounted beneath it. The notifier is the
      // keepAlive provider (alive across the pop), so reload() here is safe.
      if (navigator.canPop()) navigator.pop();
      notifier.reload();
    } on PharmacyDispenseException catch (e) {
      if (!mounted) return;
      setState(() => _dispensing = false);
      // If the safety picture drifted or the check couldn't run at submit time,
      // re-preview so the pharmacist re-reviews (never-lose-input keeps their acks).
      if (e.kind == PharmacyDispenseErrorKind.safetyFindingsChanged ||
          e.kind == PharmacyDispenseErrorKind.safetyCheckFailed) {
        _notifier.refreshSafety();
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text(_dispenseError(l10n, e.kind))));
    }
  }

  // ── Correct a dispense → entered-in-error (D6-17, UI-SPEC §3) ────────────────
  /// Opens the "Correct this dispense?" confirm sheet; on confirm, marks the fill
  /// entered-in-error through the keepAlive notifier/repository (M-012) and lets it
  /// hard-reload the draft so the corrected row + reopened balance render. The sheet
  /// pops itself (bool) BEFORE the reload invalidates the route beneath it (M-032), and
  /// the messenger is captured before the await.
  Future<void> _correctFill(BuildContext context, DispenseFill fill) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _CorrectDispenseSheet(),
    );
    // "Keep it" (or the sheet was dismissed) — the sheet has already popped. Guard the
    // passed-in context with `context.mounted` before touching it (mirrors _dispense).
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final notifier = _notifier; // keepAlive — never an autoDispose method from the sheet
    try {
      await notifier.correctFill(fill.id);
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text(l10n.pharmacyCorrectDispenseToast)));
    } on PharmacyDispenseException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_dispenseError(l10n, e.kind))));
    }
  }

  String? _quantityValidator(AppLocalizations l10n, String? v) {
    if (v == null || v.trim().isEmpty) {
      return l10n.pharmacyDispenseQuantityRequired;
    }
    final n = num.tryParse(v.trim());
    if (n == null) return l10n.pharmacyDispenseQuantityInvalid;
    if (n <= 0) return l10n.pharmacyDispenseQuantityInvalid;
    return null;
  }

  String _dispenseError(AppLocalizations l10n, PharmacyDispenseErrorKind kind) =>
      switch (kind) {
        PharmacyDispenseErrorKind.reauthRequired =>
          l10n.pharmacyDispenseErrorReauth,
        PharmacyDispenseErrorKind.contraindicatedBlocked =>
          l10n.pharmacyDispenseErrorContraindicated,
        PharmacyDispenseErrorKind.unacknowledgedInteraction =>
          l10n.pharmacyDispenseErrorUnacked,
        PharmacyDispenseErrorKind.safetyFindingsChanged =>
          l10n.pharmacyDispenseErrorFindingsChanged,
        PharmacyDispenseErrorKind.safetyCheckFailed =>
          l10n.pharmacyDispenseErrorSafetyFailed,
        PharmacyDispenseErrorKind.noRefillsLeft =>
          l10n.pharmacyDispenseErrorNoRefills,
        PharmacyDispenseErrorKind.overDispense =>
          l10n.pharmacyDispenseErrorOverDispense,
        PharmacyDispenseErrorKind.prescriptionNotDispensable =>
          l10n.pharmacyDispenseErrorNotDispensable,
        PharmacyDispenseErrorKind.prescriptionExpired =>
          l10n.pharmacyDispenseErrorExpired,
        PharmacyDispenseErrorKind.unitMismatch =>
          l10n.pharmacyDispenseErrorUnit,
        PharmacyDispenseErrorKind.invalidQuantity =>
          l10n.pharmacyDispenseQuantityInvalid,
        PharmacyDispenseErrorKind.notAuthorized =>
          l10n.pharmacyDispenseErrorNotAuthorized,
        PharmacyDispenseErrorKind.offline =>
          l10n.pharmacyDispenseErrorOffline,
        PharmacyDispenseErrorKind.generic =>
          l10n.pharmacyDispenseErrorGeneric,
      };
}

String _numText(num? n) {
  if (n == null) return '';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toString();
}

// ── The prescription header card (drug + structured dosage + instructions + meta) ──
class _PrescriptionHeader extends StatelessWidget {
  const _PrescriptionHeader({required this.detail});

  final PharmacyPrescriptionDetail detail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final dosage = _dosageLine(detail);
    final instructions = detail.instructionsOrNull;
    final ageSex = _ageSex(l10n, detail);

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  detail.drugLabel,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(width: dimens.sm),
              PriorityChip(priority: detail.priority),
            ],
          ),
          if (dosage != null) ...[
            SizedBox(height: dimens.xs),
            Text(dosage, style: Theme.of(context).textTheme.bodyMedium),
          ],
          SizedBox(height: dimens.sm),
          Wrap(
            spacing: dimens.md,
            runSpacing: dimens.xs,
            children: [
              IconMetaPair(icon: Symbols.badge, value: detail.appIdLabel),
              if (ageSex != null)
                IconMetaPair(icon: Symbols.person, value: ageSex),
            ],
          ),
          SizedBox(height: dimens.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Symbols.lock_open, size: 16, color: colors.primary),
              SizedBox(width: dimens.xs),
              Expanded(
                child: Text(
                  instructions ?? l10n.pharmacyDispenseInstructionsEmpty,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: instructions == null
                            ? colors.textSecondary
                            : null,
                      ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // The icon + value meta pair is now the shared `IconMetaPair`
  // (core/widgets/icon_meta_pair.dart). This copy was body-identical to
  // lab_result_entry_screen's `_DraftHeader._metaPair` but named `_meta`, so a
  // name-based grep saw one and missed the other — the same escape as the
  // `_PriorityPill`/`_PriorityChip` pair noted below (M-041).

  String? _dosageLine(PharmacyPrescriptionDetail d) {
    final parts = <String>[];
    if (d.doseQuantity != null) {
      final unit = d.doseUnit?.trim();
      parts.add('${_numText(d.doseQuantity)}${unit != null && unit.isNotEmpty ? ' $unit' : ''}');
    }
    if (d.route?.trim().isNotEmpty == true) parts.add(d.route!);
    if (d.frequency?.trim().isNotEmpty == true) parts.add(d.frequency!);
    if (d.durationDays != null) parts.add('${d.durationDays} days');
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String? _ageSex(AppLocalizations l10n, PharmacyPrescriptionDetail d) {
    final age = d.patientAge;
    final sex = d.patientSex?.trim();
    if (age != null && sex != null && sex.isNotEmpty) {
      return l10n.pharmacyDispenseAgeSex(
          age, '${sex[0].toUpperCase()}${sex.substring(1)}');
    }
    if (age != null) return l10n.pharmacyDispenseAgeSex(age, '');
    return null;
  }
}

// Priority pill: now the shared `PriorityChip` (core/widgets/priority_chip.dart).
// This copy was byte-identical to the six named `_PriorityChip` but carried a
// DIFFERENT NAME, so the D7-34 grep gate never saw it — see 07-02-SUMMARY.md
// and incident M-041 (a token needle cannot match a paraphrase).

// ── A labelled text field (mirrors the labs _labelledField) ────────────────────
class _LabelledField extends StatelessWidget {
  const _LabelledField({
    required this.label,
    required this.controller,
    this.hint,
    this.numeric = false,
    this.validator,
    required this.onChanged,
    this.onCommit,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool numeric;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String> onChanged;
  final VoidCallback? onCommit;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.xs),
        TextFormField(
          controller: controller,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          inputFormatters: numeric
              ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
              : null,
          decoration: InputDecoration(isDense: true, hintText: hint),
          validator: validator,
          onChanged: onChanged,
          onEditingComplete: onCommit,
        ),
      ],
    );
  }
}

// ── The re-auth confirm sheet (D6-18/AUTH-07) — captures the account password ──
class _ReauthSheet extends StatefulWidget {
  const _ReauthSheet({required this.drugLabel});

  final String drugLabel;

  @override
  State<_ReauthSheet> createState() => _ReauthSheetState();
}

class _ReauthSheetState extends State<_ReauthSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        top: dimens.sm,
        bottom: dimens.md + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.pharmacyDispenseReauthTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.pharmacyDispenseReauthBody(widget.drugLabel),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscure,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l10n.pharmacyDispenseReauthLabel,
              hintText: l10n.pharmacyDispenseReauthHint,
              prefixIcon: const Icon(Symbols.lock),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure ? Symbols.visibility : Symbols.visibility_off,
                ),
              ),
            ),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.pharmacyDispenseReauthCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: _controller.text.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(_controller.text),
                  child: Text(l10n.pharmacyDispenseReauthConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── One fill-history row: status pill + qty·unit·date, + the D6-17 correction ──
// A `completed` fill shows the green "Dispensed" pill and a destructive "Correct a
// dispense" affordance; an `entered-in-error` fill renders the corrected state
// (UI-SPEC §3 — slate "Corrected" pill + `visibility_off` + strikethrough, NO
// affordance). Destructive colour = the mode-adaptive `consentRevoked` token (the same
// token the sibling Decline action uses), never a raw hex.
class _FillRow extends StatelessWidget {
  const _FillRow({required this.fill, required this.onCorrect});

  final DispenseFill fill;
  final VoidCallback onCorrect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final corrected = fill.isCorrected;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (corrected)
                StatusPill(
                  label: l10n.pharmacyDispenseFillCorrectedChip,
                  fg: colors.pending,
                  lightTint: colors.pendingBg,
                  icon: Symbols.visibility_off,
                )
              else
                StatusPill(
                  label: l10n.pharmacyDispenseFillDispensedChip,
                  fg: colors.labNormal,
                  lightTint: colors.labNormalBg,
                  icon: Symbols.verified,
                ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  _fillLine(fill),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: corrected ? colors.textSecondary : null,
                        decoration:
                            corrected ? TextDecoration.lineThrough : null,
                      ),
                ),
              ),
            ],
          ),
          if (fill.isCompleted)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: onCorrect,
                style: TextButton.styleFrom(
                  foregroundColor: colors.consentRevoked,
                ),
                icon: const Icon(Symbols.edit_note, size: 18),
                label: Text(l10n.pharmacyDispenseFillCorrectCta),
              ),
            ),
        ],
      ),
    );
  }
}

/// "30 tablet · 14 Jul 2026" (+ the substituted brand if any) for a fill row —
/// quantities are NOT locale-grouped (clinical precision, UI-SPEC Typography); the date
/// uses the locked `d MMM yyyy` format.
String _fillLine(DispenseFill fill) {
  final parts = <String>[];
  final qty = fill.quantityValue;
  if (qty != null) {
    final unit = fill.quantityUnit?.trim();
    parts.add(unit != null && unit.isNotEmpty
        ? '${_numText(qty)} $unit'
        : _numText(qty));
  }
  final at = fill.handedOverAt;
  if (at != null) parts.add(AppDateFormat.of('d MMM yyyy').format(at.toLocal()));
  final brand = fill.dispensedBrandText?.trim();
  if (brand != null && brand.isNotEmpty) parts.add(brand);
  return parts.join(' · ');
}

// ── The "Correct this dispense?" confirm sheet (D6-17; copy verbatim UI-SPEC §3) ──
// Mirrors the prescription-detail _HoldSheet (a bool-returning confirm), with the
// destructive confirm styled on the `consentRevoked` token and "Keep it" as the safe
// default. No reason field — the correction RPC's reason is optional and the approved
// §3 sheet captures none.
class _CorrectDispenseSheet extends StatelessWidget {
  const _CorrectDispenseSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        top: dimens.sm,
        bottom: dimens.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.pharmacyCorrectDispenseTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.pharmacyCorrectDispenseBody,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(l10n.pharmacyCorrectDispenseCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.consentRevoked,
                  ),
                  child: Text(l10n.pharmacyCorrectDispenseConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── The load-failure error state (mirror the labs kit) ─────────────────────────
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.safetyRetry),
          ),
        ),
      ],
    );
  }
}
