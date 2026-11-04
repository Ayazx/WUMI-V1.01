import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../../../reference_data/data/coded_catalog_repository.dart';
import '../../../../reference_data/domain/coded_item.dart';
import '../../data/order_repository.dart';
import '../../domain/service_order.dart';
import '../../providers/order_provider.dart';

/// The order test picker (composition ⑦) — a curated LOINC coded-search field
/// (reusing [CodedCatalogRepository], NOT a re-implemented search) whose results
/// are ADDED to a persistent, always-visible "Selected (n)" list; each selected
/// test/panel is removable; a free-text fallback covers an uncatalogued assay.
/// Tokens-only; directional. This is the multi-select heart of the approved
/// composition (search → Selected box → suggestions).
class TestPicker extends ConsumerStatefulWidget {
  const TestPicker({
    super.key,
    required this.selected,
    required this.onAdd,
    required this.onRemove,
  });

  final List<SelectedTest> selected;
  final ValueChanged<SelectedTest> onAdd;
  final ValueChanged<SelectedTest> onRemove;

  @override
  ConsumerState<TestPicker> createState() => _TestPickerState();
}

class _TestPickerState extends ConsumerState<TestPicker> {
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
    try {
      final results = await ref.read(codedCatalogRepositoryProvider).searchCodes(
            system: OrderRepository.loincSystem,
            query: query,
            errorMessage: l10n.orderSearchError,
          );
      if (!mounted) return;
      setState(() {
        _results = results;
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
    widget.onAdd(SelectedTest(
      codeSystem: item.system,
      codeCode: item.code,
      display: item.display,
    ));
  }

  void _addFreeText() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onAdd(SelectedTest(display: text));
    _clear();
  }

  void _clear() {
    _controller.clear();
    setState(() => _results = const []);
    FocusScope.of(context).unfocus();
  }

  bool _isSelected(CodedItem item) =>
      widget.selected.any((t) => t.key == '${item.system}|${item.code}');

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
            hintText: l10n.orderSearchHint,
          ),
        ),
        // The persistent "Selected (n)" list — stays visible while searching for more.
        if (widget.selected.isNotEmpty) ...[
          SizedBox(height: dimens.sm),
          Container(
            padding: EdgeInsetsDirectional.all(dimens.sm),
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusMd),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.orderSelectedCount(widget.selected.length),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                SizedBox(height: dimens.xs),
                for (final test in widget.selected)
                  _SelectedRow(
                    test: test,
                    onRemove: () => widget.onRemove(test),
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
                    title: Text('${item.code} · ${item.display}',
                        style: Theme.of(context).textTheme.bodyMedium),
                    trailing: Icon(
                      _isSelected(item) ? Symbols.check : Symbols.add,
                      size: 20,
                      color: _isSelected(item)
                          ? colors.labNormal
                          : colors.primary,
                    ),
                    onTap: _isSelected(item) ? null : () => _addCoded(item),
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
              label: Text(l10n.orderFreeTextAdd(_controller.text.trim())),
            ),
          ),
        if (widget.selected.isEmpty && _results.isEmpty && !_searching)
          Padding(
            padding: EdgeInsetsDirectional.only(top: dimens.sm),
            child: Text(
              l10n.orderTestsEmptyHint,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
      ],
    );
  }
}

/// One removable row in the persistent "Selected (n)" list — a ✓ + the test name
/// (+ a "panel" tag when the display names a panel) + an ✕ remove affordance.
class _SelectedRow extends StatelessWidget {
  const _SelectedRow({required this.test, required this.onRemove});

  final SelectedTest test;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      margin: EdgeInsetsDirectional.only(bottom: dimens.xs),
      padding: EdgeInsetsDirectional.only(
          start: dimens.sm, end: dimens.xs, top: dimens.xs, bottom: dimens.xs),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        children: [
          Icon(Symbols.check, size: 16, color: colors.labNormal),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(test.display,
                style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (test.isPanel) ...[
            SizedBox(width: dimens.xs),
            Container(
              padding: EdgeInsetsDirectional.symmetric(
                  horizontal: dimens.xs, vertical: dimens.xs / 2),
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Text(l10n.orderPanelTag,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: colors.primary)),
            ),
          ],
          // Deliberately NOT `visualDensity: VisualDensity.compact`: compact
          // applies a (-8, -8) density adjustment to the padded tap target, so
          // the button's hit area shrinks from 48x48 to 40x40 — under the
          // QUAL-01 floor. This ✕ is the only tap target in the row and the
          // rows are stacked just `dimens.xs` apart, so a 40dp target makes
          // removing the WRONG test plausible. The glyph stays 18dp; only the
          // hit area grows.
          IconButton(
            icon: Icon(Symbols.close, size: 18, color: colors.textSecondary),
            tooltip: l10n.orderRemoveTest,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
