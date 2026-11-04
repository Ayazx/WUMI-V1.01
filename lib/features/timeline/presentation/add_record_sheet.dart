import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';

/// Where a patient self-report attaches (UI-SPEC §2 D3-04): a new visit the
/// patient creates, no visit (a standalone note), or an existing visit the
/// patient created — **never** an app/hospital (clinician-authored) visit.
enum _AttachTarget { newVisit, noVisit, existingSelfVisit }

/// The **self-report add sheet** (UI-SPEC §2, primary CTA "Add a record"). The
/// patient chooses how the note attaches (asserter=self) and writes a note.
///
/// Scope boundary (Plan 02 locked seam, ENGINEERING.md §2 — no fake writes): the
/// four timeline source tables (encounters / diagnostic_reports /
/// medication_requests / observations) are **clinician-authored**; patient
/// authoring of the timeline is the **Phase-4** seam (patient-asserted
/// allergies/conditions have their OWN write path in the Medical-info surface,
/// Plan 03-04, not the timeline UNION). So this sheet is the complete UI
/// surface, and Save surfaces the **honest** "coming in a later update" outcome
/// rather than fabricating a clinical row. The **provider-request** fulfilment
/// hook is architected but INERT here (no visible affordance — Phase 4).
class AddRecordSheet extends StatefulWidget {
  const AddRecordSheet._();

  static Future<void> show(BuildContext context) {
    final dimens = context.wumiDimens;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusXl),
        ),
      ),
      builder: (_) => const AddRecordSheet._(),
    );
  }

  @override
  State<AddRecordSheet> createState() => _AddRecordSheetState();
}

class _AddRecordSheetState extends State<AddRecordSheet> {
  _AttachTarget _target = _AttachTarget.newVisit;
  final _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return SafeArea(
      child: Padding(
        // Lift above the keyboard so the note field stays visible.
        padding: EdgeInsetsDirectional.fromSTEB(
          dimens.lg,
          dimens.md,
          dimens.lg,
          dimens.lg + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.timelineAddSheetTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SizedBox(height: dimens.lg),
              Text(
                l10n.timelineAddSheetAttachLabel,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.xs),
              // Calm-Clinical (flat) radio choices — this is a form surface.
              RadioGroup<_AttachTarget>(
                groupValue: _target,
                onChanged: (v) => setState(() => _target = v ?? _target),
                child: Column(
                  children: [
                    RadioListTile<_AttachTarget>(
                      value: _AttachTarget.newVisit,
                      title: Text(l10n.timelineAddSheetNewVisit),
                      secondary: const Icon(Symbols.add_circle),
                    ),
                    RadioListTile<_AttachTarget>(
                      value: _AttachTarget.noVisit,
                      title: Text(l10n.timelineAddSheetNoVisit),
                      secondary: const Icon(Symbols.note),
                    ),
                    RadioListTile<_AttachTarget>(
                      value: _AttachTarget.existingSelfVisit,
                      title: Text(l10n.timelineAddSheetExistingVisit),
                      secondary: const Icon(Symbols.event),
                    ),
                  ],
                ),
              ),
              SizedBox(height: dimens.md),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: l10n.timelineAddSheetNoteLabel,
                  helperText: l10n.timelineAddSheetNoteHint,
                  helperMaxLines: 2,
                ),
              ),
              SizedBox(height: dimens.md),
              // Honest Phase-4 seam note (never hidden — the patient knows the
              // authoring write lands later; provider entries appear today).
              Container(
                padding: EdgeInsetsDirectional.all(dimens.md),
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(dimens.radiusMd),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.info, size: 20, color: colors.primary),
                    SizedBox(width: dimens.sm),
                    Expanded(
                      child: Text(
                        l10n.timelineAddSheetComingSoon,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: dimens.lg),
              SizedBox(
                width: double.infinity,
                height: 52, // locked 52dp primary CTA
                child: FilledButton.icon(
                  onPressed: () => _onSave(context),
                  icon: const Icon(Symbols.check),
                  label: Text(l10n.timelineAddSheetSave),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onSave(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Patient authoring of the timeline tables is the Phase-4 seam — surface the
    // honest outcome instead of fabricating a write (ENGINEERING.md §2). The chosen
    // [_target] + note are the real UI inputs the Phase-4 write RPC will consume.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.timelineAddSheetComingSoon)),
    );
    Navigator.of(context).pop();
  }
}
