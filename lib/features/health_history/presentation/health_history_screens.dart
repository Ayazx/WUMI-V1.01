import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../../onboarding/data/w13_rpc.dart';
import '../../onboarding/presentation/w13_widgets.dart';
import '../data/intake_repository.dart';
import '../domain/intake_schema.dart';
import '../domain/intake_validator.dart';
import '../providers/health_history_providers.dart';
import 'intake_labels.dart';

String _withFor(String path, String? patientId) =>
    patientId == null ? path : '$path?for=${Uri.encodeQueryComponent(patientId)}';

/// The health-history overview: 14 sections with their state, then "send to my
/// clinic". Everything here is patient-reported and labelled so (H-2).
class HealthHistoryScreen extends ConsumerStatefulWidget {
  const HealthHistoryScreen({super.key, this.patientId});

  /// A dependant's patient id when acting through an active proxy; null = self.
  final String? patientId;

  @override
  ConsumerState<HealthHistoryScreen> createState() => _HealthHistoryScreenState();
}

class _HealthHistoryScreenState extends ConsumerState<HealthHistoryScreen> {
  bool? _share;
  bool _busy = false;
  Object? _error;
  String? _submitRequestId;

  Future<void> _submit(IntakeOverview o) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // One id per "Send" intent, so a retry after a dropped reply replays.
    _submitRequestId ??= newRequestId();
    try {
      await ref.read(intakeRepositoryProvider).submit(
            patientId: widget.patientId ?? o.patientId,
            mode: o.actingAs,
            shareWithFutureProviders: _share ?? o.shareWithFutureProviders,
            requestId: _submitRequestId,
          );
      _submitRequestId = null;
      ref.invalidate(intakeProvider(widget.patientId));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.w13HhSubmitted)));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final labels = IntakeLabels.of(context);
    final async = ref.watch(intakeProvider(widget.patientId));
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    return async.when(
      loading: () => W13Page(
        title: l.w13HhTitle,
        children: const [Center(child: CircularProgressIndicator())],
      ),
      error: (e, _) => W13Page(
        title: l.w13HhTitle,
        children: [
          InlineBanner(message: w13ErrorText(l, e), isError: true),
          SizedBox(height: dimens.md),
          OutlinedButton(
            onPressed: () => ref.invalidate(intakeProvider(widget.patientId)),
            child: Text(l.w13HhRetry),
          ),
        ],
      ),
      data: (o) {
        final sections = o.answerable;
        final done = sections.where((s) => s.isFinished).length;
        return W13Page(
          title: l.w13HhTitle,
          progress: done / sections.length,
          progressLabel: l.w13HhProgress(done, sections.length),
          children: [
            Text(l.w13HhIntro, style: theme.textTheme.bodyLarge),
            SizedBox(height: dimens.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: W13HonestyChip(label: l.w13HhReportedChip),
            ),
            SizedBox(height: dimens.xs),
            Text(l.w13HhReportedNote,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary)),
            if (o.actingAs == 'proxy') ...[
              SizedBox(height: dimens.md),
              InlineBanner(message: l.w13HhProxyBanner, isError: false),
            ],
            if (o.submittedAt != null) ...[
              SizedBox(height: dimens.md),
              InlineBanner(message: l.w13HhSubmittedBanner, isError: false),
            ],
            SizedBox(height: dimens.lg),
            for (final s in sections)
              W13ChoiceTile(
                key: Key('hh_section_${s.key}'),
                title: labels.sectionTitle(s.key),
                subtitle: labels.status(s.status),
                icon: s.isFinished ? Icons.check_circle_outline : Icons.radio_button_unchecked,
                onTap: () => context.push(
                  _withFor(RouteNames.healthHistorySectionPath(s.key), widget.patientId),
                ),
              ),
            SizedBox(height: dimens.lg),
            SwitchListTile(
              key: const Key('hh_share'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.w13HhShareToggle),
              value: _share ?? o.shareWithFutureProviders,
              onChanged: _busy ? null : (v) => setState(() => _share = v),
            ),
            SizedBox(height: dimens.md),
            W13PrimaryButton(
              key: const Key('hh_submit'),
              label: o.submittedAt == null ? l.w13HhSubmit : l.w13HhSubmitAgain,
              busy: _busy,
              onPressed: () => _submit(o),
            ),
            W13ErrorLine(error: _error),
            if (_error is W13Failure && (_error as W13Failure).code == 'minimum_identity_required')
              TextButton(
                onPressed: () => context.push(RouteNames.welcomeStepPath('identity')),
                child: Text(l.w13HhAddIdentity),
              ),
          ],
        );
      },
    );
  }
}

/// One section, drawn from the server's frozen schema (`authz.intake_section_schema()`).
/// Answers are checked with the client copy of `authz.intake_validate` before
/// they are sent or queued, so the form points at the field the server would refuse.
class IntakeSectionScreen extends ConsumerStatefulWidget {
  const IntakeSectionScreen({super.key, required this.sectionKey, this.patientId});

  final String sectionKey;
  final String? patientId;

  @override
  ConsumerState<IntakeSectionScreen> createState() => _IntakeSectionScreenState();
}

class _IntakeSectionScreenState extends ConsumerState<IntakeSectionScreen> {
  Map<String, dynamic>? _answers;
  List<Map<String, dynamic>> _items = [];
  int _version = 0;
  int _formEpoch = 0;
  bool _busy = false;
  Object? _error;
  String? _problemField;

  Map<String, dynamic> get _spec => kIntakeSchema[widget.sectionKey] as Map<String, dynamic>;
  Map<String, dynamic> get _answerSpecs => Map<String, dynamic>.from(_spec['answers'] as Map);
  Map<String, dynamic>? get _itemsSpec =>
      _spec['items'] == null ? null : Map<String, dynamic>.from(_spec['items'] as Map);

  void _adopt(IntakeSection s) {
    _answers = Map<String, dynamic>.from(s.answers);
    _items = [for (final i in s.items) cleanIntakeItem(widget.sectionKey, i)];
    _version = s.version;
    _formEpoch++;
  }

  bool get _itemsShown {
    final itemsSpec = _itemsSpec;
    if (itemsSpec == null) return false;
    final statusValues = (_answerSpecs['status'] as Map?)?['values'] as List?;
    if (statusValues != null && statusValues.contains('has_items')) {
      return _answers!['status'] == 'has_items';
    }
    if (widget.sectionKey == 'womens_health') return _answers!['applicable'] == 'yes';
    return true;
  }

  Map<String, dynamic> _payload() {
    final answers = _visibleOnly(widget.sectionKey, _answerSpecs, _answers!);
    final items = _itemsShown
        ? [
            for (final i in _items)
              _visibleOnly(widget.sectionKey, intakeItemFields(widget.sectionKey, i), _withDisplay(i)),
          ]
        : <Map<String, dynamic>>[];
    return {'answers': answers, 'items': items};
  }

  /// A listed condition carries its English name as `display` (the server
  /// requires a description for an uncoded row).
  Map<String, dynamic> _withDisplay(Map<String, dynamic> item) {
    final key = item['condition_key'];
    final display = item['display'];
    if (key is String && key != 'other' && (display == null || '$display'.trim().isEmpty)) {
      return {...item, 'display': intakeValueEn(key)};
    }
    return item;
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context)!;
    final payload = _payload();
    final problem = validateIntakeSection(widget.sectionKey, payload);
    if (problem != null) {
      setState(() {
        _problemField = problem.path.split('.').last.replaceAll(RegExp(r'\[\d+\]'), '');
        _error = W13Failure(problem.code, detail: problem.path);
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _problemField = null;
    });
    try {
      final r = await ref.read(intakeRepositoryProvider).saveSection(
            patientId: widget.patientId,
            section: widget.sectionKey,
            answers: payload['answers'] as Map<String, dynamic>,
            items: (payload['items'] as List).cast<Map<String, dynamic>>(),
            serverVersion: _version,
          );
      if (!mounted) return;
      if (!r.queued) ref.invalidate(intakeProvider(widget.patientId));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.queued ? l.w13HhQueued : l.w13HhSaved)));
      _leave();
    } on W13Failure catch (e) {
      if (!mounted) return;
      if (e.code == 'version_conflict') {
        // Show what the server now holds; the patient re-checks and saves again.
        ref.invalidate(intakeProvider(widget.patientId));
        _answers = null;
      }
      setState(() {
        _error = e;
        _problemField = e.detail?.split('.').last.replaceAll(RegExp(r'\[\d+\]'), '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Back to the overview: pop when the section was opened from it, otherwise
  /// (a deep link) go there.
  void _leave() => context.canPop()
      ? context.pop()
      : context.go(_withFor(RouteNames.healthHistory, widget.patientId));

  Future<void> _setStatus(String status) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(intakeRepositoryProvider).setStatus(
            patientId: widget.patientId,
            section: widget.sectionKey,
            status: status,
          );
      if (!mounted) return;
      ref.invalidate(intakeProvider(widget.patientId));
      _leave();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editItem(int? index) async {
    final itemsSpec = _itemsSpec!;
    final start = index == null ? <String, dynamic>{} : Map<String, dynamic>.from(_items[index]);
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ItemEditorPage(
          section: widget.sectionKey,
          baseFields: Map<String, dynamic>.from(itemsSpec['fields'] as Map),
          initial: start,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _items.add(result);
      } else {
        _items[index] = result;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final labels = IntakeLabels.of(context);
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);

    if (!kIntakeSections.contains(widget.sectionKey)) {
      return W13Page(title: l.w13HhTitle, children: [InlineBanner(message: l.w13ErrGeneric, isError: true)]);
    }
    final async = ref.watch(intakeProvider(widget.patientId));
    final overview = async.value;
    // After a conflict the form waits for the fresh copy instead of adopting the stale one.
    if (overview == null || (_answers == null && async.isLoading)) {
      return W13Page(
        title: labels.sectionTitle(widget.sectionKey),
        children: [
          if (async.hasError && !async.isLoading)
            InlineBanner(message: w13ErrorText(l, async.error!), isError: true)
          else
            const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    final section = overview.section(widget.sectionKey) ?? IntakeSection.fromJson({'key': widget.sectionKey});
    if (_answers == null) _adopt(section);
    final answers = _answers!;
    final itemsSpec = _itemsSpec;
    final keyField = itemsSpec?['key_field'] as String?;

    return W13Page(
      title: labels.sectionTitle(widget.sectionKey),
      children: [
        Text(labels.sectionHelp(widget.sectionKey), style: theme.textTheme.bodyLarge),
        SizedBox(height: dimens.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: W13HonestyChip(label: l.w13HhReportedChip),
        ),
        SizedBox(height: dimens.lg),
        KeyedSubtree(
          key: ValueKey('answers_$_formEpoch'),
          child: _FieldList(
            section: widget.sectionKey,
            specs: _answerSpecs,
            values: answers,
            problemField: _problemField,
            onChanged: (k, v) => setState(() => v == null ? answers.remove(k) : answers[k] = v),
          ),
        ),
        if (_itemsShown && keyField != null)
          ..._keyedItems(context, itemsSpec!, keyField, labels)
        else if (_itemsShown) ...[
          SizedBox(height: dimens.md),
          if (_items.isEmpty)
            Text(l.w13HhEmptyItems, style: theme.textTheme.bodyMedium?.copyWith(color: colors.textSecondary)),
          for (var i = 0; i < _items.length; i++)
            Card(
              key: Key('hh_item_$i'),
              margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: ListTile(
                title: Text(_itemTitle(_items[i], labels)),
                subtitle: Text(l.w13HhReportedChip),
                onTap: () => _editItem(i),
                trailing: IconButton(
                  tooltip: l.w13HhRemoveItem,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _items.removeAt(i)),
                ),
              ),
            ),
          if (_items.length < ((itemsSpec!['max'] as num?) ?? 0))
            OutlinedButton.icon(
              key: const Key('hh_addItem'),
              onPressed: () => _editItem(null),
              icon: const Icon(Icons.add),
              label: Text(l.w13HhAddItem),
            ),
        ],
        if (section.lockedItems.isNotEmpty) ...[
          SizedBox(height: dimens.lg),
          Text(l.w13HhLockedTitle, style: theme.textTheme.titleSmall),
          SizedBox(height: dimens.xs),
          Text(l.w13HhLockedNote, style: theme.textTheme.bodySmall?.copyWith(color: colors.textSecondary)),
          for (final li in section.lockedItems)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(li['protected'] == true ? Icons.lock_outline : Icons.verified_outlined),
              title: Text(li['protected'] == true ? l.w13HhProtected : '${li['summary'] ?? ''}'),
            ),
        ],
        SizedBox(height: dimens.xl),
        W13PrimaryButton(key: const Key('hh_save'), label: l.w13HhSave, busy: _busy, onPressed: _save),
        W13ErrorLine(error: _error),
        if (_problemField != null && _error is W13Failure &&
            (_error as W13Failure).code != 'uncoded_entry_requires_description')
          Padding(
            padding: EdgeInsetsDirectional.only(top: dimens.xs),
            child: Text(l.w13HhCheckField(labels.field(_problemField!)),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
          ),
        SizedBox(height: dimens.sm),
        Row(
          children: [
            Expanded(
              child: TextButton(
                key: const Key('hh_skip'),
                onPressed: _busy ? null : () => _setStatus('skipped'),
                child: Text(l.w13HhSkip),
              ),
            ),
            Expanded(
              child: TextButton(
                key: const Key('hh_decline'),
                onPressed: _busy ? null : () => _setStatus('declined'),
                child: Text(l.w13HhDecline),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Lifestyle and women's health: one card per fixed question (`item_key`);
  /// a question becomes an item once it has an answer.
  List<Widget> _keyedItems(BuildContext context, Map<String, dynamic> itemsSpec, String keyField, IntakeLabels labels) {
    final dimens = context.wumiDimens;
    final keys = ((itemsSpec['fields'] as Map)[keyField] as Map)['values'] as List;
    return [
      SizedBox(height: dimens.md),
      for (final k in keys.cast<String>())
        Card(
          key: Key('hh_keyed_$k'),
          margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Builder(builder: (context) {
              final idx = _items.indexWhere((i) => i[keyField] == k);
              final item = idx < 0 ? <String, dynamic>{keyField: k} : _items[idx];
              final fields = intakeItemFields(widget.sectionKey, item)..remove(keyField);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(labels.value(k), style: Theme.of(context).textTheme.titleSmall),
                  KeyedSubtree(
                    key: ValueKey('keyed_${k}_$_formEpoch'),
                    child: _FieldList(
                      section: widget.sectionKey,
                      specs: fields,
                      values: item,
                      problemField: null,
                      onChanged: (f, v) => setState(() {
                        final next = Map<String, dynamic>.from(item);
                        v == null ? next.remove(f) : next[f] = v;
                        final answered = next['answer'] != null || next['status'] != null;
                        if (idx >= 0 && !answered) {
                          _items.removeAt(idx);
                        } else if (idx >= 0) {
                          _items[idx] = next;
                        } else if (answered) {
                          _items.add(next);
                        }
                      }),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
    ];
  }

  String _itemTitle(Map<String, dynamic> item, IntakeLabels labels) {
    final parts = <String>[
      for (final k in const ['display', 'condition_key', 'relationship', 'vaccine_key', 'need_type', 'category', 'kind'])
        if (item[k] is String && (item[k] as String).isNotEmpty)
          k == 'display' ? item[k] as String : labels.value(item[k] as String, field: k),
    ];
    return parts.isEmpty ? '—' : parts.take(2).join(' · ');
  }
}

/// Add or edit one listed item (an allergy, a medicine, a vaccine, ...).
class _ItemEditorPage extends StatefulWidget {
  const _ItemEditorPage({required this.section, required this.baseFields, required this.initial});

  final String section;
  final Map<String, dynamic> baseFields;
  final Map<String, dynamic> initial;

  @override
  State<_ItemEditorPage> createState() => _ItemEditorPageState();
}

class _ItemEditorPageState extends State<_ItemEditorPage> {
  late final Map<String, dynamic> _item = Map<String, dynamic>.from(widget.initial);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final labels = IntakeLabels.of(context);
    return W13Page(
      title: labels.sectionTitle(widget.section),
      actions: [
        TextButton(
          key: const Key('hh_itemDone'),
          onPressed: () => Navigator.of(context).pop(_item),
          child: Text(l.w13HhDone),
        ),
      ],
      children: [
        _FieldList(
          section: widget.section,
          specs: widget.baseFields,
          values: _item,
          problemField: null,
          onChanged: (k, v) => setState(() => v == null ? _item.remove(k) : _item[k] = v),
        ),
        SizedBox(height: context.wumiDimens.lg),
        W13PrimaryButton(label: l.w13HhDone, onPressed: () => Navigator.of(context).pop(_item)),
      ],
    );
  }
}

/// Keys never shown as inputs: row ids and code pairs come from the server.
const Set<String> _hiddenKeys = {'id', 'code_system', 'code_code', 'item_key'};

/// Whether [field] is asked, given the other answers in [obj] (the server
/// refuses some fields outside their condition, so hidden ones are not sent).
bool intakeFieldVisible(String section, String field, Map<String, dynamic> obj) {
  if (_hiddenKeys.contains(field)) return false;
  switch ((section, field)) {
    case ('emergency_contact', 'name' || 'phone' || 'relation'):
      return obj['none'] != true;
    case ('conditions', 'treatment_completed'):
      return obj['condition_key'] == 'tuberculosis';
    case ('conditions' || 'family_history', 'display'):
      return obj['condition_key'] == null || obj['condition_key'] == 'other';
    case ('vaccinations', 'display'):
      return obj['vaccine_key'] == 'other';
    case ('vaccinations', 'administered_on'):
      return obj['date_precision'] == 'day';
    case ('vaccinations', 'year'):
      return obj['date_precision'] == 'year';
    case ('access_needs', 'interpreter_language'):
      return obj['interpreter_needed'] == 'yes';
    case ('womens_health', 'value_code' || 'value_int' || 'value_date'):
      return obj['status'] == 'answered';
    case ('lifestyle', 'answer' || 'note'):
      return true;
    case ('lifestyle', _):
      return obj['answer'] == 'current' || obj['answer'] == 'former';
  }
  return true;
}

/// [obj] restricted to the fields that are asked (hidden-but-kept keys such as
/// `id` and the code pair stay), with empty values dropped.
Map<String, dynamic> _visibleOnly(String section, Map<String, dynamic> specs, Map<String, dynamic> obj) => {
      for (final e in obj.entries)
        if (specs.containsKey(e.key) &&
            e.value != null &&
            e.value != '' &&
            (_hiddenKeys.contains(e.key) || intakeFieldVisible(section, e.key, obj)))
          e.key: e.value,
    };

/// The inputs for a set of schema fields.
class _FieldList extends StatelessWidget {
  const _FieldList({
    required this.section,
    required this.specs,
    required this.values,
    required this.problemField,
    required this.onChanged,
  });

  final String section;
  final Map<String, dynamic> specs;
  final Map<String, dynamic> values;
  final String? problemField;
  final void Function(String key, Object? value) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in specs.entries)
          if (intakeFieldVisible(section, e.key, values))
            _FieldInput(
              key: Key('hh_field_${e.key}'),
              fieldKey: e.key,
              spec: Map<String, dynamic>.from(e.value as Map),
              value: values[e.key],
              hasProblem: problemField == e.key,
              onChanged: (v) => onChanged(e.key, v),
            ),
      ],
    );
  }
}

class _FieldInput extends StatelessWidget {
  const _FieldInput({
    super.key,
    required this.fieldKey,
    required this.spec,
    required this.value,
    required this.hasProblem,
    required this.onChanged,
  });

  final String fieldKey;
  final Map<String, dynamic> spec;
  final Object? value;
  final bool hasProblem;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final labels = IntakeLabels.of(context);
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final label = labels.field(fieldKey);
    final required = spec['required'] == true;
    final errorText = hasProblem ? l.w13HhCheckField(label) : null;
    final type = spec['type'] as String;

    Widget heading() => Padding(
          padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
          child: Text(label,
              style: theme.textTheme.titleSmall?.copyWith(color: hasProblem ? theme.colorScheme.error : null)),
        );

    final Widget input = switch (type) {
      'bool' => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: value == true,
          onChanged: (v) => onChanged(v ? true : null),
        ),
      'enum' => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading(),
            Wrap(
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                for (final v in (spec['values'] as List).cast<String>())
                  ChoiceChip(
                    label: Text(labels.value(v, field: fieldKey)),
                    selected: value == v,
                    onSelected: (sel) => onChanged(sel ? v : (required ? v : null)),
                  ),
              ],
            ),
          ],
        ),
      'enum_array' => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading(),
            Wrap(
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                for (final v in (spec['values'] as List).cast<String>())
                  FilterChip(
                    label: Text(labels.value(v, field: fieldKey)),
                    selected: value is List && (value as List).contains(v),
                    onSelected: (sel) {
                      final next = [...(value is List ? (value as List).cast<String>() : const <String>[])];
                      sel ? next.add(v) : next.remove(v);
                      onChanged(next.isEmpty ? null : next);
                    },
                  ),
              ],
            ),
          ],
        ),
      'past_date' || 'recent_date' => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading(),
            Row(
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(value is String ? value as String : l.w13HhPickDate),
                  onPressed: () async {
                    final now = DateTime.now();
                    final first = type == 'recent_date' ? now.subtract(const Duration(days: 365)) : DateTime(1900);
                    final current = DateTime.tryParse(value is String ? value as String : '');
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: first,
                      lastDate: now,
                      initialDate: current != null && !current.isBefore(first) ? current : now,
                    );
                    if (picked != null) {
                      onChanged('${picked.year.toString().padLeft(4, '0')}-'
                          '${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                    }
                  },
                ),
                if (value != null)
                  IconButton(
                    tooltip: l.w13HhClear,
                    icon: const Icon(Icons.close),
                    onPressed: () => onChanged(null),
                  ),
              ],
            ),
          ],
        ),
      'int' || 'year' => TextFormField(
          initialValue: value?.toString(),
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, errorText: errorText),
          onChanged: (s) => onChanged(int.tryParse(s.trim())),
        ),
      _ => TextFormField(
          initialValue: value?.toString(),
          keyboardType: type == 'phone' ? TextInputType.phone : TextInputType.text,
          maxLength: (spec['max'] as num?)?.toInt(),
          maxLines: fieldKey == 'note' ? 3 : 1,
          decoration: InputDecoration(labelText: label, errorText: errorText, counterText: ''),
          onChanged: (s) => onChanged(s.trim().isEmpty ? null : s),
        ),
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.md),
      child: input,
    );
  }
}
