import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/asserted_fact.dart';
import '../providers/medical_info_provider.dart';
import 'add_fact_sheet.dart';

/// The **provider-fact detail** sheet (UI-SPEC §6 / D3-16) — a `radiusLg`/`radiusXl`
/// bottom sheet for a READ-ONLY clinician-recorded fact. Shows the full provenance
/// (recorder name/role · facility · linked visit date) + the decrypted note, and
/// the **PAT-05 inline edit-block** copy where an edit would be — there is NO edit
/// and NO delete affordance (a provider fact can never be changed by the patient).
class ProviderFactDetailSheet extends StatelessWidget {
  const ProviderFactDetailSheet._({required this.fact});

  final AssertedFact fact;

  static Future<void> show(BuildContext context, AssertedFact fact) {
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
      builder: (_) => ProviderFactDetailSheet._(fact: fact),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final prov = fact.provenance;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(fact: fact),
              SizedBox(height: dimens.lg),

              // ── Full provenance (who · where · which visit) ────────────────
              Text(
                l10n.medicalInfoProvenanceTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.sm),
              _ProvenanceRow(
                icon: Symbols.badge,
                label: l10n.medicalInfoProvenanceRecordedBy,
                value: _recorderLine(l10n, prov),
              ),
              if (prov?.facilityName != null)
                _ProvenanceRow(
                  icon: Symbols.local_hospital,
                  label: l10n.medicalInfoProvenanceFacility,
                  value: prov!.facilityName!,
                ),
              _ProvenanceRow(
                icon: Symbols.event,
                label: prov?.visitDate != null
                    ? l10n.medicalInfoProvenanceVisit
                    : l10n.medicalInfoProvenanceRecordedBy,
                value: prov?.visitDate != null
                    ? AppDateFormat.of('d MMM yyyy').format(prov!.visitDate!)
                    : (fact.recordedDate != null
                        ? AppDateFormat.of('d MMM yyyy').format(fact.recordedDate!)
                        : l10n.medicalInfoProvenanceNoVisit),
              ),

              SizedBox(height: dimens.lg),
              Text(
                l10n.medicalInfoNotesLabel,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.xs),
              Text(
                (fact.note == null || fact.note!.isEmpty)
                    ? l10n.medicalInfoNoNote
                    : fact.note!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),

              SizedBox(height: dimens.lg),
              // ── PAT-05 inline edit-block (verbatim shape) — NO edit, NO delete ─
              Container(
                padding: EdgeInsetsDirectional.all(dimens.md),
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(dimens.radiusMd),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.lock, size: 20, color: colors.primary),
                    SizedBox(width: dimens.sm),
                    Expanded(
                      child: Text(
                        l10n.medicalInfoPat05Block(
                          _recorderLine(l10n, prov),
                          prov?.facilityName ?? l10n.medicalInfoUnknownFacility,
                          fact.recordedDate != null
                              ? AppDateFormat.of('d MMM yyyy')
                                  .format(fact.recordedDate!)
                              : l10n.medicalInfoUnknownDate,
                        ),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: dimens.sm),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.medicalInfoDetailClose),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _recorderLine(AppLocalizations l10n, FactProvenance? prov) {
    final name = prov?.recorderName;
    final role = prov?.recorderRole;
    if (name == null || name.isEmpty) {
      return l10n.medicalInfoProvenanceUnknownRecorder;
    }
    if (role == null || role.isEmpty) return name;
    return '$name · ${_humanRole(role)}';
  }

  // A human-cased role from the coarse-role wire token (doctor, nurse, …).
  String _humanRole(String role) {
    final cleaned = role.replaceAll('_', ' ');
    if (cleaned.isEmpty) return cleaned;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}

/// The **self-fact detail** sheet — for an asserter='patient' fact the owner may
/// edit or delete. Offers an Edit action (re-opens the add/edit sheet in edit
/// mode) and a Delete action behind the "Delete this note?" confirm (UI-SPEC §6).
class SelfFactDetailSheet extends ConsumerWidget {
  const SelfFactDetailSheet._({required this.fact});

  final AssertedFact fact;

  static Future<void> show(BuildContext context, AssertedFact fact) {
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
      builder: (_) => SelfFactDetailSheet._(fact: fact),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(fact: fact),
              SizedBox(height: dimens.lg),
              Text(
                l10n.medicalInfoNotesLabel,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.xs),
              Text(
                (fact.note == null || fact.note!.isEmpty)
                    ? l10n.medicalInfoNoNote
                    : fact.note!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              SizedBox(height: dimens.lg),
              Wrap(
                spacing: dimens.sm,
                runSpacing: dimens.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Symbols.edit, size: 18),
                    label: Text(l10n.medicalInfoEditCta),
                    onPressed: () {
                      Navigator.of(context).pop();
                      AddFactSheet.showEdit(context, fact);
                    },
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.labCritical,
                    ),
                    icon: const Icon(Symbols.delete, size: 18),
                    label: Text(l10n.medicalInfoDeleteCta),
                    onPressed: () => _confirmDelete(context, ref),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.medicalInfoDeleteConfirmTitle),
        content: Text(l10n.medicalInfoDeleteConfirmBody(fact.codeDisplay)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.medicalInfoCancelCta),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.medicalInfoDeleteConfirmAction,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref.read(medicalInfoProvider.notifier).deleteFact(
          kind: fact.kind,
          id: fact.id,
          errorMessage: l10n.medicalInfoSaveError,
        );
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// The shared header of both detail sheets — the kind-icon tile + the coded
/// display + the recorded date.
class _Header extends StatelessWidget {
  const _Header({required this.fact});

  final AssertedFact fact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(dimens.radiusMd),
          ),
          child: Icon(_kindIcon(fact.kind), color: colors.primary),
        ),
        SizedBox(width: dimens.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fact.codeDisplay,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SizedBox(height: dimens.xs / 2),
              Text(
                fact.recordedDate != null
                    ? AppDateFormat.of('d MMM yyyy').format(fact.recordedDate!)
                    : l10n.medicalInfoUnknownDate,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProvenanceRow extends StatelessWidget {
  const _ProvenanceRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.textSecondary),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: colors.textSecondary),
                ),
                Text(
                  value,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

IconData _kindIcon(AssertedFactKind kind) => switch (kind) {
      AssertedFactKind.allergy => Symbols.allergy,
      AssertedFactKind.condition => Symbols.health_metrics,
    };
