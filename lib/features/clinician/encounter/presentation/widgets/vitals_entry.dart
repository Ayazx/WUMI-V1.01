import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../domain/encounter_draft.dart';
import '../../domain/standard_vitals.dart';

/// The Vitals section body (D4-17, approved composition ⑥): the standard vital
/// set as numeric fields (2-col grid) with add/remove; an entered value that
/// falls outside its `reference_ranges` band surfaces the D3-33 out-of-range chip
/// (color + icon + text). BMI is auto-computed from weight + height (read-only).
class VitalsEntry extends StatefulWidget {
  const VitalsEntry({
    super.key,
    required this.vitals,
    required this.onChanged,
    required this.onRemove,
    required this.onAdd,
    this.enabled = true,
  });

  final List<VitalEntry> vitals;
  final void Function(String loincCode, double? value) onChanged;
  final ValueChanged<String> onRemove;
  final ValueChanged<VitalEntry> onAdd;
  final bool enabled;

  @override
  State<VitalsEntry> createState() => _VitalsEntryState();
}

class _VitalsEntryState extends State<VitalsEntry> {
  final Map<String, TextEditingController> _controllers = {};

  TextEditingController _controllerFor(VitalEntry v) {
    return _controllers.putIfAbsent(
      v.loincCode,
      () => TextEditingController(text: v.value == null ? '' : _fmt(v.value!)),
    );
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickToAdd() async {
    final present = widget.vitals.map((v) => v.loincCode).toSet();
    final available = kStandardVitals
        .where((v) => !present.contains(v.loincCode))
        .toList();
    if (available.isEmpty) return;
    final picked = await showModalBottomSheet<VitalEntry>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final v in available)
              ListTile(
                leading: const Icon(Symbols.add),
                title: Text('${v.label} (${v.unit})'),
                onTap: () => Navigator.of(ctx).pop(v),
              ),
          ],
        ),
      ),
    );
    if (picked != null) widget.onAdd(picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - dimens.sm) / 2;
            return Wrap(
              spacing: dimens.sm,
              runSpacing: dimens.sm,
              children: [
                for (final v in widget.vitals)
                  SizedBox(
                    width: itemWidth,
                    child: _VitalField(
                      vital: v,
                      controller: v.loincCode == StandardVitalCodes.bmi
                          ? null
                          : _controllerFor(v),
                      enabled: widget.enabled,
                      onChanged: (raw) =>
                          widget.onChanged(v.loincCode, double.tryParse(raw)),
                      onRemove: () {
                        _controllers.remove(v.loincCode)?.dispose();
                        widget.onRemove(v.loincCode);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
        if (widget.enabled) ...[
          SizedBox(height: dimens.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _pickToAdd,
              icon: Icon(Symbols.add, size: 18, color: colors.primary),
              label: Text(l10n.encounterVitalsAdd),
            ),
          ),
        ],
      ],
    );
  }
}

class _VitalField extends StatelessWidget {
  const _VitalField({
    required this.vital,
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.onRemove,
  });

  final VitalEntry vital;

  /// Null for the auto-computed BMI field (rendered read-only).
  final TextEditingController? controller;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final isBmi = controller == null;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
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
                  '${vital.label} (${vital.unit})',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ),
              // An IconButton, not a bare InkWell around a 14dp glyph: `Icon`
              // builds a SizedBox of exactly `size`, so the old InkWell's hit
              // region was 14x14dp against the QUAL-01 / ENGINEERING.md §6 48dp floor
              // — and its neighbour in the grid is a large TextField, so a
              // near-miss landed in the adjacent cell. `constraints` restates the
              // 48dp box explicitly (the same shape `manage_availability_screen`
              // uses); the GLYPH stays small, only the target grows.
              if (enabled)
                IconButton(
                  onPressed: onRemove,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(
                    Symbols.close,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
          if (isBmi)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.xs),
              child: Text(
                vital.value == null ? '—' : VitalsEntryFmt.fmt(vital.value!),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            )
          else
            TextField(
              controller: controller,
              enabled: enabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              style: Theme.of(context).textTheme.titleMedium,
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '—',
              ),
              onChanged: onChanged,
            ),
          // The shared [StatusPill], not a hand-rolled `Row(mainAxisSize: .min)`
          // with an unwrapped Text. That shape takes its NATURAL width, and this
          // cell is hard-bounded at 144dp on a 360dp phone ((328 - 8) / 2, less
          // the cell's own `sm` padding), so at Android's 200% text scale — which
          // WCAG 1.4.4 requires us to survive — the label overflowed the cell.
          // StatusPill carries the Flexible + ellipsis AND the mode-adaptive
          // tint, so the flag now matches every other clinical-status surface.
          if (vital.isOutOfRange)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.xs),
              child: StatusPill(
                label: l10n.encounterVitalOutOfRange,
                fg: colors.labAbnormal,
                lightTint: colors.labAbnormalBg,
                icon: Symbols.priority_high,
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared value formatter (whole numbers without a trailing `.0`).
abstract final class VitalsEntryFmt {
  static String fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
}
