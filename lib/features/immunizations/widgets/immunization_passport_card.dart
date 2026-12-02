import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../immunization_models.dart';
import '../immunization_providers.dart';

/// Patient-facing "Immunization Passport" card backed by
/// `api_list_patient_immunizations` (migration `0218`).
///
/// Features:
/// - Official [WumiLogo.mark] crest (`height: 20`).
/// - Dose badges (`Dose 1..N`), CVX code chips, and Due Soon / Overdue booster
///   pills using WCAG-AA semantic tokens from `ColorScheme` and [WumiColors].
/// - Reduced-motion-safe [WumiAnimatedEntrance].
/// - `silentOnError` mode for calm embedding in `PatientHomeScreen`.
class PatientImmunizationPassportCard extends ConsumerStatefulWidget {
  const PatientImmunizationPassportCard({
    super.key,
    this.patientId,
    this.silentOnError = false,
    this.maxVisible = 5,
    this.margin = EdgeInsetsDirectional.zero,
  });

  /// When `null`, reads [myImmunizationsProvider] for the signed-in patient.
  /// When provided, reads [patientImmunizationsProvider] for that patient.
  final String? patientId;

  /// When true, collapses quietly on loading, error, or empty records.
  final bool silentOnError;

  /// Maximum records shown before offering an inline expand toggle.
  final int maxVisible;

  /// Outer margin applied only when visible content renders.
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<PatientImmunizationPassportCard> createState() =>
      _PatientImmunizationPassportCardState();
}

class _PatientImmunizationPassportCardState
    extends ConsumerState<PatientImmunizationPassportCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final patientId = widget.patientId;
    final asyncItems = patientId == null
        ? ref.watch(myImmunizationsProvider)
        : ref.watch(patientImmunizationsProvider(patientId));

    return asyncItems.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: const _ImmunizationsSkeletonCard(),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _ImmunizationsErrorCard(
                onRetry: () {
                  if (patientId == null) {
                    ref.invalidate(myImmunizationsProvider);
                  } else {
                    ref.invalidate(patientImmunizationsProvider(patientId));
                  }
                },
              ),
            ),
      data: (items) {
        if (items.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _PassportCardBody(
              items: items,
              maxVisible: widget.maxVisible,
              expanded: _expanded,
              onToggleExpand: () => setState(() => _expanded = !_expanded),
            ),
          ),
        );
      },
    );
  }
}

class _PassportCardBody extends StatelessWidget {
  const _PassportCardBody({
    required this.items,
    required this.maxVisible,
    required this.expanded,
    required this.onToggleExpand,
  });

  final List<PatientImmunization> items;
  final int maxVisible;
  final bool expanded;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final dueSoonCount = items.where((i) => i.isDueSoon).length;
    final overdueCount = items.where((i) => i.isOverdue).length;
    final visible = expanded || items.length <= maxVisible
        ? items
        : items.take(maxVisible).toList(growable: false);

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const WumiLogo.mark(
                      height: 20,
                      semanticLabel: 'Wumi Health Immunization Passport',
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Immunization Passport',
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (items.isNotEmpty)
                  Text(
                    '${items.length} verified',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            if (overdueCount > 0 || dueSoonCount > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (overdueCount > 0)
                    _BoosterAlertPill(
                      icon: Symbols.warning,
                      label: '$overdueCount booster overdue',
                      foreground: wumi?.labCritical ?? scheme.error,
                      background: wumi?.labCriticalBg ?? scheme.errorContainer,
                    ),
                  if (dueSoonCount > 0)
                    _BoosterAlertPill(
                      icon: Symbols.schedule,
                      label: '$dueSoonCount due soon',
                      foreground: wumi?.labAbnormal ?? scheme.tertiary,
                      background:
                          wumi?.labAbnormalBg ?? scheme.tertiaryContainer,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (items.isEmpty)
              Text(
                'No verified immunizations recorded yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                ),
              )
            else ...[
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) Divider(height: 20, color: border),
                _ImmunizationListTile(item: visible[i]),
              ],
              if (items.length > maxVisible) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: onToggleExpand,
                    child: Text(
                      expanded
                          ? 'Show fewer'
                          : 'Show all ${items.length} vaccines',
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ImmunizationListTile extends StatelessWidget {
  const _ImmunizationListTile({required this.item});

  final PatientImmunization item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Symbols.vaccines, size: 18, color: primary),
            Text(
              item.vaccineName,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            _MetaPill(
              label: 'Dose ${item.doseNumber}',
              foreground: scheme.onPrimaryContainer,
              background: scheme.primaryContainer,
            ),
            _MetaPill(
              label: item.vaccineCode,
              foreground: textSecondary,
              background: scheme.surfaceContainerHighest,
              borderColor: border,
            ),
            if (item.isOverdue)
              _BoosterAlertPill(
                icon: Symbols.warning,
                label: 'Overdue',
                foreground: wumi?.labCritical ?? scheme.error,
                background: isDark
                    ? scheme.surface
                    : (wumi?.labCriticalBg ?? scheme.errorContainer),
              )
            else if (item.isDueSoon)
              _BoosterAlertPill(
                icon: Symbols.schedule,
                label: 'Due soon',
                foreground: wumi?.labAbnormal ?? scheme.tertiary,
                background: isDark
                    ? scheme.surface
                    : (wumi?.labAbnormalBg ?? scheme.tertiaryContainer),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(
              'Given ${_formatDate(item.administeredOn)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              item.displayFacilityName,
              style: theme.textTheme.bodySmall?.copyWith(
                color: textSecondary,
              ),
            ),
            if (item.site != null)
              Text(
                item.site!.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                ),
              ),
            if (item.lotNumber != null)
              Text(
                'Lot ${item.lotNumber}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        if (item.nextDueDate != null) ...[
          const SizedBox(height: 4),
          Text(
            'Next booster: ${_formatDate(item.nextDueDate!)}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: item.isOverdue
                  ? (wumi?.labCritical ?? scheme.error)
                  : item.isDueSoon
                      ? (wumi?.labAbnormal ?? scheme.tertiary)
                      : textSecondary,
              fontWeight: (item.isOverdue || item.isDueSoon)
                  ? FontWeight.w600
                  : FontWeight.w400,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (item.notes != null) ...[
          const SizedBox(height: 4),
          Text(
            item.notes!,
            style: theme.textTheme.bodySmall?.copyWith(color: textSecondary),
          ),
        ],
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.label,
    required this.foreground,
    required this.background,
    this.borderColor,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: borderColor != null ? Border.all(color: borderColor!) : null,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}

class _BoosterAlertPill extends StatelessWidget {
  const _BoosterAlertPill({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

/// Clinician modal bottom sheet for recording an administered vaccine dose
/// with a WHO / EPI vaccine preset selector (`api_record_immunization`).
class RecordImmunizationSheet extends ConsumerStatefulWidget {
  const RecordImmunizationSheet({
    super.key,
    required this.patientId,
    required this.facilityId,
    this.patientName = 'Patient',
    this.onRecord,
    this.onRecorded,
  });

  final String patientId;
  final String facilityId;
  final String patientName;

  /// Optional override callback for recording (useful in tests). When omitted,
  /// calls [immunizationRepositoryProvider].
  final Future<String> Function(RecordImmunizationPayload payload)? onRecord;

  /// Called with the created immunization UUID after a successful save.
  final ValueChanged<String>? onRecorded;

  /// Opens [RecordImmunizationSheet] as a modal bottom sheet.
  static Future<String?> show(
    BuildContext context, {
    required String patientId,
    required String facilityId,
    String patientName = 'Patient',
    Future<String> Function(RecordImmunizationPayload payload)? onRecord,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => RecordImmunizationSheet(
        patientId: patientId,
        facilityId: facilityId,
        patientName: patientName,
        onRecord: onRecord,
        onRecorded: (id) => Navigator.of(sheetContext).pop(id),
      ),
    );
  }

  @override
  ConsumerState<RecordImmunizationSheet> createState() =>
      _RecordImmunizationSheetState();
}

class _RecordImmunizationSheetState
    extends ConsumerState<RecordImmunizationSheet> {
  static const String _customPresetCode = '__custom__';

  String _selectedPresetCode = kWhoEpiVaccinePresets.first.code;
  late final TextEditingController _codeController;
  late final TextEditingController _nameController;
  final TextEditingController _doseController =
      TextEditingController(text: '1');
  final TextEditingController _lotController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  DateTime _administeredOn = DateTime.now();
  DateTime? _nextDueDate;
  ImmunizationSite? _selectedSite = ImmunizationSite.leftDeltoid;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final initial = kWhoEpiVaccinePresets.first;
    _codeController = TextEditingController(text: initial.code);
    _nameController = TextEditingController(text: initial.name);
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    _doseController.dispose();
    _lotController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _applyPreset(String code) {
    setState(() {
      _selectedPresetCode = code;
      _errorMessage = null;
      if (code == _customPresetCode) {
        _codeController.clear();
        _nameController.clear();
      } else {
        final match = kWhoEpiVaccinePresets.firstWhere(
          (p) => p.code == code,
          orElse: () => kWhoEpiVaccinePresets.first,
        );
        _codeController.text = match.code;
        _nameController.text = match.name;
      }
    });
  }

  Future<void> _pickAdministeredDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _administeredOn,
      firstDate: DateTime(1920),
      lastDate: now.add(const Duration(days: 1)),
    );
    if (picked != null && mounted) {
      setState(() {
        _administeredOn = picked;
        if (_nextDueDate != null && _nextDueDate!.isBefore(picked)) {
          _nextDueDate = null;
        }
      });
    }
  }

  Future<void> _pickNextDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDueDate ?? _administeredOn.add(const Duration(days: 28)),
      firstDate: _administeredOn,
      lastDate: DateTime(_administeredOn.year + 20),
    );
    if (picked != null && mounted) {
      setState(() => _nextDueDate = picked);
    }
  }

  Future<void> _submit() async {
    final code = _codeController.text.trim();
    final name = _nameController.text.trim();
    final dose = int.tryParse(_doseController.text.trim());

    if (code.isEmpty) {
      setState(() => _errorMessage = 'Enter a CVX or vaccine code.');
      return;
    }
    if (name.isEmpty) {
      setState(() => _errorMessage = 'Enter the vaccine name.');
      return;
    }
    if (dose == null || dose < 1 || dose > 10) {
      setState(() => _errorMessage = 'Dose number must be between 1 and 10.');
      return;
    }
    if (_nextDueDate != null && _nextDueDate!.isBefore(_administeredOn)) {
      setState(() {
        _errorMessage = 'Next booster date cannot be before administered date.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final payload = RecordImmunizationPayload(
      patientId: widget.patientId,
      facilityId: widget.facilityId,
      vaccineCode: code,
      vaccineName: name,
      doseNumber: dose,
      administeredOn: _administeredOn,
      lotNumber: _lotController.text.trim().isEmpty
          ? null
          : _lotController.text.trim(),
      site: _selectedSite,
      nextDueDate: _nextDueDate,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
    );

    try {
      final createdId = widget.onRecord != null
          ? await widget.onRecord!(payload)
          : await ref.read(immunizationRepositoryProvider).recordImmunization(
                patientId: payload.patientId,
                facilityId: payload.facilityId,
                vaccineCode: payload.vaccineCode,
                vaccineName: payload.vaccineName,
                doseNumber: payload.doseNumber,
                administeredOn: payload.administeredOn,
                lotNumber: payload.lotNumber,
                site: payload.site,
                nextDueDate: payload.nextDueDate,
                notes: payload.notes,
              );
      if (!mounted) return;
      ref.invalidate(patientImmunizationsProvider(widget.patientId));
      ref.invalidate(myImmunizationsProvider);
      setState(() => _submitting = false);
      widget.onRecorded?.call(createdId);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'Unable to record immunization right now. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        16,
        16,
        16 + bottomInset,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Symbols.vaccines, size: 22, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Record immunization',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      widget.patientName,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Symbols.close),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Symbols.error,
                    size: 16,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'WHO / EPI Vaccine Preset',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('immunization_preset_dropdown'),
                isExpanded: true,
                isDense: true,
                value: _selectedPresetCode,
                items: [
                  for (final preset in kWhoEpiVaccinePresets)
                    DropdownMenuItem<String>(
                      value: preset.code,
                      child: Text('${preset.name} (${preset.code})'),
                    ),
                  const DropdownMenuItem<String>(
                    value: _customPresetCode,
                    child: Text('Custom vaccine'),
                  ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) _applyPreset(value);
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('immunization_code_input'),
                  controller: _codeController,
                  enabled: !_submitting,
                  decoration: const InputDecoration(
                    labelText: 'CVX code',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: TextField(
                  key: const Key('immunization_dose_input'),
                  controller: _doseController,
                  enabled: !_submitting,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Dose (1-10)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('immunization_name_input'),
            controller: _nameController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Vaccine name',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickAdministeredDate,
                icon: const Icon(Symbols.calendar_today, size: 16),
                label: Text('Given: ${_formatDate(_administeredOn)}'),
              ),
              OutlinedButton.icon(
                onPressed: _submitting ? null : _pickNextDueDate,
                icon: const Icon(Symbols.schedule, size: 16),
                label: Text(
                  _nextDueDate == null
                      ? 'Next booster (optional)'
                      : 'Next: ${_formatDate(_nextDueDate!)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Administration site',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ImmunizationSite?>(
                isExpanded: true,
                isDense: true,
                value: _selectedSite,
                items: [
                  const DropdownMenuItem<ImmunizationSite?>(
                    value: null,
                    child: Text('Not specified'),
                  ),
                  for (final site in ImmunizationSite.values)
                    DropdownMenuItem<ImmunizationSite?>(
                      value: site,
                      child: Text(site.label),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _selectedSite = value),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _lotController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Lot number (optional)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesController,
            enabled: !_submitting,
            minLines: 2,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Clinical notes (optional)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('immunization_submit_button'),
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  )
                : const Icon(Symbols.check_circle, size: 18),
            label: Text(_submitting ? 'Saving…' : 'Save immunization'),
          ),
        ],
      ),
    );
  }
}

class _ImmunizationsSkeletonCard extends StatelessWidget {
  const _ImmunizationsSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? theme.colorScheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Loading Immunization Passport…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImmunizationsErrorCard extends StatelessWidget {
  const _ImmunizationsErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? theme.colorScheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Immunization Passport is unavailable right now.',
              style: theme.textTheme.bodySmall,
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Symbols.refresh, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime dt) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
}
