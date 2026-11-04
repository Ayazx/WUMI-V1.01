import '../../../core/l10n/app_date_format.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/clinical_form_scaffold.dart';
import '../../../core/widgets/icon_meta_pair.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../medical_info/providers/medical_info_provider.dart'
    show codedCatalogRepositoryProvider;
import '../../reference_data/data/coded_catalog_repository.dart';
import '../../reference_data/domain/coded_item.dart';
import '../../shell/widgets/shell_widgets.dart' show shellReduceMotion;
import '../data/lab_result_repository.dart';
import '../domain/lab_result_draft.dart';
import '../providers/lab_result_provider.dart';

/// The lab **result-entry grid** (LAB-03; UI-SPEC Locked Composition ③, Treatment
/// **A · Calm Clinical** — flat, the floor for typed-into surfaces). Built on the
/// shared [ClinicalFormScaffold]: an order+demographics header → the dense analyte
/// grid (each COLLAPSED row shows value · unit · reference range · auto-flag chip;
/// TAP-TO-EXPAND reveals the value-type, unit/range/interpretation overrides + a
/// per-analyte note) → specimen → multi-file attach/soft-remove → a sticky
/// **Publish results (🔒 re-auth)** + **Save draft & close**.
///
/// The value input renders per `value_type` (numeric / coded-dropdown-from-
/// analyte_value_sets, C15 / text / boolean / integer, D5-07). Auto-flag chips read
/// `context.wumiColors.labNormal/labAbnormal/labCritical/pending` (§2.6) via the
/// canonical C11 marker; numeric values render verbatim. Every write routes through
/// the keepAlive [labResultRepositoryProvider] (sheets capture handles before awaits;
/// DF-56). Publish captures the account password → server-verified `publish_report`
/// (C10/AUTH-07). Tokens-only; light + dark AA; the expand honours reduced-motion.
class LabResultEntryScreen extends ConsumerStatefulWidget {
  const LabResultEntryScreen({super.key, required this.orderId});

  /// The `service_requests` id (the route `:id`) — the accepted order this report
  /// resolves.
  final String orderId;

  @override
  ConsumerState<LabResultEntryScreen> createState() =>
      _LabResultEntryScreenState();
}

class _LabResultEntryScreenState extends ConsumerState<LabResultEntryScreen> {
  /// The expanded analyte keys (tap-to-expand state — widget-local, not domain).
  final Set<String> _expanded = <String>{};

  /// Lazily-created, reused text controllers keyed `field::analyteKey` (recreating
  /// them on rebuild would reset the cursor). Disposed en masse below.
  final Map<String, TextEditingController> _controllers = {};

  bool _publishing = false;

  TextEditingController _ctl(String id, String initial) =>
      _controllers.putIfAbsent(id, () => TextEditingController(text: initial));

  /// Disposes + drops the per-row text controllers (keys `<prefix>::<rowKey>`) when an
  /// analyte is removed, so a later re-add of the same analyte builds fresh (empty)
  /// controllers instead of reusing the removed row's stale text (I-11). Specimen
  /// controllers (`spec_type`/`spec_note`) never match the `::<rowKey>` suffix.
  void _disposeRowControllers(String rowKey) {
    _controllers.removeWhere((id, controller) {
      if (id.endsWith('::$rowKey')) {
        controller.dispose();
        return true;
      }
      return false;
    });
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  LabResultNotifier get _notifier =>
      ref.read(labResultProvider(widget.orderId).notifier);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(labResultProvider(widget.orderId));

    // Surface a transient autosave failure as a SnackBar (the entered values are kept).
    ref.listen(labResultProvider(widget.orderId), (prev, next) {
      final err = next.value?.saveError;
      if (err != null && err != prev?.value?.saveError) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(_saveErrorMessage(l10n, err))));
        _notifier.clearSaveError();
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.labResultEntryTitle),
        actions: [
          Padding(
            padding: EdgeInsetsDirectional.only(end: context.wumiDimens.md),
            child: Center(
              child: StatusPill(
                label: l10n.labResultDraftChip,
                fg: context.wumiColors.pending,
                lightTint: context.wumiColors.pendingBg,
                icon: Symbols.edit_note,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _ErrorView(
            message: _loadErrorMessage(l10n, e),
            onRetry: _notifier.reload,
          ),
          data: (draft) => _buildForm(context, draft),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context, LabResultDraft draft) {
    final l10n = AppLocalizations.of(context)!;

    return ClinicalFormScaffold(
      submitting: _publishing,
      submitLabel: l10n.labResultPublishCta,
      submitIcon: Symbols.lock,
      onSubmit: () => _publish(context, draft),
      secondary: TextButton.icon(
        onPressed: () async {
          // "Save draft & close" must actually persist the entered values, not just
          // pop (W-5). Flush any typed-but-unblurred / re-edited cell (the C-1 dirty
          // flush) before leaving; the durable server store is what a re-open reads.
          await _notifier.commitPending();
          if (context.mounted) Navigator.of(context).maybePop();
        },
        icon: const Icon(Symbols.save, size: 18),
        label: Text(l10n.labResultSaveClose),
      ),
      header: _DraftHeader(draft: draft),
      sections: [
        // ── Results · N analytes · auto-flagged ──────────────────────────────
        ClinicalFormSection(
          title: l10n.labResultResultsSection(draft.rows.length),
          leadingIcon: Symbols.labs,
          trailing: TextButton.icon(
            onPressed: () => _addAnalyte(context),
            icon: const Icon(Symbols.add, size: 18),
            label: Text(l10n.labResultAddAnalyte),
          ),
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(
                bottom: context.wumiDimens.sm,
              ),
              child: Text(
                l10n.labResultValueCount(draft.valuedCount, draft.rows.length),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.wumiColors.textSecondary,
                ),
              ),
            ),
            for (final row in draft.rows) _analyteCard(context, draft, row),
          ],
        ),
        // ── Specimen (D5-12) ────────────────────────────────────────────────
        ClinicalFormSection(
          title: l10n.labResultSpecimenSection,
          leadingIcon: Symbols.science,
          children: [_specimenBlock(context, draft)],
        ),
        // ── Attach report (D5-21) ───────────────────────────────────────────
        ClinicalFormSection(
          title: l10n.labResultAttachSection,
          leadingIcon: Symbols.attach_file,
          children: [_attachBlock(context, draft)],
        ),
      ],
    );
  }

  // ── Analyte row (collapsed glanceable + tap-to-expand) ──────────────────────
  Widget _analyteCard(
    BuildContext context,
    LabResultDraft draft,
    AnalyteRow row,
  ) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final expanded = _expanded.contains(row.key);
    final reduceMotion = shellReduceMotion(context);

    return Container(
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Collapsed: analyte name + auto-flag chip + expand chevron.
          InkWell(
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            onTap: () => setState(
              () =>
                  expanded ? _expanded.remove(row.key) : _expanded.add(row.key),
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.display,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      SizedBox(width: dimens.sm),
                      _FlagChip(flag: row.flag),
                      SizedBox(width: dimens.xs),
                      Icon(
                        expanded ? Symbols.expand_less : Symbols.expand_more,
                        size: 20,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                  SizedBox(height: dimens.sm),
                  // Value input (per value_type) + unit + reference range.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: _valueInput(context, draft, row)),
                      if (row.valueType == LabValueType.quantity ||
                          row.valueType == LabValueType.integer) ...[
                        SizedBox(width: dimens.sm),
                        Text(
                          row.unit ?? '',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                  if (_rangeLabel(row) != null) ...[
                    SizedBox(height: dimens.xs),
                    Text(
                      _rangeLabel(row)!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // Expanded: type · unit override · range · interpretation override · note.
          AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            alignment: AlignmentDirectional.topStart.resolve(
              Directionality.of(context),
            ),
            child: expanded
                ? _expandedRow(context, draft, row)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _valueInput(
    BuildContext context,
    LabResultDraft draft,
    AnalyteRow row,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    switch (row.valueType) {
      case LabValueType.quantity:
        return TextFormField(
          controller: _ctl(
            'val::${row.key}',
            row.valueQuantity?.toString() ?? '',
          ),
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
          ],
          decoration: InputDecoration(
            isDense: true,
            hintText: l10n.labResultValueHint,
          ),
          validator: (v) => _numericValidator(l10n, v),
          onChanged: (v) =>
              _notifier.updateRow(row.withQuantity(num.tryParse(v.trim()))),
          onEditingComplete: () => _notifier.commitRow(row.key),
        );
      case LabValueType.integer:
        return TextFormField(
          controller: _ctl(
            'val::${row.key}',
            row.valueInteger?.toString() ?? '',
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            isDense: true,
            hintText: l10n.labResultValueHint,
          ),
          onChanged: (v) =>
              _notifier.updateRow(row.withInteger(int.tryParse(v.trim()))),
          onEditingComplete: () => _notifier.commitRow(row.key),
        );
      case LabValueType.string:
        return TextFormField(
          controller: _ctl('val::${row.key}', row.valueString ?? ''),
          decoration: InputDecoration(
            isDense: true,
            hintText: l10n.labResultValueHint,
          ),
          onChanged: (v) => _notifier.updateRow(row.withStringValue(v)),
          onEditingComplete: () => _notifier.commitRow(row.key),
        );
      case LabValueType.boolean:
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(l10n.labResultBoolTrue)),
              ButtonSegment(value: false, label: Text(l10n.labResultBoolFalse)),
            ],
            selected: row.valueBoolean == null ? <bool>{} : {row.valueBoolean!},
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            onSelectionChanged: (sel) {
              _notifier.updateRow(
                row.withBoolean(sel.isEmpty ? null : sel.first),
              );
              _notifier.commitRow(row.key);
            },
          ),
        );
      case LabValueType.codeable:
        if (row.codedOptions.isEmpty) {
          return Text(
            l10n.labResultCodedNone,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.wumiColors.textSecondary,
            ),
          );
        }
        return DropdownButtonFormField<String>(
          // Guard against value-set drift (W-8): if the persisted answer code is no
          // longer among the fetched options (a reference answer edited/removed after
          // the draft was saved), a bare initialValue trips Dropdown's "value must
          // match exactly one item" assertion (debug crash) / blanks (release). Fall
          // back to null so the field renders empty + selectable instead.
          initialValue:
              row.codedOptions.any((o) => o.code == row.valueCodeableCode)
                  ? row.valueCodeableCode
                  : null,
          isExpanded: true,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: EdgeInsetsDirectional.symmetric(
              horizontal: dimens.sm,
              vertical: dimens.xs,
            ),
            hintText: l10n.labResultCodedHint,
          ),
          items: [
            for (final opt in row.codedOptions)
              DropdownMenuItem(value: opt.code, child: Text(opt.display)),
          ],
          onChanged: (code) {
            final answer = row.codedOptions.firstWhere((o) => o.code == code);
            _notifier.updateRow(row.withCoded(answer));
            _notifier.commitRow(row.key);
          },
        );
    }
  }

  Widget _expandedRow(
    BuildContext context,
    LabResultDraft draft,
    AnalyteRow row,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        bottom: dimens.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(color: colors.border, height: dimens.md),
          // Value type (D5-07) — reach all 5 types.
          Text(
            l10n.labResultTypeLabel,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.xs),
          Wrap(
            spacing: dimens.xs,
            children: [
              for (final t in LabValueType.values)
                ChoiceChip(
                  label: Text(_valueTypeLabel(l10n, t)),
                  selected: row.valueType == t,
                  onSelected: (_) {
                    _controllers['val::${row.key}']?.clear();
                    _notifier.updateRow(row.withValueType(t));
                  },
                ),
            ],
          ),
          SizedBox(height: dimens.md),
          // Unit override + editable reference range (quantity only).
          if (row.valueType == LabValueType.quantity) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _labelledField(
                    context,
                    label: l10n.labResultUnitLabel,
                    controller: _ctl('unit::${row.key}', row.unit ?? ''),
                    onChanged: (v) => _notifier.updateRow(
                      row.withUnit(v.trim().isEmpty ? null : v.trim()),
                    ),
                    onCommit: () => _notifier.commitRow(row.key),
                  ),
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: _labelledField(
                    context,
                    label: l10n.labResultRangeLow,
                    controller: _ctl(
                      'rlow::${row.key}',
                      row.rangeLow?.toString() ?? '',
                    ),
                    numeric: true,
                    onChanged: (v) => _notifier.updateRow(
                      row.withRange(
                        low: num.tryParse(v.trim()),
                        high: row.rangeHigh,
                        unit: row.rangeUnit,
                      ),
                    ),
                    onCommit: () => _notifier.commitRow(row.key),
                  ),
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: _labelledField(
                    context,
                    label: l10n.labResultRangeHigh,
                    controller: _ctl(
                      'rhigh::${row.key}',
                      row.rangeHigh?.toString() ?? '',
                    ),
                    numeric: true,
                    onChanged: (v) => _notifier.updateRow(
                      row.withRange(
                        low: row.rangeLow,
                        high: num.tryParse(v.trim()),
                        unit: row.rangeUnit,
                      ),
                    ),
                    onCommit: () => _notifier.commitRow(row.key),
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.labResultRangeHint,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.md),
            // Interpretation override (D5-09) — Auto / Normal / Low / High / Critical.
            Text(
              l10n.labResultOverrideLabel,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.xs),
            Wrap(
              spacing: dimens.xs,
              children: [
                ChoiceChip(
                  label: Text(l10n.labResultOverrideAuto),
                  selected: !row.interpretationOverridden,
                  onSelected: (_) {
                    _notifier.updateRow(
                      row.withOverride(null).withAutoInterpretation(),
                    );
                    _notifier.commitRow(row.key);
                  },
                ),
                for (final o in const [
                  ('N', 'Normal'),
                  ('L', 'Low'),
                  ('H', 'High'),
                  ('A', 'Critical'),
                ])
                  ChoiceChip(
                    label: Text(_overrideLabel(l10n, o.$1)),
                    selected:
                        row.interpretationOverridden &&
                        row.interpretation == o.$1,
                    onSelected: (_) {
                      _notifier.updateRow(row.withOverride(o.$1));
                      _notifier.commitRow(row.key);
                    },
                  ),
              ],
            ),
            SizedBox(height: dimens.md),
          ],
          // Per-analyte note (C12).
          _labelledField(
            context,
            label: l10n.labResultNoteLabel,
            controller: _ctl('note::${row.key}', row.note ?? ''),
            hint: l10n.labResultNoteHint,
            maxLines: 2,
            onChanged: (v) =>
                _notifier.updateRow(row.withNote(v.trim().isEmpty ? null : v)),
            onCommit: () => _notifier.commitRow(row.key),
          ),
          SizedBox(height: dimens.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () {
                setState(() => _expanded.remove(row.key));
                _notifier.removeAnalyte(row.key);
                // Dispose this row's text controllers so a re-add of the same analyte
                // gets fresh fields, not the stale removed values (I-11). Post-frame so
                // the row's TextFields are unmounted first.
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _disposeRowControllers(row.key),
                );
              },
              style: TextButton.styleFrom(
                foregroundColor: colors.consentRevoked,
              ),
              icon: const Icon(Symbols.delete, size: 18),
              label: Text(l10n.labResultRemoveAnalyte),
            ),
          ),
        ],
      ),
    );
  }

  // ── Specimen block (D5-12) ──────────────────────────────────────────────────
  Widget _specimenBlock(BuildContext context, LabResultDraft draft) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final collected = draft.specimen.collectedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Symbols.event, size: 18, color: colors.textSecondary),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                collected == null
                    ? l10n.labResultNotCollected
                    : AppDateFormat.of(
                        'd MMM yyyy · h:mm a',
                      ).format(collected.toLocal()),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            TextButton(
              onPressed: () => _pickCollectedAt(context, draft),
              child: Text(l10n.labResultPickDate),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        _labelledField(
          context,
          label: l10n.labResultSpecimenType,
          controller: _ctl('spec_type', draft.specimen.specimenType ?? ''),
          hint: l10n.labResultSpecimenTypeHint,
          onChanged: (v) => _notifier.updateSpecimen(
            draft.specimen.copyWith(
              specimenType: v.trim(),
              clearSpecimenType: v.trim().isEmpty,
            ),
          ),
          onCommit: () => _notifier.commitSpecimen(),
        ),
        SizedBox(height: dimens.sm),
        _labelledField(
          context,
          label: l10n.labResultSpecimenNote,
          controller: _ctl('spec_note', draft.specimen.note ?? ''),
          hint: l10n.labResultSpecimenNoteHint,
          maxLines: 2,
          onChanged: (v) => _notifier.updateSpecimen(
            draft.specimen.copyWith(
              note: v.trim(),
              clearNote: v.trim().isEmpty,
            ),
          ),
          onCommit: () => _notifier.commitSpecimen(),
        ),
      ],
    );
  }

  Future<void> _pickCollectedAt(
    BuildContext context,
    LabResultDraft draft,
  ) async {
    final now = DateTime.now();
    final base = draft.specimen.collectedAt ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (!context.mounted) return;
    final composed = DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? base.hour,
      time?.minute ?? base.minute,
    );
    _notifier.updateSpecimen(draft.specimen.copyWith(collectedAt: composed));
    await _notifier.commitSpecimen(); // a discrete pick persists immediately
  }

  // ── Attach block (D5-21) ────────────────────────────────────────────────────
  Widget _attachBlock(BuildContext context, LabResultDraft draft) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickPdf(context, draft),
                icon: const Icon(Symbols.picture_as_pdf, size: 18),
                label: Text(l10n.labResultAttachPdf),
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickImage(context, draft),
                icon: const Icon(Symbols.image, size: 18),
                label: Text(l10n.labResultAttachImage),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        if (draft.attachments.isEmpty)
          Text(
            l10n.labResultAttachEmpty,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          )
        else
          for (final att in draft.attachments)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
              child: Row(
                children: [
                  Icon(Symbols.description, size: 18, color: colors.primary),
                  SizedBox(width: dimens.sm),
                  Expanded(
                    child: Text(
                      att.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _removeAttachment(context, att),
                    tooltip: l10n.labResultRemoveFile,
                    icon: Icon(
                      Symbols.close,
                      size: 18,
                      color: colors.consentRevoked,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _pickPdf(BuildContext context, LabResultDraft draft) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null || !context.mounted) return;
    await _doAttach(
      context,
      draft,
      bytes: bytes,
      mime: 'application/pdf',
      ext: 'pdf',
      fileName: file.name,
      isImage: false,
    );
  }

  Future<void> _pickImage(BuildContext context, LabResultDraft draft) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2400,
    );
    if (picked == null) return;
    final Uint8List bytes = await picked.readAsBytes();
    if (!context.mounted) return;
    // The attach pipeline always compresses images to JPEG (repository.attach), so the
    // stored bytes are JPEG regardless of the source format — align mime + ext with the
    // real bytes (I-10: a PNG source was stored with image/png metadata over JPEG bytes).
    await _doAttach(
      context,
      draft,
      bytes: bytes,
      mime: 'image/jpeg',
      ext: 'jpg',
      fileName: picked.name,
      isImage: true,
    );
  }

  Future<void> _doAttach(
    BuildContext context,
    LabResultDraft draft, {
    required Uint8List bytes,
    required String mime,
    required String ext,
    required String fileName,
    required bool isImage,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(labResultRepositoryProvider);
    try {
      final attachment = await repo.attach(
        serviceRequestId: draft.serviceRequestId,
        diagnosticReportId: draft.diagnosticReportId,
        bytes: bytes,
        mime: mime,
        ext: ext,
        fileName: fileName,
        isImage: isImage,
      );
      _notifier.addAttachment(attachment);
    } on LabResultException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_attachErrorMessage(l10n, e.kind))),
        );
    }
  }

  Future<void> _removeAttachment(
    BuildContext context,
    LabAttachment att,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (_) => _RemoveFileSheet(fileName: att.fileName),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(labResultRepositoryProvider);
    try {
      await repo.softRemove(att.id, reason: 'entered-in-error');
      _notifier.removeAttachment(att.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.labResultRemovedToast)));
    } on LabResultException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_attachErrorMessage(l10n, e.kind))),
        );
    }
  }

  // ── Add-analyte LOINC picker (D5-06) ────────────────────────────────────────
  Future<void> _addAnalyte(BuildContext context) async {
    final picked = await showModalBottomSheet<CodedItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddAnalyteSheet(),
    );
    if (picked == null || !mounted) return;
    await _notifier.addAnalyte(
      system: picked.system,
      code: picked.code,
      display: picked.display,
    );
  }

  // ── Publish (server-verified re-auth, C10/AUTH-07) ──────────────────────────
  Future<void> _publish(BuildContext context, LabResultDraft draft) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);

    // Flush any typed-but-unblurred values first, then the client publish gate.
    await _notifier.commitPending();
    final latest = ref.read(labResultProvider(widget.orderId)).value ?? draft;
    if (!latest.canPublish) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.labResultPublishGateBlocked)),
        );
      return;
    }
    if (!context.mounted) return;

    // AUTH-07 re-auth confirm — captures the account password (server-verified).
    final password = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReauthSheet(testLabel: latest.testLabel),
    );
    if (password == null || !context.mounted) return;

    final navigator = Navigator.of(context);
    // Captured BEFORE the await alongside the navigator/messenger, the way every
    // handle in this file is: `_publish` takes a BuildContext PARAMETER, so a
    // post-await `context.go` would be an unguarded cross-async-gap use of it.
    final router = GoRouter.of(context);
    final repo = ref.read(labResultRepositoryProvider);
    setState(() => _publishing = true);
    try {
      final result = await repo.publish(
        diagnosticReportId: latest.diagnosticReportId,
        stepupPassword: password,
      );
      if (!mounted) return;
      setState(() => _publishing = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.critical
                  ? l10n.labResultPublishedCritical
                  : l10n.labResultPublishedToast,
            ),
          ),
        );
      // GUARDED, like the order-detail twin: `/lab/order/:id/result` is a
      // TOP-LEVEL route the debug jump menu enters with `context.go`, so the
      // stack can be ONE page deep and a bare pop empties the navigator (the
      // on-device black screen recorded at `timeline_detail_sheet.dart`). The
      // report is PUBLISHED by this point, so a stale draft grid is a dead end:
      // with nothing to pop, GO to the lab inbox.
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        router.go(RouteNames.labHome);
      }
    } on LabResultException catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_publishErrorMessage(l10n, e.kind))),
        );
    }
  }

  // ── Small helpers ───────────────────────────────────────────────────────────
  Widget _labelledField(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    String? hint,
    bool numeric = false,
    int maxLines = 1,
    required ValueChanged<String> onChanged,
    VoidCallback? onCommit,
  }) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.xs),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          inputFormatters: numeric
              ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))]
              : null,
          decoration: InputDecoration(isDense: true, hintText: hint),
          onChanged: onChanged,
          onEditingComplete: onCommit,
        ),
      ],
    );
  }

  String? _rangeLabel(AnalyteRow row) {
    if (row.valueType != LabValueType.quantity) return null;
    if (row.rangeLow == null && row.rangeHigh == null) return null;
    final l10n = AppLocalizations.of(context)!;
    final low = row.rangeLow?.toString() ?? '';
    final high = row.rangeHigh?.toString() ?? '';
    final unit = row.rangeUnit ?? row.unit ?? '';
    return l10n.labResultRangeLabel('$low–$high $unit'.trim());
  }

  String? _numericValidator(AppLocalizations l10n, String? v) {
    if (v == null || v.trim().isEmpty)
      return null; // empty is allowed (not entered)
    return num.tryParse(v.trim()) == null ? l10n.labResultInvalidNumber : null;
  }

  String _valueTypeLabel(AppLocalizations l10n, LabValueType t) => switch (t) {
    LabValueType.quantity => l10n.labResultTypeNumeric,
    LabValueType.codeable => l10n.labResultTypeCoded,
    LabValueType.string => l10n.labResultTypeText,
    LabValueType.boolean => l10n.labResultTypeBoolean,
    LabValueType.integer => l10n.labResultTypeInteger,
  };

  String _overrideLabel(AppLocalizations l10n, String code) => switch (code) {
    'N' => l10n.labResultFlagNormal,
    'L' => l10n.labResultFlagLow,
    'H' => l10n.labResultFlagHigh,
    _ => l10n.labResultFlagCritical,
  };

  String _loadErrorMessage(AppLocalizations l10n, Object e) =>
      e is LabResultException && e.kind == LabResultErrorKind.offline
      ? l10n.labResultOfflineError
      : l10n.labResultLoadError;

  String _saveErrorMessage(AppLocalizations l10n, String kind) =>
      kind == LabResultErrorKind.offline.name
      ? l10n.labResultOfflineError
      : l10n.labResultSaveError;

  String _attachErrorMessage(AppLocalizations l10n, LabResultErrorKind kind) =>
      switch (kind) {
        LabResultErrorKind.tooLarge => l10n.labResultAttachTooLarge,
        LabResultErrorKind.badExtension => l10n.labResultAttachBadType,
        LabResultErrorKind.offline => l10n.labResultOfflineError,
        _ => l10n.labResultAttachError,
      };

  String _publishErrorMessage(AppLocalizations l10n, LabResultErrorKind kind) =>
      switch (kind) {
        LabResultErrorKind.reauthRequired => l10n.labResultReauthFailed,
        LabResultErrorKind.emptyReport => l10n.labResultPublishGateBlocked,
        LabResultErrorKind.offline => l10n.labResultOfflineError,
        _ => l10n.labResultPublishError,
      };
}

// ── Order + demographics header (Treatment A flat) ────────────────────────────
class _DraftHeader extends StatelessWidget {
  const _DraftHeader({required this.draft});

  final LabResultDraft draft;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final ageSex = _ageSex(l10n, draft);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.check_circle, size: 16, color: colors.labNormal),
            SizedBox(width: dimens.xs),
            // Expanded, matching the twin note on the pharmacy dispense screen:
            // an icon + BARE Text in a Row takes its natural width and clips the
            // excess as a RenderFlex overflow rather than wrapping it. The note
            // is short today; the shape is what fails once a translation or a
            // text scale makes it longer.
            Expanded(
              child: Text(
                l10n.labResultDraftSavedNote,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        Container(
          padding: EdgeInsetsDirectional.all(dimens.md),
          decoration: BoxDecoration(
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
                      draft.testLabel,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(width: dimens.sm),
                  PriorityChip(priority: draft.priority),
                ],
              ),
              SizedBox(height: dimens.sm),
              Wrap(
                spacing: dimens.md,
                runSpacing: dimens.xs,
                children: [
                  IconMetaPair(
                    icon: Symbols.badge,
                    value: draft.patientAppId?.trim().isNotEmpty == true
                        ? draft.patientAppId!
                        : '—',
                  ),
                  if (ageSex != null)
                    IconMetaPair(icon: Symbols.person, value: ageSex),
                ],
              ),
              if (draft.reason != null) ...[
                SizedBox(height: dimens.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Symbols.lock_open, size: 16, color: colors.primary),
                    SizedBox(width: dimens.xs),
                    Expanded(
                      child: Text(
                        draft.reason!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // The icon + value meta pair is now the shared `IconMetaPair`
  // (core/widgets/icon_meta_pair.dart). This copy was body-identical to
  // pharmacist_dispense_screen's `_PrescriptionHeader._meta` but named
  // `_metaPair`, so a name-based grep saw one and missed the other — the same
  // escape as the `_PriorityPill`/`_PriorityChip` pair (M-041).

  String? _ageSex(AppLocalizations l10n, LabResultDraft d) {
    final parts = <String>[];
    if (d.patientAge != null) parts.add(l10n.labOrderAgeYears(d.patientAge!));
    final sex = d.patientSex?.trim();
    if (sex != null && sex.isNotEmpty) {
      parts.add('${sex[0].toUpperCase()}${sex.substring(1)}');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

// ── The re-auth confirm sheet (AUTH-07) — captures the account password ────────
class _ReauthSheet extends StatefulWidget {
  const _ReauthSheet({required this.testLabel});

  final String testLabel;

  @override
  State<_ReauthSheet> createState() => _ReauthSheetState();
}

class _ReauthSheetState extends State<_ReauthSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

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
            l10n.labResultPublishTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.labResultPublishBody(widget.testLabel),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscure,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l10n.labResultReauthLabel,
              hintText: l10n.labResultReauthHint,
              prefixIcon: const Icon(Symbols.lock),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure ? Symbols.visibility : Symbols.visibility_off,
                ),
              ),
            ),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.labResultPublishCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: _controller.text.isEmpty
                      ? null
                      : () => Navigator.of(context).pop(_controller.text),
                  child: Text(l10n.labResultPublishConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Remove-attachment confirm sheet (entered-in-error, D5-23) ──────────────────
class _RemoveFileSheet extends StatelessWidget {
  const _RemoveFileSheet({required this.fileName});

  final String fileName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        top: dimens.sm,
        bottom: dimens.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.labResultRemoveTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.labResultRemoveBody(fileName),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(l10n.labResultRemoveCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.consentRevoked,
                  ),
                  child: Text(l10n.labResultRemoveConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Add-analyte LOINC search sheet (D5-06) ─────────────────────────────────────
class _AddAnalyteSheet extends ConsumerStatefulWidget {
  const _AddAnalyteSheet();

  @override
  ConsumerState<_AddAnalyteSheet> createState() => _AddAnalyteSheetState();
}

class _AddAnalyteSheetState extends ConsumerState<_AddAnalyteSheet> {
  final TextEditingController _controller = TextEditingController();
  List<CodedItem> _results = const [];
  bool _searching = false;
  Timer? _debounce;
  int _searchSeq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Debounce keystrokes before hitting the catalog (I-12) — a fast typist otherwise
  /// fires one network search per character, and a slow earlier response can overwrite
  /// a newer one.
  void _onQueryChanged(String query) {
    _debounce?.cancel();
    _debounce =
        Timer(const Duration(milliseconds: 300), () => _search(query));
  }

  Future<void> _search(String query) async {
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
      final items = await ref
          .read(codedCatalogRepositoryProvider)
          .searchCodes(
            system: 'http://loinc.org',
            query: query,
            errorMessage: l10n.labResultAddAnalyteError,
          );
      // Drop a stale (out-of-order) response so a slow earlier query can't overwrite
      // the newest matches (I-12).
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = items.where((i) => !i.isFreeNote).toList(growable: false);
        _searching = false;
      });
    } on CodedCatalogException {
      if (!mounted || seq != _searchSeq) return;
      setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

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
            l10n.labResultAddAnalyte,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: _onQueryChanged,
            decoration: InputDecoration(
              hintText: l10n.labResultAddAnalyteHint,
              prefixIcon: const Icon(Symbols.search),
            ),
          ),
          SizedBox(height: dimens.sm),
          if (_searching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final item in _results)
                    ListTile(
                      dense: true,
                      title: Text(item.display),
                      subtitle: Text(item.code),
                      onTap: () => Navigator.of(context).pop(item),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ── Chips (reuse the D3-33 §2.6 clinical tokens — color + icon + text) ─────────
class _FlagChip extends StatelessWidget {
  const _FlagChip({required this.flag});

  final LabFlag flag;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final (fg, bg, icon, label) = switch (flag) {
      LabFlag.normal => (
        colors.labNormal,
        colors.labNormalBg,
        Symbols.check_circle,
        l10n.labResultFlagNormal,
      ),
      LabFlag.low => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.trending_down,
        l10n.labResultFlagLow,
      ),
      LabFlag.high => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.trending_up,
        l10n.labResultFlagHigh,
      ),
      LabFlag.abnormal => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.warning,
        l10n.labResultFlagAbnormal,
      ),
      LabFlag.critical => (
        colors.labCritical,
        colors.labCriticalBg,
        Symbols.error,
        l10n.labResultFlagCritical,
      ),
      LabFlag.none => (
        colors.pending,
        colors.pendingBg,
        Symbols.pending,
        l10n.labResultFlagPending,
      ),
    };
    return StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
  }
}

// Priority chip: now the shared `PriorityChip` (core/widgets/priority_chip.dart)
// — D7-34 / DF-90 consolidation of the seven identical copies.

// ── Error state (mirror the order-detail kit) ─────────────────────────────────
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.labInboxRetry),
          ),
        ),
      ],
    );
  }
}
