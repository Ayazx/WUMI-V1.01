import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/medication_safety.dart';

/// The rendering state of the [InteractionSafetyPanel] — mirrors the async lifecycle
/// of the `api_check_medication_safety` preview. [SafetyFailed] is the fail-CLOSED
/// state: the check could not run at all (engine/dataset error, offline), so the CTA
/// is blocked and Retry is offered — never a blind dispense.
sealed class SafetyPanelState {
  const SafetyPanelState();
}

class SafetyLoading extends SafetyPanelState {
  const SafetyLoading();
}

/// The check could NOT run (fail-closed — CTA blocked + Retry).
class SafetyFailed extends SafetyPanelState {
  const SafetyFailed();
}

class SafetyLoaded extends SafetyPanelState {
  const SafetyLoaded(this.result);
  final MedicationSafetyResult result;
}

/// The RX-02 tiered interaction-safety panel (the ONE net-new Phase-6 surface, no lab
/// analog — designed at the UI Design Gate, plan 06-02; approved composition
/// the Phase-6 dispense mockup). It renders the
/// `api_check_medication_safety` result at four tiers, tier-scaled so only the top
/// tiers interrupt (the alert-fatigue-safe mandate of RX-02):
///
///  * **Contraindicated** → HOISTED into a prominent hard-stop banner at the top; the
///    Dispense CTA is disabled with an inline reason. No override on this surface in
///    v1 (Decline, or the prescriber re-scripts). D6-41 populates it ONLY for genuine
///    danger, so it is rare and the stop stays credible.
///  * **Major** / **unresolved (M4)** → a finding card that GATES the CTA until a
///    CODED reason is recorded for THAT finding (keyed by finding_id — H8), captured
///    by a SHORT per-pair-aware coded picker + an OPTIONAL note (D6-44 — never a
///    mandatory typed box; a note alone does not satisfy the gate).
///  * **Moderate** → a warn card, ALWAYS VISIBLE, that NEVER gates and carries NO
///    acknowledgement affordance (D6-43 — the D6-08 one-tap ack is retired; the server
///    gate never checked moderate, so the ack enforced nothing).
///  * **Minor** → NOT RENDERED (D6-41 — data-only). A result of only minor findings
///    renders the all-clear state.
///
/// It also carries the D6-36 honesty note (always) and the D6-37 passive coverage
/// warning (when hidden/vaulted records were excluded — without revealing what/which;
/// it never gates). The gating decision is the pure [canDispense]; the panel MIRRORS
/// the server's fail-CLOSED contract exactly, so the UI never enables a dispense the
/// server would refuse.
///
/// Tokens-only (`context.wumiColors.*` / `context.wumiDimens.*`); pills via the shared
/// [StatusPill] (0.05 dark wash, DF-71 — never a hand-rolled tier chip); directional
/// layout; the tier is differentiated by icon + label + behaviour, never hue alone
/// (so Contraindicated and Major both being red is WCAG-safe). Motion: the finding
/// cards and the CTA gate NEVER animate (D6-45).
class InteractionSafetyPanel extends StatelessWidget {
  const InteractionSafetyPanel({
    super.key,
    required this.state,
    required this.acks,
    required this.onRecordReason,
    required this.onRetry,
    this.renderHoist = true,
    this.advisory = false,
    this.showHeader = true,
  });

  /// When false the panel's own "Safety checks" header row is suppressed (the caller
  /// supplies one — e.g. the prescribe form's [ClinicalFormSection] title), so it is
  /// not shown twice. The dispense screen leaves it true (the panel is standalone).
  final bool showHeader;

  /// The current preview state (loading / fail-closed / loaded).
  final SafetyPanelState state;

  /// The D6-09 prescribe-time ADVISORY variant (default false = the dispense gate).
  /// When true the panel is purely informational — it never gates a CTA, so the inline
  /// "Dispensing is blocked…" gate note is suppressed and the fail-closed copy is
  /// neutral (the doctor can still prescribe; the D4-26 allergy engine remains the
  /// active gate). The finding cards, tiers, hoist, honesty note and the Major reason
  /// affordance (which persists the prescribe-time override, D6-46) are unchanged.
  final bool advisory;

  /// When true (the default) a contraindicated finding is rendered INLINE as the
  /// hoist banner at the top of the panel (self-contained — the widget test relies
  /// on this). The dispense screen sets it FALSE and pins the hoist in the scaffold
  /// banner instead (D6-45 — so the hard stop cannot be scrolled past), using the
  /// public [ContraindicatedHoist]. The CTA gate is unaffected either way.
  final bool renderHoist;

  /// The recorded acknowledgements, keyed by `finding_id` (H8). Held in the dispense
  /// draft (the keepAlive provider) so an in-progress reason survives a rebuild /
  /// re-auth failure / backgrounding (never-lose-input).
  final Map<String, InteractionAck> acks;

  /// Records (or replaces) the coded reason + optional note for one gating finding.
  /// The parent stores it in the draft; a re-edit flushes the DIRTY value (M-024).
  final void Function(String findingId, InteractionAck ack) onRecordReason;

  /// Re-run the check from the fail-closed state.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              Icon(Symbols.health_and_safety, size: 18, color: colors.primary),
              SizedBox(width: dimens.xs),
              Text(
                l10n.safetyPanelHeader,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
          SizedBox(height: dimens.sm),
        ],
        ..._body(context, l10n),
      ],
    );
  }

  List<Widget> _body(BuildContext context, AppLocalizations l10n) {
    switch (state) {
      case SafetyLoading():
        return [_RunningRow(l10n: l10n)];
      case SafetyFailed():
        return [
          _FailClosedCard(
            title: l10n.safetyFailClosedTitle,
            body: advisory
                ? l10n.safetyAdvisoryFailClosedBody
                : l10n.safetyFailClosedBody,
            onRetry: onRetry,
            showRetry: true,
          ),
          _HonestyNote(l10n: l10n),
        ];
      case SafetyLoaded(:final result):
        return _loadedBody(context, l10n, result);
    }
  }

  List<Widget> _loadedBody(
    BuildContext context,
    AppLocalizations l10n,
    MedicationSafetyResult result,
  ) {
    final dimens = context.wumiDimens;
    final gateBlocked = !canDispense(result, acks);
    final widgets = <Widget>[];

    // Fail-CLOSED on a DENIED read-back (coverage.record_access != 'granted'): the
    // check ran but the patient's other records could not be read, so the server
    // RAISEs safety_check_failed. The UI must block to match it (a divergence is a
    // patient-safety defect). Distinct, honest copy — Retry would not help.
    if (!result.coverage.recordAccessGranted) {
      widgets.add(_FailClosedCard(
        title: l10n.safetyFailClosedTitle,
        body: advisory
            ? l10n.safetyAdvisoryFailClosedBody
            : l10n.safetyRecordAccessDeniedBody,
        onRetry: onRetry,
        showRetry: false,
      ));
    }

    // Contraindicated → the HOISTED hard-stop banner (D6-45), first, so it cannot be
    // scrolled past. Rendered inline here ONLY when [renderHoist] (the screen pins it
    // in the scaffold banner instead). It is never duplicated as a card below.
    final contra = result.contraindicated;
    if (contra != null && renderHoist) {
      widgets.add(ContraindicatedHoist(finding: contra));
    }

    // The rendered non-contraindicated findings (major + moderate; minor filtered out).
    final cards = result.renderedFindings
        .where((f) => f.tier != SafetyTier.contraindicated)
        .toList(growable: false);
    for (final f in cards) {
      widgets.add(Padding(
        padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
        child: _FindingCard(
          finding: f,
          ack: acks[f.findingId],
          onRecordReason: onRecordReason,
        ),
      ));
    }

    // All-clear (nothing rendered — includes the minor-only case, D6-41).
    if (result.rendersAllClear && contra == null &&
        result.coverage.recordAccessGranted) {
      widgets.add(_AllClearRow(l10n: l10n));
    }

    // D6-37 passive coverage warning — shown when hidden/vaulted records were excluded,
    // WITHOUT revealing what/which; never gates.
    if (result.coverage.hasExcludedHiddenRecords) {
      widgets.add(_CoverageWarning(l10n: l10n));
    }

    // D6-36 honesty note — always.
    widgets.add(_HonestyNote(l10n: l10n));

    // The inline gate reason above the CTA (the composition's footer gate line). Shown
    // whenever the CTA is blocked, so the reason is never a silent no-op. Suppressed in
    // the advisory (prescribe-time) variant — nothing is gated there (D6-09).
    if (gateBlocked && !advisory) {
      widgets.add(_GateNote(text: _gateReason(l10n, result)));
    }

    return widgets;
  }

  /// The single most important reason the CTA is blocked (highest-severity first),
  /// mirroring the server's RAISE order.
  String _gateReason(AppLocalizations l10n, MedicationSafetyResult result) {
    if (!result.coverage.recordAccessGranted) return l10n.safetyGateFailClosed;
    if (result.hasContraindicated) return l10n.safetyGateContraindicated;
    return l10n.safetyGateNeedsReason;
  }
}

/// The contraindicated hard-stop hoist (D6-45) — public so the dispense screen can
/// pin it in the scaffold banner (under the app bar, un-scrollable-past). The panel
/// renders it inline when `renderHoist` is true.
class ContraindicatedHoist extends StatelessWidget {
  const ContraindicatedHoist({super.key, required this.finding});

  final SafetyFinding finding;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      width: double.infinity,
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: statusTintBg(context,
            fg: colors.labCritical, lightTint: colors.labCriticalBg),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.labCritical, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusPill(
            label: l10n.safetyTierContraindicatedHoist,
            fg: colors.labCritical,
            lightTint: colors.labCriticalBg,
            icon: Symbols.block,
          ),
          SizedBox(height: dimens.sm),
          _PairLine(finding: finding),
          if (finding.reason != null) ...[
            SizedBox(height: dimens.xs),
            _RiskLine(text: finding.reason!),
          ],
          if (finding.action != null) ...[
            SizedBox(height: dimens.xs),
            _ActionLine(text: finding.action!),
          ],
          if (finding.source != null) ...[
            SizedBox(height: dimens.xs),
            _SourceLine(source: finding.source!),
          ],
        ],
      ),
    );
  }
}

// ── One finding card (Major / unresolved / Moderate) — plain surface + tier border ──
class _FindingCard extends StatelessWidget {
  const _FindingCard({
    required this.finding,
    required this.ack,
    required this.onRecordReason,
  });

  final SafetyFinding finding;
  final InteractionAck? ack;
  final void Function(String findingId, InteractionAck ack) onRecordReason;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final tierColor = _tierFg(context, finding);

    // D6-45: a plain `surface` card + a tier-coloured border + the shared
    // StatusPill (the 0.14-wash-banner composition MEASURED below AA at 4.19). A
    // uniform tier border (the measured 5.38–8.26 UI band) — Flutter forbids a
    // borderRadius on a non-uniform border, so the tier edge is uniform, and the
    // tier is differentiated by icon + label + behaviour, never hue alone.
    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: tierColor, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tierPill(context, finding),
          SizedBox(height: dimens.sm),
          _PairLine(finding: finding),
          if (finding.crossReactivity != null &&
              finding.crossReactivity!.trim().isNotEmpty) ...[
            SizedBox(height: dimens.xs),
            _RiskLine(text: finding.crossReactivity!),
          ],
          if (finding.reason != null) ...[
            SizedBox(height: dimens.xs),
            _RiskLine(text: finding.reason!),
          ],
          if (finding.action != null) ...[
            SizedBox(height: dimens.xs),
            _ActionLine(text: finding.action!),
          ],
          if (finding.source != null) ...[
            SizedBox(height: dimens.xs),
            _SourceLine(source: finding.source!),
          ],
          // GATING tiers (Major / unresolved) ONLY get the reason affordance. A
          // Moderate card gets NOTHING (D6-43).
          if (finding.gates) ...[
            SizedBox(height: dimens.sm),
            _ReasonAffordance(
              finding: finding,
              ack: ack,
              onRecordReason: onRecordReason,
            ),
          ],
        ],
      ),
    );
  }
}

// ── The Major/unresolved reason affordance — the coded picker + recorded state ─────
class _ReasonAffordance extends StatelessWidget {
  const _ReasonAffordance({
    required this.finding,
    required this.ack,
    required this.onRecordReason,
  });

  final SafetyFinding finding;
  final InteractionAck? ack;
  final void Function(String findingId, InteractionAck ack) onRecordReason;

  Future<void> _open(BuildContext context) async {
    final result = await showModalBottomSheet<InteractionAck>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReasonPickerSheet(finding: finding, initial: ack),
    );
    if (result != null) {
      onRecordReason(finding.findingId, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final recorded = ack != null && ack!.hasCode;

    if (recorded) {
      return Row(
        children: [
          Icon(Symbols.check_circle, size: 18, color: colors.labNormal),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              l10n.safetyReasonRecorded,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.labNormal),
            ),
          ),
          TextButton(
            onPressed: () => _open(context),
            child: Text(l10n.safetyChangeReason),
          ),
        ],
      );
    }

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        onPressed: () => _open(context),
        style: OutlinedButton.styleFrom(foregroundColor: colors.labCritical),
        icon: const Icon(Symbols.edit_note, size: 18),
        label: Text(l10n.safetyActionRecordReason),
      ),
    );
  }
}

// ── The coded reason picker sheet (D6-44 — short, per-pair-aware, + optional note) ──
class _ReasonPickerSheet extends StatefulWidget {
  const _ReasonPickerSheet({required this.finding, this.initial});

  final SafetyFinding finding;
  final InteractionAck? initial;

  @override
  State<_ReasonPickerSheet> createState() => _ReasonPickerSheetState();
}

class _ReasonPickerSheetState extends State<_ReasonPickerSheet> {
  late final TextEditingController _note =
      TextEditingController(text: widget.initial?.note ?? '');
  String? _code;

  @override
  void initState() {
    super.initState();
    _code = widget.initial?.code;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final options = _reasonOptions(widget.finding);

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
            l10n.safetyReasonSheetTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.xs),
          _PairLine(finding: widget.finding),
          SizedBox(height: dimens.sm),
          Text(
            l10n.safetyReasonSheetIntro,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
          ),
          // The finding's own per-pair action line is shown as context, so the coded
          // options are read against THIS exact pair (D6-44 — tailored, not global).
          if (widget.finding.action != null) ...[
            SizedBox(height: dimens.sm),
            _ActionLine(text: widget.finding.action!),
          ],
          SizedBox(height: dimens.sm),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final opt in options)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => setState(() => _code = opt.$1),
                      leading: Icon(
                        _code == opt.$1
                            ? Symbols.radio_button_checked
                            : Symbols.radio_button_unchecked,
                        color: _code == opt.$1
                            ? colors.primary
                            : colors.textSecondary,
                      ),
                      title: Text(
                        opt.$2(l10n),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: dimens.sm),
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: l10n.safetyReasonNoteLabel,
              hintText: l10n.safetyReasonNoteHint,
            ),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.safetyReasonCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  // A coded selection is REQUIRED — a note alone never satisfies the
                  // gate (D6-44). The button is disabled until a code is picked.
                  onPressed: (_code == null || _code!.isEmpty)
                      ? null
                      : () {
                          final note = _note.text.trim();
                          Navigator.of(context).pop(InteractionAck(
                            code: _code!,
                            note: note.isEmpty ? null : note,
                          ));
                        },
                  child: Text(l10n.safetyReasonConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The coded reason options for a gating finding — SHORT and tailored to the finding's
/// KIND, read against the finding's own per-pair action line shown above them (D6-44's
/// "customised to the exact drug pair"). Deliberately NOT one untailored global list
/// (F7) and NOT a mandatory typed box. A fully-curated per-EXACT-pair reason dataset is
/// clinical curation content (a sibling of DF-80) that the …0103 reference layer does
/// not yet carry — see the SUMMARY deviation + the deferred curation item.
List<(String, String Function(AppLocalizations))> _reasonOptions(
    SafetyFinding finding) {
  if (finding.kind == 'unresolved') {
    return [
      ('product_identity_confirmed_pack', (l) => l.safetyReasonProductConfirmedPack),
      ('product_confirmed_prescriber',
          (l) => l.safetyReasonProductConfirmedPrescriber),
      ('prescriber_reviewed', (l) => l.safetyReasonPrescriberReviewed),
    ];
  }
  return [
    ('prescriber_reviewed', (l) => l.safetyReasonPrescriberReviewed),
    ('acted_on_guidance', (l) => l.safetyReasonActedOnGuidance),
    ('benefit_outweighs_risk', (l) => l.safetyReasonBenefitOutweighs),
    ('patient_counselled', (l) => l.safetyReasonPatientCounselled),
  ];
}

// ── Small building blocks ──────────────────────────────────────────────────────────
class _PairLine extends StatelessWidget {
  const _PairLine({required this.finding});
  final SafetyFinding finding;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final b = finding.b;
    final text = (b == null || b.isEmpty)
        ? finding.a
        : l10n.safetyPair(finding.a, b);
    return Text(
      text,
      style: Theme.of(context)
          .textTheme
          .titleSmall
          ?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}

class _RiskLine extends StatelessWidget {
  const _RiskLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium,
      );
}

class _ActionLine extends StatelessWidget {
  const _ActionLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Symbols.arrow_forward, size: 16, color: colors.primary),
        SizedBox(width: dimens.xs),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.source});
  final String source;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    return Text(
      l10n.safetySourceLabel(source),
      style: Theme.of(context)
          .textTheme
          .bodySmall
          ?.copyWith(color: colors.textSecondary),
    );
  }
}

class _RunningRow extends StatelessWidget {
  const _RunningRow({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Row(
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(width: dimens.sm),
        Text(
          l10n.safetyPanelRunning,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

class _AllClearRow extends StatelessWidget {
  const _AllClearRow({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: statusTintBg(context,
            fg: colors.labNormal, lightTint: colors.labNormalBg),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: statusTintBorder(context, colors.labNormal),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.check_circle, size: 20, color: colors.labNormal),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.safetyAllClearTitle,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.labNormal,
                      ),
                ),
                SizedBox(height: dimens.xs),
                Text(
                  l10n.safetyAllClearSubline,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverageWarning extends StatelessWidget {
  const _CoverageWarning({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.info, size: 16, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              l10n.safetyCoverageWarning,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _HonestyNote extends StatelessWidget {
  const _HonestyNote({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.shield, size: 16, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              l10n.safetyHonestyNote,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _GateNote extends StatelessWidget {
  const _GateNote({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.block, size: 16, color: colors.labCritical),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );
  }
}

class _FailClosedCard extends StatelessWidget {
  const _FailClosedCard({
    required this.title,
    required this.body,
    required this.onRetry,
    required this.showRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;
  final bool showRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      width: double.infinity,
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: statusTintBg(context,
            fg: colors.labCritical, lightTint: colors.labCriticalBg),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: colors.labCritical, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.error, size: 20, color: colors.labCritical),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.labCritical,
                      ),
                ),
              ),
            ],
          ),
          SizedBox(height: dimens.xs),
          Text(body, style: Theme.of(context).textTheme.bodyMedium),
          if (showRetry) ...[
            SizedBox(height: dimens.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Symbols.refresh, size: 18),
                label: Text(l10n.safetyRetry),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Tier styling (icon + label + colour) — via the shared StatusPill, never a
//    hand-rolled per-file tier/status chip (the DF-71 shared-widget rule). ──────────
Color _tierFg(BuildContext context, SafetyFinding finding) {
  final colors = context.wumiColors;
  return switch (finding.tier) {
    SafetyTier.contraindicated => colors.labCritical,
    SafetyTier.major => colors.labCritical,
    SafetyTier.moderate => colors.labAbnormal,
    SafetyTier.minor => colors.pending,
    SafetyTier.unknown => colors.pending,
  };
}

StatusPill _tierPill(BuildContext context, SafetyFinding finding) {
  final l10n = AppLocalizations.of(context)!;
  final colors = context.wumiColors;
  final (fg, lightTint, icon, label) = switch (finding.tier) {
    SafetyTier.contraindicated => (
        colors.labCritical,
        colors.labCriticalBg,
        Symbols.block,
        l10n.safetyTierContraindicated,
      ),
    SafetyTier.major => finding.kind == 'unresolved'
        ? (
            colors.labCritical,
            colors.labCriticalBg,
            Symbols.help,
            l10n.safetyKindUnresolved,
          )
        : (
            colors.labCritical,
            colors.labCriticalBg,
            Symbols.error,
            l10n.safetyTierMajor,
          ),
    SafetyTier.moderate => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.warning,
        l10n.safetyTierModerate,
      ),
    SafetyTier.minor || SafetyTier.unknown => (
        colors.pending,
        colors.pendingBg,
        Symbols.info,
        l10n.safetyTierModerate,
      ),
  };
  return StatusPill(label: label, fg: fg, lightTint: lightTint, icon: icon);
}
