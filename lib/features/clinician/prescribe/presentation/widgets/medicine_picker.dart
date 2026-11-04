import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../reference_data/data/coded_catalog_repository.dart';
import '../../../../reference_data/domain/coded_item.dart';
import '../../data/prescribe_repository.dart';
import '../../domain/prescription_draft.dart';
import '../../providers/prescribe_provider.dart';

/// The medicine picker (composition ⑧) — a coded search over BOTH the RxNorm
/// generic layer AND the curated local `urn:wumi:formulary` (reusing
/// [CodedCatalogRepository], NOT a re-implemented search), plus a free-text
/// fallback for the uncatalogued long tail (DF-50 — no fabricated brands). Picking
/// a result sets the single [selected] medication; the selected row tints
/// `labCritical` when [isMatched] (an allergy match) else neutral. Tokens-only.
class MedicinePicker extends ConsumerStatefulWidget {
  const MedicinePicker({
    super.key,
    required this.selected,
    required this.isMatched,
    required this.onSelect,
    required this.onClear,
  });

  final SelectedMedication? selected;
  final bool isMatched;
  final ValueChanged<SelectedMedication> onSelect;
  final VoidCallback onClear;

  @override
  ConsumerState<MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends ConsumerState<MedicinePicker> {
  final _controller = TextEditingController();
  List<CodedItem> _results = const [];
  bool _searching = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final l10n = AppLocalizations.of(context)!;
    if (query.trim().length < kCodedSearchMinChars) {
      setState(() => _results = const []);
      return;
    }
    setState(() => _searching = true);
    final repo = ref.read(codedCatalogRepositoryProvider);
    try {
      // Search BOTH systems (RxNorm generic + local formulary) and merge — a doctor
      // finds a generic OR a seeded common formulary item in one field.
      final both = await Future.wait([
        repo.searchCodes(
          system: PrescribeRepository.rxnormSystem,
          query: query,
          errorMessage: l10n.prescribeSearchError,
        ),
        repo.searchCodes(
          system: PrescribeRepository.formularySystem,
          query: query,
          errorMessage: l10n.prescribeSearchError,
        ),
      ]);
      if (!mounted) return;
      final merged = <String, CodedItem>{};
      for (final item in [...both[0], ...both[1]]) {
        merged['${item.system}|${item.code}'] = item;
      }
      setState(() {
        _results = merged.values.toList(growable: false);
        _searching = false;
      });
    } on CodedCatalogException {
      if (!mounted) return;
      setState(() {
        _results = const [];
        _searching = false;
      });
    }
  }

  void _addCoded(CodedItem item) {
    widget.onSelect(
      SelectedMedication(
        codeSystem: item.system,
        codeCode: item.code,
        display: item.display,
      ),
    );
    _clear();
  }

  void _addFreeText() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSelect(SelectedMedication(display: text));
    _clear();
  }

  void _clear() {
    _controller.clear();
    setState(() => _results = const []);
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
        TextField(
          controller: _controller,
          onChanged: _search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Symbols.search),
            hintText: l10n.prescribeSearchHint,
          ),
        ),
        // The single selected medication (removable). Tinted critical on a match.
        if (widget.selected != null) ...[
          SizedBox(height: dimens.sm),
          Container(
            padding: EdgeInsetsDirectional.only(
              start: dimens.md,
              end: dimens.xs,
              top: dimens.xs,
              bottom: dimens.xs,
            ),
            decoration: BoxDecoration(
              color: widget.isMatched
                  ? statusTintBg(
                      context,
                      fg: colors.labCritical,
                      lightTint: colors.labCriticalBg,
                    )
                  : colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusMd),
            ),
            child: Row(
              children: [
                Icon(
                  Symbols.medication,
                  size: 18,
                  color: widget.isMatched ? colors.labCritical : colors.primary,
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Text(
                    widget.selected!.display,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: widget.isMatched ? colors.labCritical : null,
                    ),
                  ),
                ),
                // Deliberately NOT `visualDensity: VisualDensity.compact`:
                // compact applies a (-8, -8) density adjustment to the padded
                // tap target, shrinking the hit area from 48x48 to 40x40 —
                // under the QUAL-01 floor. The glyph stays 18dp; only the hit
                // area grows.
                IconButton(
                  icon: Icon(
                    Symbols.close,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  tooltip: l10n.prescribeRemoveMedicine,
                  onPressed: widget.onClear,
                ),
              ],
            ),
          ),
        ],
        if (_searching)
          Padding(
            padding: EdgeInsetsDirectional.only(top: dimens.sm),
            child: LinearProgressIndicator(color: colors.primary),
          ),
        if (_results.isNotEmpty)
          Container(
            margin: EdgeInsetsDirectional.only(top: dimens.sm),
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
                      item.display,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    subtitle: Text(
                      _systemLabel(l10n, item.system),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    trailing: Icon(
                      Symbols.add,
                      size: 20,
                      color: colors.primary,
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
              label: Text(l10n.prescribeFreeTextAdd(_controller.text.trim())),
            ),
          ),
      ],
    );
  }

  String _systemLabel(AppLocalizations l10n, String system) =>
      system == PrescribeRepository.formularySystem
      ? l10n.prescribeSourceFormulary
      : l10n.prescribeSourceGeneric;
}
