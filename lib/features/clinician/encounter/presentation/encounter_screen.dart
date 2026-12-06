import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/l10n/app_date_format.dart';
import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/clinical_form_scaffold.dart';
import '../../../../core/widgets/status_pill.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../timeline/domain/timeline_entry.dart';
import '../../prescribe/providers/prescribe_provider.dart';
import '../../record/presentation/widgets/clinician_summary_header.dart';
import '../../record/providers/clinician_record_provider.dart';
import '../data/encounter_repository.dart';
import '../domain/consultation_document.dart';
import '../domain/encounter_draft.dart';
import '../providers/encounter_provider.dart';
import 'widgets/consultation_fields.dart';
import 'widgets/diagnosis_picker.dart';
import 'widgets/vitals_entry.dart';

/// The encounter documentation screen (ENC-02, approved composition ⑥) — Treatment
/// **A · Calm Clinical** (flat), a single-scroll sectioned form built on the shared
/// [ClinicalFormScaffold]: visit-type chips → 🔒 Note + Assessment → ICD-10
/// removable dx chips + search → configurable vitals; a Draft chip + "Draft saved";
/// a sticky "Finalize encounter" (→ "Add addendum" once finalized). Tokens-only,
/// light + dark AA.
class EncounterScreen extends ConsumerStatefulWidget {
  const EncounterScreen({
    super.key,
    this.encounterId,
    required this.patientId,
    required this.organizationId,
    this.patientName,
    this.partOfEncounterId,
    this.episodeOfCareId,
  });

  final String? encounterId;
  final String patientId;
  final String organizationId;
  final String? patientName;

  /// D4-35 care-thread links — non-null only when this visit is a follow-up booked
  /// FROM another visit; threaded silently to api_save_encounter on finalize.
  final String? partOfEncounterId;
  final String? episodeOfCareId;

  @override
  ConsumerState<EncounterScreen> createState() => _EncounterScreenState();
}

class _EncounterScreenState extends ConsumerState<EncounterScreen> {
  late final EncounterArgs _args = (
    encounterId: widget.encounterId,
    patientId: widget.patientId,
    organizationId: widget.organizationId,
    patientName: widget.patientName,
    partOfEncounterId: widget.partOfEncounterId,
    episodeOfCareId: widget.episodeOfCareId,
  );

  late final TextEditingController _reasonCtrl;
  late final TextEditingController _assessmentCtrl;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(encounterProvider(_args)).draft;
    _reasonCtrl = TextEditingController(text: draft.reason ?? '');
    _assessmentCtrl = TextEditingController(text: draft.assessment ?? '');
    _lifecycleListener = AppLifecycleListener(
      onPause: () => unawaited(_notifier.flushLocalDraft()),
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _reasonCtrl.dispose();
    _assessmentCtrl.dispose();
    super.dispose();
  }

  EncounterNotifier get _notifier =>
      ref.read(encounterProvider(_args).notifier);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(encounterProvider(_args));
    final draft = state.draft;
    final editable =
        !draft.isReadOnly &&
        !state.loading &&
        !state.loadFailed &&
        !state.submitting &&
        state.restorable == null;

    // Surface a write failure as a SnackBar (the draft is always kept).
    ref.listen(encounterProvider(_args), (prev, next) {
      if (prev?.loading == true && !next.loading && !next.loadFailed) {
        _setControllers(next.draft);
      }
      if (next.actionError != null && next.actionError != prev?.actionError) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(_errorMessage(l10n, next.actionError!)),
              action: next.actionError == EncounterErrorKind.conflict
                  ? SnackBarAction(
                      label: 'Review current note',
                      onPressed: () => _notifier.reloadVersion(),
                    )
                  : null,
            ),
          );
      }
    });

    return Scaffold(
      appBar: AppBar(
        // The AppBar carries the STATIC screen title only. It used to render
        // "New encounter · {patient name}", and an AppBar title cannot wrap:
        // `app_bar.dart` wraps it in a `DefaultTextStyle(softWrap: false,
        // overflow: ellipsis)`, so it can only ellipsize. At the theme's
        // titleLarge (22sp) the "New encounter · " prefix alone measures ~148dp
        // of the ~165dp the middle slot had left once the lifecycle chip and the
        // overflow menu took theirs — the patient's name was clipped to
        // zero-to-two characters at scale 1.0. Identity is never truncated
        // (founder rule), so the name moved into the body header where it WRAPS,
        // and the lifecycle chip went with it (see [_EncounterHeader]).
        title: Text(l10n.encounterTitle),
        actions: [
          if (editable)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'discard') _confirmDiscard(l10n);
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'discard',
                  child: Text(l10n.encounterDiscardAction),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: ClinicalFormScaffold(
          submitting: state.submitting,
          submitEnabled:
              !state.loading && !state.loadFailed && state.restorable == null,
          submitLabel: editable
              ? l10n.encounterFinalizeCta
              : l10n.encounterAddendumCta,
          submitIcon: editable ? Symbols.lock : Symbols.history_edu,
          onSubmit: editable
              ? () => _confirmFinalize(l10n)
              : () => _addAddendum(l10n),
          banner: state.restorable == null
              ? null
              : _RestoreBanner(
                  draft: state.restorable!,
                  onResume: _notifier.canResumeRestore
                      ? () => _resume(state.restorable!)
                      : null,
                  onReview: !state.loading && !state.loadFailed
                      ? () => _reviewRetainedDraft(state.restorable!)
                      : null,
                  onDiscard: () => _notifier.discardRestore(),
                ),
          header: _EncounterHeader(
            patientName: draft.patientName,
            lifecycle: draft.lifecycle,
            saved:
                draft.lastSavedAt != null &&
                !state.savingLocal &&
                !state.localSaveFailed,
            localSaveFailed: state.localSaveFailed,
          ),
          sections: [
            if (state.loading)
              const ClinicalFormSection(
                title: 'Loading consultation',
                children: [LinearProgressIndicator()],
              )
            else if (state.loadFailed)
              ClinicalFormSection(
                title: 'Consultation unavailable',
                children: [
                  const Text(
                    'The current encounter could not be verified. Your local draft is retained.',
                  ),
                  TextButton(
                    onPressed: _notifier.reloadVersion,
                    child: const Text('Try again'),
                  ),
                ],
              )
            else ...[
              ClinicalFormSection(
                title: 'Patient context',
                children: [_ChartContext(patientId: widget.patientId)],
              ),
              // 1 · Visit type
              ClinicalFormSection(
                title: l10n.encounterSectionVisitType,
                children: [
                  _ClassChips(
                    selected: draft.classCode,
                    enabled: editable,
                    onSelect: _notifier.setClass,
                  ),
                ],
              ),
              // 2 · Note + Assessment (encrypted 🔒)
              ClinicalFormSection(
                title: l10n.encounterSectionNote,
                leadingIcon: Symbols.lock,
                children: [
                  _Field(
                    controller: _reasonCtrl,
                    label: l10n.encounterReasonLabel,
                    enabled: editable,
                    validator: editable
                        ? ClinicalFormScaffold.requiredValidator(
                            l10n.encounterReasonRequired,
                          )
                        : null,
                    onChanged: (v) => _notifier.setReason(v),
                  ),
                  if (draft.note?.trim().isNotEmpty == true)
                    ListTile(
                      title: const Text('Prior narrative note'),
                      subtitle: Text(draft.note!),
                    ),
                  ConsultationFields(
                    document:
                        draft.consultation ??
                        ConsultationDocument(
                          template:
                              draft.classCode == EncounterClassCodes.telehealth
                              ? ConsultationTemplate.telehealth
                              : ConsultationTemplate.acute,
                        ),
                    editable: editable,
                    onChanged: _notifier.setConsultation,
                  ),
                  SizedBox(height: context.wumiDimens.sm),
                  _Field(
                    controller: _assessmentCtrl,
                    label: l10n.encounterAssessmentLabel,
                    enabled: editable,
                    maxLines: 3,
                    onChanged: (v) => _notifier.setAssessment(v),
                  ),
                ],
              ),
              if (editable && draft.encounterId != null)
                ClinicalFormSection(
                  title: 'Orders and prescriptions',
                  children: [
                    Wrap(
                      spacing: context.wumiDimens.sm,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => context.push(
                            RouteNames.clinicianOrderTestPath(
                              draft.encounterId!,
                              partOfEncounterId: widget.partOfEncounterId,
                            ),
                          ),
                          icon: const Icon(Symbols.labs),
                          label: Text(l10n.recordOrderTestCta),
                        ),
                        if (ref.watch(canPrescribeProvider).value ?? false)
                          OutlinedButton.icon(
                            onPressed: () => context.push(
                              RouteNames.clinicianPrescribePath(
                                encounterId: draft.encounterId!,
                                patientId: draft.patientId,
                                partOfEncounterId: widget.partOfEncounterId,
                                episodeOfCareId: widget.episodeOfCareId,
                              ),
                            ),
                            icon: const Icon(Symbols.prescriptions),
                            label: Text(l10n.recordPrescribeCta),
                          ),
                      ],
                    ),
                  ],
                ),
              // 3 · Diagnoses
              ClinicalFormSection(
                title: l10n.encounterSectionDiagnoses,
                children: [
                  DiagnosisPicker(
                    diagnoses: draft.diagnoses,
                    enabled: editable,
                    onAdd: _notifier.addDiagnosis,
                    onRemove: _notifier.removeDiagnosis,
                  ),
                ],
              ),
              // 4 · Vitals
              ClinicalFormSection(
                title: l10n.encounterSectionVitals,
                children: [
                  VitalsEntry(
                    vitals: draft.vitals,
                    enabled: editable,
                    onChanged: _notifier.setVitalValue,
                    onRemove: _notifier.removeVital,
                    onAdd: _notifier.addVital,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _resume(EncounterDraft r) {
    if (!_notifier.canResumeRestore) return;
    _setControllers(r);
    _notifier.resumeRestore();
  }

  void _setControllers(EncounterDraft r) {
    _reasonCtrl.text = r.reason ?? '';
    _assessmentCtrl.text = r.assessment ?? '';
  }

  String _errorMessage(
    AppLocalizations l10n,
    EncounterErrorKind kind,
  ) => switch (kind) {
    EncounterErrorKind.offline => l10n.encounterErrorOffline,
    EncounterErrorKind.locked => l10n.encounterErrorLocked,
    EncounterErrorKind.notEditable => l10n.encounterErrorNotEditable,
    EncounterErrorKind.notFound => l10n.encounterErrorNotFound,
    EncounterErrorKind.permissionDenied => l10n.encounterErrorPermission,
    EncounterErrorKind.conflict =>
      'This encounter was modified elsewhere. Review the current note before continuing.',
    EncounterErrorKind.generic => l10n.encounterErrorGeneric,
  };

  Future<void> _confirmFinalize(AppLocalizations l10n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.encounterFinalizeConfirmTitle),
        content: Text(l10n.encounterFinalizeConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.encounterFinalizeConfirmCta),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final draft = ref.read(encounterProvider(_args)).draft;
    if (draft.consultation == null) {
      _notifier.setConsultation(
        ConsultationDocument(
          template: draft.classCode == EncounterClassCodes.telehealth
              ? ConsultationTemplate.telehealth
              : ConsultationTemplate.acute,
        ),
      );
    }
    final success = await _notifier.finalize();
    if (success && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.encounterFinalizedToast)));
    }
  }

  Future<void> _confirmDiscard(AppLocalizations l10n) async {
    final name = widget.patientName ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.encounterDiscardConfirmTitle),
        content: Text(l10n.encounterDiscardConfirmBody(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.wumiColors.consentRevoked,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.encounterDiscardConfirmCta),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _notifier.discardDraft();
      if (!mounted) return;
      // GUARDED. `/clinician/encounter/:id` is a TOP-LEVEL route and the debug
      // jump menu enters it with `context.go`, so the stack can be ONE page deep
      // — and in go_router 17.3.0 `context.pop()` on an empty back stack THROWS
      // `GoError('There is nothing to pop')`. The draft is discarded by this
      // point, so this form is a dead end: fall back to the point-of-care record
      // the encounter is documented FROM. `/clinician/` is a prefix doctor and
      // nurse both share, so this is never a role claim either rail would be
      // bounced off (unlike a hardcoded `/doctor/...` — DF-133/DF-134).
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(RouteNames.clinicianPatientRecordPath(widget.patientId));
      }
    }
  }

  Future<void> _reviewRetainedDraft(EncounterDraft draft) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Retained local draft'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Compare this draft with the current consultation before re-entering changes.',
            ),
            if (draft.reason case final String reason) Text(reason),
            if (draft.note case final String note) Text(note),
            for (final field
                in draft.consultation?.fields ?? const <ConsultationField>[])
              ListTile(title: Text(field.label), subtitle: Text(field.value)),
            if (draft.assessment case final String assessment) Text(assessment),
            for (final diagnosis in draft.diagnoses) Text(diagnosis.display),
            for (final vital in draft.vitals)
              if (vital.value != null)
                Text('${vital.label}: ${vital.value} ${vital.unit}'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _addAddendum(AppLocalizations l10n) async {
    // The dialog owns + disposes its controller (see [_AddendumDialog]); disposing a
    // local controller synchronously after `showDialog` races the exit animation and
    // crashes with `_dependents.isEmpty`.
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const _AddendumDialog(),
    );
    if (text == null || text.isEmpty) return;
    final success = await _notifier.addAddendum(text);
    if (success && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.encounterAddendumSavedToast)),
        );
    }
  }
}

class _ChartContext extends StatelessWidget {
  const _ChartContext({required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Review available history'),
    children: [
      Consumer(
        builder: (context, ref, child) {
          final provider = clinicianRecordProvider(patientId, null);
          return ref
              .watch(provider)
              .when(
                data: (summary) {
                  final visits = summary.timeline
                      .where(
                        (entry) =>
                            entry.entryType == TimelineEntryType.encounter &&
                            !entry.isVaulted,
                      )
                      .take(3)
                      .toList(growable: false);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClinicianSummaryHeader(summary: summary),
                      if (visits.isNotEmpty)
                        const ListTile(title: Text('Recent accessible visits')),
                      for (final visit in visits)
                        ListTile(
                          title: Text(visit.title),
                          subtitle: visit.occurredAt == null
                              ? null
                              : Text(
                                  AppDateFormat.of(
                                    'd MMM yyyy',
                                  ).format(visit.occurredAt!),
                                ),
                        ),
                    ],
                  );
                },
                loading: () => const LinearProgressIndicator(),
                error: (error, stackTrace) => ListTile(
                  title: const Text('Chart context unavailable'),
                  trailing: TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('Retry'),
                  ),
                ),
              );
        },
      ),
    ],
  );
}

/// A labelled, bordered text field (Calm Clinical flat — never glass/depth).
class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.onChanged,
    this.maxLines = 1,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final int maxLines;
  final String? Function(String?)? validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      enabled: enabled,
      maxLines: maxLines,
      validator: validator,
      onChanged: onChanged,
      decoration: InputDecoration(labelText: label),
    );
  }
}

/// The visit-type chips (D4-14) — selected = `primary`; flat, ≥48dp.
class _ClassChips extends StatelessWidget {
  const _ClassChips({
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final labels = <String, String>{
      EncounterClassCodes.outpatient: l10n.encounterClassOutpatient,
      EncounterClassCodes.emergency: l10n.encounterClassEmergency,
      EncounterClassCodes.inpatient: l10n.encounterClassInpatient,
      EncounterClassCodes.telehealth: l10n.encounterClassTelehealth,
    };
    return Wrap(
      spacing: dimens.sm,
      runSpacing: dimens.xs,
      children: [
        for (final code in EncounterClassCodes.all)
          ChoiceChip(
            label: Text(labels[code]!),
            selected: selected == code,
            onSelected: enabled ? (_) => onSelect(code) : null,
          ),
      ],
    );
  }
}

/// The lifecycle chip (Draft / Finalized / Amended) — color + icon + text (D3-33
/// hues; never color-only).
///
/// ## It renders through the SHARED [StatusPill] — and that fixed a real
/// WCAG-AA failure, measured rather than argued
///
/// This used to hand-roll the pill: a `Container` painting
/// `fg.withValues(alpha: 0.14)` around a `mainAxisSize.min` `Row` whose `Text`
/// was wrapped in nothing. Both halves of that were wrong.
///
/// **The contrast half.** A 0.14 wash is translucent, so the chip's real
/// background is 86% of *whatever it is painted on* — and this chip USED TO live
/// in `AppBar.actions`, where `app_theme.dart:60` sets the light-mode
/// background to **`primary`**, the brand teal. So a light-mode
/// status hue (chosen to sit on a near-white D3-33 tint) was being drawn over
/// dark teal. Measured with the project's own auditor (`scripts/wcag_audit.py`,
/// which parses the token file rather than hardcoding hexes), across all three
/// themes x light + dark: **12 of 18 pairings FAILED AA**, worst **1.05:1**
/// against a 4.5 floor — every light-mode pairing between 1.05 and 1.34, i.e.
/// the label was very nearly invisible. `StatusPill` paints the OPAQUE
/// `lightTint` token in light and a faint `fg` wash over `surface` in dark, so
/// the same three states now measure **4.84 / 6.49 / 6.73**.
///
/// That mattered clinically, not just cosmetically: Draft vs Finalized is the
/// difference between an encounter that is still editable and one that is part
/// of the record.
///
/// **The overflow half.** The unwrapped `Text` was the exact
/// `Row(mainAxisSize: .min)` shape that overflowed the provider schedule by
/// 31px; `StatusPill` carries the `Flexible` + ellipsis fix.
///
/// Why it was invisible for so long: the design gate measures the pairings its
/// generator produces, and a chip that hand-rolls its own colours is in nobody's
/// generator (**M-042** — a proven guard that is never generalised READS as
/// coverage).
///
/// The chip now renders in the form header ([_EncounterHeader]) rather than in
/// `AppBar.actions` — it was ALSO one of the two intrinsic-width trailing
/// children eating the AppBar's middle slot and clipping the patient's name (see
/// the `title:` comment in `build`). In the header it sits on `surface`, has the
/// full 328dp row, and its `lightTint` is the token it was rated against.
class _LifecycleChip extends StatelessWidget {
  const _LifecycleChip({required this.lifecycle});

  final EncounterLifecycle lifecycle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    // The fg + its MATCHING D3-33 light tint, always as a pair — passing a
    // mismatched pair is what `statusTintBg`'s doc warns about.
    final (fg, lightTint, icon, label) = switch (lifecycle) {
      EncounterLifecycle.draft => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.edit_note,
        l10n.encounterChipDraft,
      ),
      EncounterLifecycle.finalized => (
        colors.labNormal,
        colors.labNormalBg,
        Symbols.lock,
        l10n.encounterChipFinalized,
      ),
      EncounterLifecycle.amended => (
        colors.pending,
        colors.pendingBg,
        Symbols.history_edu,
        l10n.encounterChipAmended,
      ),
    };

    return StatusPill(label: label, fg: fg, lightTint: lightTint, icon: icon);
  }
}

/// The draft-restore banner (D4-32) — offered when a saved local draft is found
/// on open ("You have an unsaved encounter… Resume or discard?").
class _RestoreBanner extends StatelessWidget {
  const _RestoreBanner({
    required this.draft,
    required this.onResume,
    required this.onReview,
    required this.onDiscard,
  });

  final EncounterDraft draft;
  final VoidCallback? onResume;
  final VoidCallback? onReview;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final name = draft.patientName ?? '—';
    final time = draft.lastSavedAt == null
        ? '—'
        : AppDateFormat.of('d MMM, h:mm a').format(draft.lastSavedAt!);

    return Container(
      width: double.infinity,
      color: colors.accentSoft,
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.encounterRestoreBanner(name, time),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: dimens.xs),
          if (onResume == null && onReview != null)
            const Text(
              'The saved draft and current encounter have different versions.',
            ),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(
                onPressed: onDiscard,
                child: Text(l10n.encounterRestoreDiscard),
              ),
              SizedBox(width: dimens.sm),
              if (onResume != null)
                FilledButton(
                  onPressed: onResume,
                  child: Text(l10n.encounterRestoreResume),
                )
              else if (onReview != null)
                FilledButton(
                  onPressed: onReview,
                  child: const Text('Review retained draft'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The form header (composition ⑥) — WHOSE encounter this is, then the lifecycle
/// chip beside the quiet "✓ Draft saved" line.
///
/// Both the patient's name and the chip used to live in the [AppBar]: the name
/// interpolated into a title that can only ellipsize, the chip as an
/// intrinsic-width action eating the middle slot. Here the name is a `titleMedium`
/// that WRAPS (identity is never truncated) and the chip has a full-width row.
///
/// The chip + the saved line sit in a [Wrap] so that at a large text scale they
/// flow onto separate runs instead of overflowing — the `Row(mainAxisSize: .min)`
/// shape is exactly what overflowed elsewhere.
class _EncounterHeader extends StatelessWidget {
  const _EncounterHeader({
    required this.patientName,
    required this.lifecycle,
    required this.saved,
    required this.localSaveFailed,
  });

  /// The patient's display name, or null when the caller did not carry one
  /// (a debug jump). Never a placeholder.
  final String? patientName;

  final EncounterLifecycle lifecycle;

  /// True once a draft has been persisted — renders the "✓ Draft saved" line.
  final bool saved;
  final bool localSaveFailed;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final name = patientName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (name != null) ...[
          Text(
            name,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.xs),
        ],
        Wrap(
          spacing: dimens.sm,
          runSpacing: dimens.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _LifecycleChip(lifecycle: lifecycle),
            if (saved) _DraftSavedLine(),
          ],
        ),
        if (localSaveFailed)
          const Text('Local draft could not be saved. Keep this screen open.'),
      ],
    );
  }
}

/// The quiet "✓ Draft saved" line (composition ⑥).
class _DraftSavedLine extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Row(
      // Sized by its content — it is laid out inside the header's `Wrap`, which
      // hands its children unbounded width.
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Symbols.check, size: 14, color: colors.labNormal),
        SizedBox(width: dimens.xs),
        Text(
          l10n.encounterDraftSaved,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// The "add addendum" dialog. A StatefulWidget so it OWNS + disposes its
/// [TextEditingController] on route unmount — disposing a local controller synchronously
/// after `showDialog` returns races the exit animation and trips `debugAssertNotDisposed`
/// (the red-screen `_dependents.isEmpty` cascade).
class _AddendumDialog extends StatefulWidget {
  const _AddendumDialog();

  @override
  State<_AddendumDialog> createState() => _AddendumDialogState();
}

class _AddendumDialogState extends State<_AddendumDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.encounterAddendumTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 4,
        decoration: InputDecoration(hintText: l10n.encounterAddendumHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.encounterAddendumSave),
        ),
      ],
    );
  }
}
