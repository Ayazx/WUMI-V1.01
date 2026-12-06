import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../reference_data/data/coded_catalog_repository.dart';
import '../../../../reference_data/domain/coded_item.dart';
import '../../data/encounter_repository.dart';
import '../../domain/encounter_draft.dart';
import '../../providers/encounter_provider.dart';

/// The Diagnoses section body (D4-16, approved composition ⑥): an ICD-10
/// coded-search field (reusing [CodedCatalogRepository], NOT a re-implemented
/// search) + removable code chips, with an "add as free text" fallback for an
/// uncatalogued diagnosis. Tokens-only; directional; read-only when finalized.
class DiagnosisPicker extends ConsumerStatefulWidget {
  const DiagnosisPicker({
    super.key,
    required this.diagnoses,
    required this.onAdd,
    required this.onRemove,
    this.enabled = true,
  });

  final List<EncounterDiagnosis> diagnoses;
  final ValueChanged<EncounterDiagnosis> onAdd;
  final ValueChanged<int> onRemove;
  final bool enabled;

  @override
  ConsumerState<DiagnosisPicker> createState() => _DiagnosisPickerState();
}

class _DiagnosisPickerState extends ConsumerState<DiagnosisPicker> {
  final _controller = TextEditingController();
  List<CodedItem> _results = const [];
  bool _searching = false;
  int _searchVersion = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final l10n = AppLocalizations.of(context)!;
    final version = ++_searchVersion;
    if (query.trim().length < kCodedSearchMinChars) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _results = const [];
    });
    try {
      final results = await ref
          .read(codedCatalogRepositoryProvider)
          .searchCodes(
            system: EncounterRepository.icd10System,
            query: query,
            errorMessage: l10n.encounterDiagnosisSearchError,
          );
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } on CodedCatalogException {
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _results = const [];
        _searching = false;
      });
    }
  }

  Future<void> _addCoded(CodedItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Record diagnostic certainty'),
        content: Text('${item.code} · ${item.display}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Record as provisional'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Record as established'),
          ),
        ],
      ),
    );
    if (!mounted || !widget.enabled || confirmed == null) return;
    if (confirmed) {
      widget.onAdd(
        EncounterDiagnosis(
          codeSystem: item.system,
          codeCode: item.code,
          display: item.display,
        ),
      );
    } else {
      // The legacy coded-diagnosis RPC always promotes a coded entry to an
      // established problem. Preserve provisional wording without that promotion.
      final text = 'Provisional diagnosis: ${item.display}';
      widget.onAdd(EncounterDiagnosis(display: text, note: text));
    }
    _clear();
  }

  void _addFreeText() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onAdd(EncounterDiagnosis(display: text, note: text));
    _clear();
  }

  void _clear() {
    ++_searchVersion;
    _controller.clear();
    setState(() {
      _results = const [];
      _searching = false;
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.enabled) ...[
          TextField(
            controller: _controller,
            onChanged: _search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Symbols.search),
              hintText: l10n.encounterDiagnosisSearchHint,
            ),
          ),
          if (_searching)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.sm),
              child: LinearProgressIndicator(color: colors.primary),
            ),
          if (_results.isNotEmpty)
            Container(
              margin: EdgeInsetsDirectional.only(top: dimens.xs),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
              child: Column(
                children: [
                  for (final item in _results)
                    ListTile(
                      dense: true,
                      title: Text(
                        '${item.code} · ${item.display}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      onTap: () => _addCoded(item),
                    ),
                ],
              ),
            ),
          if (_controller.text.trim().length >= kCodedSearchMinChars &&
              !_searching)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _addFreeText,
                icon: const Icon(Symbols.edit_note, size: 18),
                label: Text(
                  l10n.encounterDiagnosisFreeText(_controller.text.trim()),
                ),
              ),
            ),
          SizedBox(height: dimens.sm),
        ],
        if (widget.diagnoses.isEmpty)
          Text(
            l10n.encounterDiagnosisEmpty,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          )
        else
          Wrap(
            // Each chip's remove control now carries a full 48dp tap target
            // (QUAL-01), so neighbouring hit regions sit flush against the chip
            // edges — the gaps are widened in BOTH axes so adjacent targets do
            // not touch and a near-miss cannot land on the wrong diagnosis.
            spacing: dimens.md,
            runSpacing: dimens.sm,
            children: [
              for (var i = 0; i < widget.diagnoses.length; i++)
                _DxChip(
                  diagnosis: widget.diagnoses[i],
                  onRemove: widget.enabled ? () => widget.onRemove(i) : null,
                ),
            ],
          ),
      ],
    );
  }
}

class _DxChip extends StatelessWidget {
  const _DxChip({required this.diagnosis, required this.onRemove});

  final EncounterDiagnosis diagnosis;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final label = diagnosis.isCoded
        ? '${diagnosis.codeCode} · ${diagnosis.display}'
        : diagnosis.display;
    final removable = onRemove != null;

    return Container(
      // The remove control is a 48dp target that supplies its own inset, so the
      // chip only pads itself on the sides/ends the control does not occupy.
      padding: EdgeInsetsDirectional.only(
        start: dimens.sm,
        end: removable ? 0 : dimens.sm,
        top: removable ? 0 : dimens.xs,
        bottom: removable ? 0 : dimens.xs,
      ),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (removable)
            // QUAL-01 48dp floor. This was a bare 16dp Icon inside an InkWell,
            // which inherits exactly the icon's 16x16 hit region — a quarter of
            // the minimum target, on the control that deletes a coded ICD-10
            // diagnosis. The glyph stays 16dp; only the target grows.
            IconButton(
              onPressed: onRemove,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Symbols.close, size: 16, color: colors.primary),
            ),
        ],
      ),
    );
  }
}
