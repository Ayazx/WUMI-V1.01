import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../reference_data/data/coded_catalog_repository.dart';
import '../../reference_data/domain/coded_item.dart';
import '../domain/asserted_fact.dart';
import '../providers/medical_info_provider.dart';

/// Which kind of fact the add sheet captures (UI-SPEC §6 CTAs).
enum AddFactMode { allergy, condition, bloodGroup }

/// The coded system URIs the medical-info search targets (mirror the seeded
/// catalogs — …0050 allergens, …0028 ICD-10, …0049 clinical-fact).
const String _kAllergenSystem = 'urn:wumi:allergen';
const String _kIcd10System = 'http://hl7.org/fhir/sid/icd-10';
const String _kClinicalFactSystem = 'urn:wumi:clinical-fact';
const String _kBloodGroupCode = 'blood-group';
const String _kBloodGroupDisplay = 'Blood group (ABO/Rh)';

/// The **add / edit fact** sheet (UI-SPEC §6) — Treatment **A · Calm Clinical**
/// (flat, legible form). For an allergy/condition it presents a coded-catalog
/// SEARCH field (never a raw code text field) with an "other / not listed"
/// free-note fallback; for blood group it captures the ABO/Rh value as the note
/// against the fixed `urn:wumi:clinical-fact/blood-group` code. All facts are
/// written as asserter='patient' (the server hard-codes that — PAT-05).
class AddFactSheet extends ConsumerStatefulWidget {
  const AddFactSheet._({required this.mode, this.editFact});

  final AddFactMode mode;

  /// When non-null, the sheet is in EDIT mode for an existing self-added fact.
  final AssertedFact? editFact;

  /// Opens the add sheet for [mode].
  static Future<void> show(BuildContext context, AddFactMode mode) {
    return _open(context, AddFactSheet._(mode: mode));
  }

  /// Opens the sheet in EDIT mode for an existing self-added [fact].
  static Future<void> showEdit(BuildContext context, AssertedFact fact) {
    final mode = fact.kind == AssertedFactKind.allergy
        ? AddFactMode.allergy
        // A blood-group condition edits as blood-group; any other condition as a
        // condition (the code is fixed on edit, only status/note change).
        : (fact.codeCode == _kBloodGroupCode
            ? AddFactMode.bloodGroup
            : AddFactMode.condition);
    return _open(context, AddFactSheet._(mode: mode, editFact: fact));
  }

  static Future<void> _open(BuildContext context, Widget sheet) {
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
      builder: (_) => Padding(
        // Lift the sheet above the keyboard while the search / note field is focused.
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: sheet,
      ),
    );
  }

  @override
  ConsumerState<AddFactSheet> createState() => _AddFactSheetState();
}

class _AddFactSheetState extends ConsumerState<AddFactSheet> {
  final _searchController = TextEditingController();
  final _noteController = TextEditingController();
  Timer? _debounce;
  int _searchSeq = 0;

  List<CodedItem> _results = const [];
  bool _searching = false;
  bool _showFreeNote = false;
  CodedItem? _picked;
  ClinicalStatus _clinicalStatus = ClinicalStatus.active;
  bool _submitting = false;
  String? _validationError;

  /// The server's REFUSAL of a save, said IN the sheet (the DF-137 pattern).
  ///
  /// A failed save deliberately leaves this sheet OPEN so the user can retry —
  /// which is exactly why the message may not be a SnackBar: it renders into the
  /// Scaffold BENEATH the modal and the user sees nothing at all. The screen's
  /// own `InlineBanner` fallback (`medical_info_screen.dart`) is behind the sheet
  /// for the same reason. The shared banner rather than a bare Text: its contrast
  /// is already measured AA in both modes across all three themes and it is a
  /// liveRegion, so the refusal is ANNOUNCED as well as shown.
  String? _refusal;

  bool get _isEdit => widget.editFact != null;
  bool get _isBloodGroup => widget.mode == AddFactMode.bloodGroup;

  @override
  void initState() {
    super.initState();
    final edit = widget.editFact;
    if (edit != null) {
      _clinicalStatus = edit.clinicalStatus ?? ClinicalStatus.active;
      _noteController.text = edit.note ?? '';
      // The code is fixed on edit; pre-pick it so the header shows the display.
      if (edit.codeCode != null && edit.codeCode!.isNotEmpty) {
        _picked = CodedItem(
          system: edit.codeSystem ?? '',
          code: edit.codeCode!,
          display: edit.codeDisplay,
        );
      } else {
        // A free-note fact edits as a free note.
        _showFreeNote = true;
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String get _searchSystem => switch (widget.mode) {
        AddFactMode.allergy => _kAllergenSystem,
        AddFactMode.condition => _kIcd10System,
        AddFactMode.bloodGroup => _kClinicalFactSystem,
      };

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    final l10n = AppLocalizations.of(context)!;
    if (query.trim().length < kCodedSearchMinChars) {
      _searchSeq++; // invalidate any in-flight search
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    final seq = ++_searchSeq;
    setState(() => _searching = true);
    try {
      final results = await ref.read(codedCatalogRepositoryProvider).searchCodes(
            system: _searchSystem,
            query: query,
            errorMessage: l10n.medicalInfoLoadError,
          );
      // A slow earlier response must not overwrite the newest matches (as in lab_result_entry_screen).
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } on CodedCatalogException {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = const [];
        _searching = false;
      });
    }
  }

  void _pick(CodedItem item) {
    _debounce?.cancel();
    _searchSeq++; // a search still in flight must not reopen the list
    FocusScope.of(context).unfocus();
    setState(() {
      _picked = item;
      _showFreeNote = false;
      _results = const [];
      _searchController.text = item.display;
      _validationError = null;
    });
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final note = _noteController.text.trim();

    // Determine the coded fields + note per mode.
    String? codeSystem;
    String? codeCode;
    String? codeDisplay;
    String? factNote = note.isEmpty ? null : note;

    if (_isBloodGroup) {
      // Blood group = the fixed urn:wumi:clinical-fact/blood-group code; the
      // ABO/Rh value is carried in the note (…0049 model). The value is required.
      if (note.isEmpty) {
        setState(() => _validationError = l10n.medicalInfoValidationEmpty);
        return;
      }
      codeSystem = _kClinicalFactSystem;
      codeCode = _kBloodGroupCode;
      codeDisplay = _kBloodGroupDisplay;
    } else if (_picked != null && !_picked!.isFreeNote) {
      codeSystem = _picked!.system;
      codeCode = _picked!.code;
      codeDisplay = _picked!.display;
    } else {
      // The "other / not listed" free-note path — a note is mandatory (no code).
      if (factNote == null) {
        setState(() => _validationError = l10n.medicalInfoValidationEmpty);
        return;
      }
    }

    final kind = widget.mode == AddFactMode.allergy
        ? AssertedFactKind.allergy
        : AssertedFactKind.condition;

    setState(() {
      _submitting = true;
      _validationError = null;
      // Any previous refusal belongs to the previous attempt — cleared with the
      // same setState that starts this one, so a stale banner can never sit above
      // a spinner describing a request that is no longer running.
      _refusal = null;
    });

    final notifier = ref.read(medicalInfoProvider.notifier);
    if (_isEdit) {
      await notifier.updateFact(
        kind: widget.editFact!.kind,
        id: widget.editFact!.id,
        clinicalStatus: _clinicalStatus,
        note: factNote,
        errorMessage: l10n.medicalInfoSaveError,
      );
    } else {
      await notifier.addFact(
        kind: kind,
        codeSystem: codeSystem,
        codeCode: codeCode,
        codeDisplay: codeDisplay,
        clinicalStatus: _clinicalStatus,
        note: factNote,
        errorMessage: l10n.medicalInfoSaveError,
      );
    }

    if (!mounted) return;
    setState(() => _submitting = false);

    // Surface the outcome from the notifier state (error vs saved) then close.
    final state = ref.read(medicalInfoProvider).value;
    final messenger = ScaffoldMessenger.of(context);
    if (state?.actionError != null) {
      // The sheet STAYS OPEN so the user can retry, so the refusal is said in
      // the sheet, directly above the button that caused it (DF-137). A SnackBar
      // here drew into the Scaffold under the modal and showed the user nothing.
      _refuse(state!.actionError!);
      return;
    }
    if (!(state?.queuedOffline ?? false)) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.medicalInfoSaved)));
    }
    Navigator.of(context).pop();
  }

  /// DF-137. End a failed save: stop the spinner and say why, IN the sheet.
  ///
  /// Every caller is a path that leaves the sheet standing, which is exactly why
  /// a SnackBar was the wrong surface. The success path still uses one,
  /// correctly: by then the sheet has been popped and it is visible.
  void _refuse(String message) => setState(() {
    _submitting = false;
    _refusal = message;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_title(l10n), style: Theme.of(context).textTheme.titleLarge),
              SizedBox(height: dimens.lg),

              if (_isBloodGroup)
                _buildBloodGroupField(l10n, dimens)
              else
                _buildCodedSearch(l10n, dimens),

              SizedBox(height: dimens.lg),

              // Clinical-status selector.
              Text(
                l10n.medicalInfoClinicalStatusLabel,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.sm),
              SegmentedButton<ClinicalStatus>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: ClinicalStatus.active,
                    label: Text(l10n.medicalInfoStatusActive),
                  ),
                  ButtonSegment(
                    value: ClinicalStatus.inactive,
                    label: Text(l10n.medicalInfoStatusInactive),
                  ),
                  ButtonSegment(
                    value: ClinicalStatus.resolved,
                    label: Text(l10n.medicalInfoStatusResolved),
                  ),
                ],
                selected: {_clinicalStatus},
                onSelectionChanged: (s) =>
                    setState(() => _clinicalStatus = s.first),
              ),

              if (_validationError != null) ...[
                SizedBox(height: dimens.md),
                Text(
                  _validationError!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.wumiColors.labCritical,
                      ),
                ),
              ],

              // DF-137. The refusal is said HERE, directly above the button that
              // caused it, because this sheet stays open on a failed save and a
              // SnackBar goes behind it.
              if (_refusal != null) ...[
                SizedBox(height: dimens.md),
                InlineBanner(message: _refusal!, isError: true),
              ],

              SizedBox(height: dimens.xl),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Text(l10n.medicalInfoCancelCta),
                    ),
                  ),
                  SizedBox(width: dimens.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.medicalInfoSaveCta),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _title(AppLocalizations l10n) {
    if (_isEdit) return l10n.medicalInfoEditFactTitle;
    return switch (widget.mode) {
      AddFactMode.allergy => l10n.medicalInfoAddAllergyTitle,
      AddFactMode.condition => l10n.medicalInfoAddConditionTitle,
      AddFactMode.bloodGroup => l10n.medicalInfoSetBloodGroupTitle,
    };
  }

  Widget _buildBloodGroupField(AppLocalizations l10n, dynamic dimens) {
    return TextField(
      controller: _noteController,
      decoration: InputDecoration(
        labelText: l10n.medicalInfoBloodGroupLabel,
        hintText: l10n.medicalInfoBloodGroupHint,
        border: const OutlineInputBorder(),
      ),
      textCapitalization: TextCapitalization.characters,
    );
  }

  Widget _buildCodedSearch(AppLocalizations l10n, dynamic dimens) {
    final colors = context.wumiColors;
    final hint = widget.mode == AddFactMode.allergy
        ? l10n.medicalInfoSearchAllergyHint
        : l10n.medicalInfoSearchConditionHint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // On edit the code is fixed — show it read-only rather than re-searching.
        if (_isEdit && _picked != null) ...[
          Text(
            l10n.medicalInfoSelectedLabel,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.textSecondary,
                ),
          ),
          SizedBox(height: dimens.xs),
          _PickedChip(display: _picked!.display),
        ] else ...[
          Text(
            l10n.medicalInfoSearchLabel,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              labelText: hint,
              prefixIcon: const Icon(Symbols.search),
              border: const OutlineInputBorder(),
            ),
            onChanged: _onQueryChanged,
          ),
          if (_searching)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.sm),
              child: const LinearProgressIndicator(minHeight: 2),
            ),
          if (_picked != null && !_picked!.isFreeNote) ...[
            SizedBox(height: dimens.sm),
            _PickedChip(display: _picked!.display),
          ],
          for (final item in _results)
            ListTile(
              dense: true,
              leading: Icon(Symbols.check_circle_outline,
                  size: 20, color: colors.textSecondary),
              title: Text(item.display),
              onTap: () => _pick(item),
            ),
          if (!_searching &&
              _results.isEmpty &&
              _searchController.text.trim().length >= kCodedSearchMinChars &&
              _picked == null)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.sm),
              child: Text(
                l10n.medicalInfoSearchNoResults,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
            ),
          SizedBox(height: dimens.sm),
          // The "other / not listed" free-note affordance (UI-SPEC §6).
          TextButton.icon(
            icon: Icon(
              _showFreeNote ? Symbols.expand_less : Symbols.edit_note,
              size: 18,
            ),
            label: Text(l10n.medicalInfoOtherNotListed),
            onPressed: () => setState(() {
              _showFreeNote = !_showFreeNote;
              if (_showFreeNote) _picked = null;
            }),
          ),
        ],

        // The free-note field (the other/not-listed path, OR an optional note
        // alongside a coded pick).
        if (_showFreeNote || _picked != null || _isEdit) ...[
          SizedBox(height: dimens.sm),
          TextField(
            controller: _noteController,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: (_showFreeNote && _picked == null)
                  ? l10n.medicalInfoFreeNoteLabel
                  : l10n.medicalInfoNoteOptionalLabel,
              hintText: (_showFreeNote && _picked == null)
                  ? l10n.medicalInfoFreeNoteHint
                  : null,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ],
    );
  }
}

/// A read-only chip showing the currently-picked catalog item.
class _PickedChip extends StatelessWidget {
  const _PickedChip({required this.display});

  final String display;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.check_circle, size: 18, color: colors.primary),
          SizedBox(width: dimens.sm),
          Flexible(
            child: Text(
              display,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
