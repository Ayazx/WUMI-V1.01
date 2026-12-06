import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../reference_data/data/coded_catalog_repository.dart';
import '../../../../reference_data/domain/coded_item.dart';
import '../../data/prescribe_repository.dart';
import '../../domain/market_medication.dart';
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
    required this.encounterId,
    required this.selected,
    required this.selectedMarket,
    required this.onSelectMarket,
    required this.isMatched,
    required this.onSelect,
    required this.onClear,
  });

  final String encounterId;
  final SelectedMedication? selected;
  final MarketMedication? selectedMarket;
  final ValueChanged<MarketMedication> onSelectMarket;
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
  MarketMedicationSearch? _market;
  Timer? _debounce;
  int _generation = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _queryChanged(String value) {
    final query = value.trim();
    final generation = ++_generation;
    _debounce?.cancel();
    if (widget.selectedMarket != null) widget.onClear();
    setState(() {
      _results = const [];
      _market = null;
      _searching = query.length >= 2;
    });
    if (!_searching) return;
    _debounce = Timer(
      const Duration(milliseconds: 250),
      () => _search(query, generation),
    );
  }

  Future<void> _search(String query, int generation) async {
    final l10n = AppLocalizations.of(context)!;
    final catalog = ref.read(codedCatalogRepositoryProvider);
    final market = ref
        .read(prescribeRepositoryProvider)
        .searchMarketMedications(widget.encounterId, query)
        .then<MarketMedicationSearch?>((value) => value, onError: (_) => null);
    List<CodedItem> generic = const [];
    if (query.length >= kCodedSearchMinChars) {
      try {
        final sources = await Future.wait([
          catalog.searchCodes(
            system: PrescribeRepository.rxnormSystem,
            query: query,
            errorMessage: l10n.prescribeSearchError,
          ),
          catalog.searchCodes(
            system: PrescribeRepository.formularySystem,
            query: query,
            errorMessage: l10n.prescribeSearchError,
          ),
        ]);
        generic = [
          ...{
            for (final item in [...sources[0], ...sources[1]])
              '${item.system}|${item.code}': item,
          }.values,
        ];
      } on CodedCatalogException {
        // A generic search failure does not hide a verified market result.
      }
    }
    final marketResult = await market;
    if (!mounted || generation != _generation) return;
    setState(() {
      _results = generic;
      _market = marketResult;
      _searching = false;
    });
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
    ++_generation;
    _debounce?.cancel();
    _controller.clear();
    setState(() {
      _results = const [];
      _market = null;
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
        TextField(
          controller: _controller,
          onChanged: _queryChanged,
          maxLength: 80,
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
        if (_controller.text.trim().length >= 2 && !_searching)
          Padding(
            padding: EdgeInsetsDirectional.only(top: dimens.sm),
            child: Text(
              _market?.available == true
                  ? l10n.prescribeMarketSource(
                      _market!.countryCode ?? '',
                      _market!.authority ?? '',
                    )
                  : l10n.prescribeMarketUnavailable,
            ),
          ),
        if (_market != null)
          for (final product in _market!.products)
            ListTile(
              title: Text(product.display),
              subtitle: Text(
                l10n.prescribeMarketProductDetail(
                  product.registrationId,
                  product.sourceVersion,
                ),
              ),
              onTap: () {
                widget.onSelectMarket(product);
                _clear();
              },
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
