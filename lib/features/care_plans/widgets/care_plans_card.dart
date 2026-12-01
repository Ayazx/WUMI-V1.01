import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart'
    show statusTintBg, statusTintBorder;
import '../care_plan_models.dart';
import '../care_plan_providers.dart';

/// Displays the signed-in patient's chronic care plans powered by
/// `api_list_my_care_plans` (migration `0217`).
///
/// Features:
/// - Target vs current clinical goal badges (`Target`, `Current`).
/// - Overdue review badge paired with icon + WCAG-AA theme tokens.
/// - Category & lifecycle status pills (zero raw hex literals).
/// - Reduced-motion-safe [WumiAnimatedEntrance].
/// - `silentOnError` mode for calm embedding in `PatientHomeScreen` without
///   disrupting isolated widget tests.
class PatientCarePlansCard extends ConsumerStatefulWidget {
  const PatientCarePlansCard({
    super.key,
    this.silentOnError = false,
    this.maxVisible = 5,
    this.margin = EdgeInsetsDirectional.zero,
  });

  /// When true (e.g. embedded in `PatientHomeScreen`), collapses quietly on
  /// loading, error, or empty plan lists.
  final bool silentOnError;

  /// Maximum care plans displayed before showing an inline expand toggle.
  final int maxVisible;

  /// Outer margin applied only when the card renders visible content.
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<PatientCarePlansCard> createState() =>
      _PatientCarePlansCardState();
}

class _PatientCarePlansCardState extends ConsumerState<PatientCarePlansCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final asyncPlans = ref.watch(myCarePlansProvider);

    return asyncPlans.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: const _CarePlansSkeletonCard(title: 'Chronic care plans'),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _CarePlansErrorCard(
                title: 'Chronic care plans',
                message: 'Care plans unavailable right now.',
                onRetry: () => ref.invalidate(myCarePlansProvider),
              ),
            ),
      data: (plans) {
        if (plans.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _PatientCarePlansBody(
              plans: plans,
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

class _PatientCarePlansBody extends StatelessWidget {
  const _PatientCarePlansBody({
    required this.plans,
    required this.maxVisible,
    required this.expanded,
    required this.onToggleExpand,
  });

  final List<ClinicalCarePlan> plans;
  final int maxVisible;
  final bool expanded;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final active = plans.where((p) => p.isActive).toList(growable: false);
    final overdue = plans.where((p) => p.isOverdue).toList(growable: false);
    final other = plans.where((p) => !p.isActive).toList(growable: false);
    final ordered = <ClinicalCarePlan>[...active, ...other];
    final visible = expanded || ordered.length <= maxVisible
        ? ordered
        : ordered.take(maxVisible).toList(growable: false);

    final summaryText = overdue.isNotEmpty
        ? '${active.length} active · ${overdue.length} overdue'
        : '${active.length} active · ${other.length} closed';

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.monitor_heart, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Flexible(
                      child: Text(
                        'Chronic care plans',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                if (plans.isNotEmpty)
                  Text(
                    summaryText,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
              ],
            ),
            SizedBox(height: dimens.sm),
            if (plans.isEmpty)
              Text(
                'No active chronic care plans yet.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: textSecondary),
              )
            else ...[
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) Divider(height: dimens.md, color: border),
                _CarePlanItem(plan: visible[i]),
              ],
              if (ordered.length > maxVisible) ...[
                SizedBox(height: dimens.xs),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: onToggleExpand,
                    child: Text(
                      expanded ? 'Show fewer' : 'Show all (${ordered.length})',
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

class _CarePlanItem extends StatelessWidget {
  const _CarePlanItem({required this.plan});

  final ClinicalCarePlan plan;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final border = wumi?.border ?? scheme.outlineVariant;
    final primary = wumi?.primary ?? scheme.primary;
    final normalFg = wumi?.labNormal ?? scheme.primary;
    final normalBg = wumi?.labNormalBg ?? scheme.secondaryContainer;
    final criticalFg = wumi?.labCritical ?? scheme.error;
    final criticalBg = wumi?.labCriticalBg ?? scheme.errorContainer;

    final nextReviewLabel = plan.nextReviewDate != null
        ? AppDateFormat.of('d MMM yyyy').format(plan.nextReviewDate!)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          plan.title.isNotEmpty ? plan.title : '${plan.category.label} care plan',
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        SizedBox(height: dimens.xs),
        Wrap(
          spacing: dimens.xs,
          runSpacing: dimens.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _CarePlanCategoryChip(category: plan.category),
            _CarePlanStatusPill(status: plan.status),
            if (plan.isOverdue)
              _CarePlanBadge(
                label: 'Overdue review',
                icon: Symbols.warning,
                fg: criticalFg,
                lightTint: criticalBg,
              ),
            if (plan.conditionCode != null)
              _CarePlanBadge(
                label: plan.conditionCode!,
                icon: Symbols.medical_services,
                fg: wumi?.pending ?? scheme.onSurfaceVariant,
                lightTint: wumi?.pendingBg ?? scheme.surfaceContainerHighest,
              ),
          ],
        ),
        SizedBox(height: dimens.sm),
        // Target vs Current clinical goal badge box
        Container(
          width: double.infinity,
          padding: EdgeInsetsDirectional.all(dimens.sm),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                plan.targetMetric.isNotEmpty ? plan.targetMetric : 'Clinical goal',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              SizedBox(height: dimens.xs),
              Wrap(
                spacing: dimens.xs,
                runSpacing: dimens.xs,
                children: [
                  _CarePlanBadge(
                    label: 'Target: ${plan.targetValue}',
                    icon: Symbols.flag,
                    fg: primary,
                    lightTint: wumi?.accentSoft ?? scheme.primaryContainer,
                  ),
                  _CarePlanBadge(
                    label: plan.hasCurrentValue
                        ? 'Current: ${plan.currentValue}'
                        : 'Current: Pending',
                    icon: Symbols.trending_up,
                    fg: plan.hasCurrentValue
                        ? normalFg
                        : (wumi?.pending ?? scheme.onSurfaceVariant),
                    lightTint: plan.hasCurrentValue
                        ? normalBg
                        : (wumi?.pendingBg ?? scheme.surfaceContainerHighest),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (plan.careInstructions.isNotEmpty) ...[
          SizedBox(height: dimens.xs),
          Text(
            plan.careInstructions,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        SizedBox(height: dimens.xs),
        Wrap(
          spacing: dimens.sm,
          runSpacing: dimens.xs / 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (nextReviewLabel != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Symbols.event,
                    size: 13,
                    color: plan.isOverdue ? criticalFg : textSecondary,
                  ),
                  SizedBox(width: dimens.xs / 2),
                  Flexible(
                    child: Text(
                      'Next review: $nextReviewLabel (every ${plan.reviewIntervalDays}d)',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: plan.isOverdue ? criticalFg : textSecondary,
                            fontWeight:
                                plan.isOverdue ? FontWeight.w600 : null,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ),
                ],
              ),
            Text(
              '${plan.facilityLabel} · ${plan.authorLabel}',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: textSecondary),
            ),
          ],
        ),
      ],
    );
  }
}

/// Clinician bottom sheet for authoring a chronic care plan via
/// `api_create_care_plan` (migration `0217`).
///
/// Validates all server-side constraints locally before submit:
/// - Non-empty title, target metric, and target value.
/// - Review interval between 7 and 365 days.
/// - Care instructions at least 10 characters after trimming.
class CreateCarePlanSheet extends ConsumerStatefulWidget {
  const CreateCarePlanSheet({
    super.key,
    required this.facilityId,
    this.initialPatientId,
    this.initialPatientName,
    this.onSubmit,
    this.onCreated,
  });

  /// Acting facility UUID.
  final String facilityId;

  /// Optional pre-filled patient UUID.
  final String? initialPatientId;

  /// Optional pre-filled patient name for clinician confirmation.
  final String? initialPatientName;

  /// Optional custom submission handler (useful in widget tests).
  final Future<void> Function(CreateCarePlanPayload payload)? onSubmit;

  /// Callback invoked after successful creation.
  final VoidCallback? onCreated;

  @override
  ConsumerState<CreateCarePlanSheet> createState() =>
      _CreateCarePlanSheetState();
}

class _CreateCarePlanSheetState extends ConsumerState<CreateCarePlanSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _patientIdController;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _conditionCodeController =
      TextEditingController();
  final TextEditingController _targetMetricController = TextEditingController();
  final TextEditingController _targetValueController = TextEditingController();
  final TextEditingController _currentValueController = TextEditingController();
  final TextEditingController _reviewIntervalController =
      TextEditingController(text: '30');
  final TextEditingController _instructionsController = TextEditingController();

  CarePlanCategory _category = CarePlanCategory.diabetes;
  bool _submitting = false;
  String? _submitError;

  bool get _hasPresetPatient =>
      widget.initialPatientId != null &&
      widget.initialPatientId!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _patientIdController =
        TextEditingController(text: widget.initialPatientId ?? '');
  }

  @override
  void dispose() {
    _patientIdController.dispose();
    _titleController.dispose();
    _conditionCodeController.dispose();
    _targetMetricController.dispose();
    _targetValueController.dispose();
    _currentValueController.dispose();
    _reviewIntervalController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final patientId = _hasPresetPatient
        ? widget.initialPatientId!.trim()
        : _patientIdController.text.trim();
    final condition = _conditionCodeController.text.trim();
    final currentVal = _currentValueController.text.trim();
    final intervalDays =
        int.tryParse(_reviewIntervalController.text.trim()) ?? 30;

    final payload = CreateCarePlanPayload(
      patientId: patientId,
      facilityId: widget.facilityId,
      title: _titleController.text.trim(),
      category: _category,
      targetMetric: _targetMetricController.text.trim(),
      targetValue: _targetValueController.text.trim(),
      careInstructions: _instructionsController.text.trim(),
      conditionCode: condition.isEmpty ? null : condition,
      currentValue: currentVal.isEmpty ? null : currentVal,
      reviewIntervalDays: intervalDays,
    );

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      if (widget.onSubmit != null) {
        await widget.onSubmit!(payload);
      } else {
        await ref.read(carePlanRepositoryProvider).createCarePlan(
              patientId: payload.patientId,
              facilityId: payload.facilityId,
              title: payload.title,
              category: payload.category,
              targetMetric: payload.targetMetric,
              targetValue: payload.targetValue,
              careInstructions: payload.careInstructions,
              conditionCode: payload.conditionCode,
              currentValue: payload.currentValue,
              reviewIntervalDays: payload.reviewIntervalDays,
              nextReviewDate: payload.nextReviewDate,
            );
        if (mounted) {
          ref.invalidate(patientCarePlansProvider);
          ref.invalidate(myCarePlansProvider);
        }
      }
      if (!mounted) return;
      widget.onCreated?.call();
      final navigator = Navigator.maybeOf(context);
      if (navigator != null && navigator.canPop()) {
        navigator.pop(true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitError = 'Could not save chronic care plan. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final critical = wumi?.labCritical ?? scheme.error;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return WumiAnimatedEntrance(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          dimens.md,
          dimens.md,
          dimens.md,
          dimens.md + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Symbols.monitor_heart, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Expanded(
                      child: Text(
                        'New chronic care plan',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _submitting
                          ? null
                          : () {
                              final nav = Navigator.maybeOf(context);
                              if (nav != null && nav.canPop()) {
                                nav.pop(false);
                              }
                            },
                      icon: const Icon(Symbols.close),
                    ),
                  ],
                ),
                SizedBox(height: dimens.sm),
                if (_hasPresetPatient) ...[
                  Container(
                    width: double.infinity,
                    padding: EdgeInsetsDirectional.symmetric(
                      horizontal: dimens.sm + 4,
                      vertical: dimens.sm,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(dimens.radiusMd),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      children: [
                        Icon(Symbols.person, size: 18, color: primary),
                        SizedBox(width: dimens.xs),
                        Expanded(
                          child: Text(
                            widget.initialPatientName?.trim().isNotEmpty == true
                                ? widget.initialPatientName!.trim()
                                : widget.initialPatientId!.trim(),
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: dimens.md),
                ] else ...[
                  TextFormField(
                    controller: _patientIdController,
                    decoration: const InputDecoration(
                      labelText: 'Patient ID',
                      hintText: 'Enter patient UUID',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Patient ID is required.';
                      }
                      return null;
                    },
                  ),
                  SizedBox(height: dimens.md),
                ],
                TextFormField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Plan title',
                    hintText: 'e.g. Type 2 Diabetes Glycaemic Control',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Plan title is required.';
                    }
                    return null;
                  },
                ),
                SizedBox(height: dimens.md),
                DropdownButtonFormField<CarePlanCategory>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Care category',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final category in CarePlanCategory.values)
                      DropdownMenuItem<CarePlanCategory>(
                        value: category,
                        child: Text(
                          category.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _category = value);
                          }
                        },
                ),
                SizedBox(height: dimens.md),
                TextFormField(
                  controller: _conditionCodeController,
                  decoration: const InputDecoration(
                    labelText: 'ICD-10 code (optional)',
                    hintText: 'e.g. E11.9 or I10',
                    border: OutlineInputBorder(),
                  ),
                ),
                SizedBox(height: dimens.md),
                TextFormField(
                  controller: _targetMetricController,
                  decoration: const InputDecoration(
                    labelText: 'Target metric',
                    hintText: 'e.g. HbA1c or Blood pressure',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Target metric is required.';
                    }
                    return null;
                  },
                ),
                SizedBox(height: dimens.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _targetValueController,
                        decoration: const InputDecoration(
                          labelText: 'Target value',
                          hintText: '< 7.0 %',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Target value is required.';
                          }
                          return null;
                        },
                      ),
                    ),
                    SizedBox(width: dimens.sm),
                    Expanded(
                      child: TextFormField(
                        controller: _currentValueController,
                        decoration: const InputDecoration(
                          labelText: 'Current value',
                          hintText: '6.7 %',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: dimens.md),
                TextFormField(
                  controller: _reviewIntervalController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Review interval (days)',
                    helperText: 'Between 7 and 365 days',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final parsed = int.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed < 7 || parsed > 365) {
                      return 'Enter an interval between 7 and 365 days.';
                    }
                    return null;
                  },
                ),
                SizedBox(height: dimens.md),
                TextFormField(
                  controller: _instructionsController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Care instructions',
                    hintText:
                        'Diet, medication adherence, home monitoring, and follow-up plan',
                    helperText: 'Minimum 10 characters',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final trimmed = value?.trim() ?? '';
                    if (trimmed.length < 10) {
                      return 'Care instructions must be at least 10 characters.';
                    }
                    return null;
                  },
                ),
                if (_submitError != null) ...[
                  SizedBox(height: dimens.sm),
                  Text(
                    _submitError!,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: critical, fontWeight: FontWeight.w500),
                  ),
                ],
                SizedBox(height: dimens.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submitting ? null : _handleSubmit,
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Symbols.add_task, size: 18),
                    label: Text(_submitting ? 'Saving...' : 'Save care plan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CarePlanCategoryChip extends StatelessWidget {
  const _CarePlanCategoryChip({required this.category});

  final CarePlanCategory category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final icon = switch (category) {
      CarePlanCategory.diabetes => Symbols.water_drop,
      CarePlanCategory.hypertension => Symbols.monitor_heart,
      CarePlanCategory.cardiac => Symbols.favorite,
      CarePlanCategory.respiratory => Symbols.air,
      CarePlanCategory.renal => Symbols.science,
      CarePlanCategory.maternal => Symbols.pregnant_woman,
      CarePlanCategory.general => Symbols.health_and_safety,
    };
    return _CarePlanBadge(
      label: category.label,
      icon: icon,
      fg: wumi?.primary ?? scheme.primary,
      lightTint: wumi?.accentSoft ?? scheme.primaryContainer,
    );
  }
}

class _CarePlanStatusPill extends StatelessWidget {
  const _CarePlanStatusPill({required this.status});

  final CarePlanStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final (fg, bg, icon) = switch (status) {
      CarePlanStatus.active => (
          wumi?.labNormal ?? scheme.primary,
          wumi?.labNormalBg ?? scheme.secondaryContainer,
          Symbols.check_circle,
        ),
      CarePlanStatus.onHold => (
          wumi?.labAbnormal ?? scheme.tertiary,
          wumi?.labAbnormalBg ?? scheme.tertiaryContainer,
          Symbols.pause_circle,
        ),
      CarePlanStatus.completed => (
          wumi?.primary ?? scheme.primary,
          wumi?.accentSoft ?? scheme.primaryContainer,
          Symbols.task_alt,
        ),
      CarePlanStatus.cancelled => (
          wumi?.other ?? scheme.onSurfaceVariant,
          wumi?.otherBg ?? scheme.surfaceContainerHighest,
          Symbols.cancel,
        ),
    };
    return _CarePlanBadge(
      label: status.label,
      icon: icon,
      fg: fg,
      lightTint: bg,
    );
  }
}

class _CarePlanBadge extends StatelessWidget {
  const _CarePlanBadge({
    required this.label,
    required this.icon,
    required this.fg,
    required this.lightTint,
  });

  final String label;
  final IconData icon;
  final Color fg;
  final Color lightTint;

  @override
  Widget build(BuildContext context) {
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs / 2,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(context, fg: fg, lightTint: lightTint),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: statusTintBorder(context, fg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          SizedBox(width: dimens.xs / 2),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarePlansSkeletonCard extends StatelessWidget {
  const _CarePlansSkeletonCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: wumi?.border ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.sm),
            Container(
              height: 76,
              decoration: BoxDecoration(
                color: wumi?.accentSoft ?? scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarePlansErrorCard extends StatelessWidget {
  const _CarePlansErrorCard({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: wumi?.border ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: wumi?.textSecondary ?? scheme.onSurfaceVariant,
                        ),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
