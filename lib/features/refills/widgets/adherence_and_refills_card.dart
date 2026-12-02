import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../refill_models.dart';
import '../refill_providers.dart';

/// Combined Medication Adherence & Prescription Refills card for the Patient
/// Home and Medications screens backed by migration `0221`.
///
/// Features:
/// - 30-day adherence percentage & streak days badge in tabular numerals.
/// - 1-tap dose check-in buttons (`Taken` / `Delayed` / `Skipped`) per active
///   medication.
/// - Prescription refill requests list with **Request refill** modal bottom
///   sheet and **Cancel** button on `'requested'` items.
/// - Reduced-motion-safe [WumiAnimatedEntrance].
/// - `silentOnError: true` support for calm embedding on `PatientHomeScreen`.
class AdherenceAndRefillsCard extends ConsumerStatefulWidget {
  const AdherenceAndRefillsCard({
    super.key,
    this.patientId,
    this.windowDays = 30,
    this.silentOnError = false,
    this.margin,
    this.onLogAdherence,
    this.onRequestRefill,
    this.onCancelRefill,
  });

  /// Optional patient UUID; when `null`, resolves caller's own patient row.
  final String? patientId;

  /// Summary window in days (7..90, defaults to 30).
  final int windowDays;

  /// When true, collapses quietly on loading, error, or completely empty state.
  final bool silentOnError;

  /// Optional outer margin applied only when visible content renders.
  final EdgeInsetsGeometry? margin;

  /// Optional override callback for 1-tap dose check-ins (useful in tests).
  final Future<void> Function(
    String medicationRequestId,
    AdherenceStatus status,
  )? onLogAdherence;

  /// Optional override callback for submitting a refill request.
  final Future<PrescriptionRefill> Function(RequestRefillPayload payload)?
      onRequestRefill;

  /// Optional override callback for cancelling an open refill request.
  final Future<void> Function(String refillRequestId)? onCancelRefill;

  @override
  ConsumerState<AdherenceAndRefillsCard> createState() =>
      _AdherenceAndRefillsCardState();
}

class _AdherenceAndRefillsCardState
    extends ConsumerState<AdherenceAndRefillsCard> {
  String? _busyKey;
  String? _feedbackMessage;

  AdherenceSummaryQuery get _summaryQuery => (
        patientId: widget.patientId,
        days: widget.windowDays,
      );

  PrescriptionRefillsQuery get _refillsQuery => (
        patientId: widget.patientId,
        facilityId: null,
        status: null,
      );

  void _invalidateAll() {
    ref.invalidate(medicationAdherenceSummaryProvider(_summaryQuery));
    ref.invalidate(prescriptionRefillsProvider(_refillsQuery));
    ref.invalidate(myPrescriptionRefillsProvider);
  }

  Future<void> _handleCheckIn(
    String medicationRequestId,
    AdherenceStatus status,
  ) async {
    final actionKey = 'log_${medicationRequestId}_${status.wireValue}';
    setState(() {
      _busyKey = actionKey;
      _feedbackMessage = null;
    });
    try {
      if (widget.onLogAdherence != null) {
        await widget.onLogAdherence!(medicationRequestId, status);
      } else {
        await ref.read(refillRepositoryProvider).logAdherence(
              medicationRequestId: medicationRequestId,
              status: status,
            );
      }
      if (!mounted) return;
      _invalidateAll();
      setState(() {
        _feedbackMessage = 'Dose logged as ${status.label.toLowerCase()}.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = 'Unable to log dose right now. Try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _busyKey = null);
      }
    }
  }

  Future<void> _handleCancelRefill(String refillId) async {
    final actionKey = 'cancel_$refillId';
    setState(() {
      _busyKey = actionKey;
      _feedbackMessage = null;
    });
    try {
      if (widget.onCancelRefill != null) {
        await widget.onCancelRefill!(refillId);
      } else {
        await ref.read(refillRepositoryProvider).cancelRefill(refillId);
      }
      if (!mounted) return;
      _invalidateAll();
      setState(() {
        _feedbackMessage = 'Refill request cancelled.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _feedbackMessage = 'Unable to cancel refill request right now.';
      });
    } finally {
      if (mounted) {
        setState(() => _busyKey = null);
      }
    }
  }

  Future<void> _openRequestRefillSheet(
    BuildContext context,
    List<RefillableMedicationOption> options,
  ) async {
    if (options.isEmpty) return;
    final created = await RequestRefillSheet.show(
      context,
      medications: options,
      onSubmit: widget.onRequestRefill,
    );
    if (created != null && mounted) {
      _invalidateAll();
      setState(() {
        _feedbackMessage =
            'Refill requested for ${created.medicationName}.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncSummary =
        ref.watch(medicationAdherenceSummaryProvider(_summaryQuery));
    final asyncRefills = ref.watch(prescriptionRefillsProvider(_refillsQuery));
    final resolvedMargin = widget.margin ?? EdgeInsetsDirectional.zero;

    if (asyncSummary.isLoading || asyncRefills.isLoading) {
      if (widget.silentOnError) return const SizedBox.shrink();
      return Padding(
        padding: resolvedMargin,
        child: const _AdherenceSkeletonCard(),
      );
    }

    if (asyncSummary.hasError || asyncRefills.hasError) {
      if (widget.silentOnError) return const SizedBox.shrink();
      return Padding(
        padding: resolvedMargin,
        child: _AdherenceErrorCard(onRetry: _invalidateAll),
      );
    }

    final summary = asyncSummary.value;
    final refills = asyncRefills.value ?? const <PrescriptionRefill>[];
    final hasAnyData = (summary?.hasActivity ?? false) || refills.isNotEmpty;

    if (!hasAnyData && widget.silentOnError) {
      return const SizedBox.shrink();
    }

    final openMedicationIds = refills
        .where((r) => r.status.isOpen)
        .map((r) => r.medicationRequestId)
        .toSet();

    final seenMedIds = <String>{};
    final refillableOptions = <RefillableMedicationOption>[];
    if (summary != null) {
      for (final med in summary.perMedication) {
        if (!openMedicationIds.contains(med.medicationRequestId) &&
            seenMedIds.add(med.medicationRequestId)) {
          refillableOptions.add(
            RefillableMedicationOption(
              medicationRequestId: med.medicationRequestId,
              medicationName: med.medicationName,
            ),
          );
        }
      }
    }
    for (final refill in refills) {
      if (!openMedicationIds.contains(refill.medicationRequestId) &&
          seenMedIds.add(refill.medicationRequestId)) {
        refillableOptions.add(
          RefillableMedicationOption(
            medicationRequestId: refill.medicationRequestId,
            medicationName: refill.medicationName,
            doseSummary: refill.doseSummary,
          ),
        );
      }
    }

    return Padding(
      padding: resolvedMargin,
      child: WumiAnimatedEntrance(
        child: _AdherenceAndRefillsBody(
          summary: summary,
          refills: refills,
          refillableOptions: refillableOptions,
          busyKey: _busyKey,
          feedbackMessage: _feedbackMessage,
          onCheckIn: _handleCheckIn,
          onCancelRefill: _handleCancelRefill,
          onRequestRefillTap: () =>
              _openRequestRefillSheet(context, refillableOptions),
        ),
      ),
    );
  }
}

class _AdherenceAndRefillsBody extends StatelessWidget {
  const _AdherenceAndRefillsBody({
    required this.summary,
    required this.refills,
    required this.refillableOptions,
    required this.busyKey,
    required this.feedbackMessage,
    required this.onCheckIn,
    required this.onCancelRefill,
    required this.onRequestRefillTap,
  });

  final MedicationAdherenceSummary? summary;
  final List<PrescriptionRefill> refills;
  final List<RefillableMedicationOption> refillableOptions;
  final String? busyKey;
  final String? feedbackMessage;
  final Future<void> Function(String medId, AdherenceStatus status) onCheckIn;
  final Future<void> Function(String refillId) onCancelRefill;
  final VoidCallback onRequestRefillTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    final hasAnyData = (summary?.hasActivity ?? false) || refills.isNotEmpty;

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
                    Icon(Symbols.medication, size: 20, color: primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Adherence & Refills',
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (refillableOptions.isNotEmpty)
                  TextButton.icon(
                    key: const Key('refills_request_button'),
                    onPressed: busyKey != null ? null : onRequestRefillTap,
                    icon: const Icon(Symbols.autorenew, size: 16),
                    label: const Text('Request refill'),
                  ),
              ],
            ),
            if (feedbackMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  feedbackMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (!hasAnyData)
              Text(
                'No medication check-ins or refill requests yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                ),
              )
            else ...[
              if (summary != null && summary!.hasActivity) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetricPill(
                      icon: Symbols.check_circle,
                      label: '${summary!.adherenceLabel} (${summary!.windowDays}d)',
                      foreground: wumi?.labNormal ?? scheme.primary,
                      background: isDark
                          ? scheme.surface
                          : (wumi?.labNormalBg ?? scheme.primaryContainer),
                    ),
                    _MetricPill(
                      icon: Symbols.local_fire_department,
                      label: summary!.streakLabel,
                      foreground: scheme.onPrimaryContainer,
                      background: scheme.primaryContainer,
                    ),
                    _MetricPill(
                      icon: Symbols.fact_check,
                      label:
                          '${summary!.takenCount} taken · ${summary!.delayedCount} delayed · ${summary!.skippedCount} skipped',
                      foreground: textSecondary,
                      background: scheme.surfaceContainerHighest,
                      borderColor: border,
                    ),
                  ],
                ),
                if (summary!.perMedication.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Daily dose check-in',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < summary!.perMedication.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _MedicationCheckInTile(
                      medication: summary!.perMedication[i],
                      busyKey: busyKey,
                      onCheckIn: onCheckIn,
                    ),
                  ],
                ],
              ],
              if ((summary?.hasActivity ?? false) && refills.isNotEmpty)
                Divider(height: 24, color: border),
              if (refills.isNotEmpty) ...[
                Text(
                  'Prescription refills (${refills.length})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: textSecondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < refills.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _RefillItemTile(
                    refill: refills[i],
                    isCancelling: busyKey == 'cancel_${refills[i].id}',
                    onCancel: () => onCancelRefill(refills[i].id),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _MedicationCheckInTile extends StatelessWidget {
  const _MedicationCheckInTile({
    required this.medication,
    required this.busyKey,
    required this.onCheckIn,
  });

  final MedicationAdherenceBreakdown medication;
  final String? busyKey;
  final Future<void> Function(String medId, AdherenceStatus status) onCheckIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                medication.medicationName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${medication.adherenceRatePct}% · ${medication.totalLogs} logs',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _CheckInButton(
                buttonKey: Key('checkin_taken_${medication.medicationRequestId}'),
                label: AdherenceStatus.taken.label,
                icon: Symbols.check_circle,
                busy: busyKey ==
                    'log_${medication.medicationRequestId}_taken',
                disabled: busyKey != null,
                onPressed: () =>
                    onCheckIn(medication.medicationRequestId, AdherenceStatus.taken),
              ),
              _CheckInButton(
                buttonKey:
                    Key('checkin_delayed_${medication.medicationRequestId}'),
                label: AdherenceStatus.delayed.label,
                icon: Symbols.schedule,
                busy: busyKey ==
                    'log_${medication.medicationRequestId}_delayed',
                disabled: busyKey != null,
                onPressed: () => onCheckIn(
                  medication.medicationRequestId,
                  AdherenceStatus.delayed,
                ),
              ),
              _CheckInButton(
                buttonKey:
                    Key('checkin_skipped_${medication.medicationRequestId}'),
                label: AdherenceStatus.skipped.label,
                icon: Symbols.do_not_disturb_on,
                busy: busyKey ==
                    'log_${medication.medicationRequestId}_skipped',
                disabled: busyKey != null,
                onPressed: () => onCheckIn(
                  medication.medicationRequestId,
                  AdherenceStatus.skipped,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckInButton extends StatelessWidget {
  const _CheckInButton({
    required this.buttonKey,
    required this.label,
    required this.icon,
    required this.busy,
    required this.disabled,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final IconData icon;
  final bool busy;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: buttonKey,
      onPressed: disabled ? null : onPressed,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      icon: busy
          ? const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 15),
      label: Text(label),
    );
  }
}

class _RefillItemTile extends StatelessWidget {
  const _RefillItemTile({
    required this.refill,
    required this.isCancelling,
    required this.onCancel,
  });

  final PrescriptionRefill refill;
  final bool isCancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    final Color statusFg;
    final Color statusBg;
    final IconData statusIcon;
    switch (refill.status) {
      case RefillStatus.approved:
        statusFg = wumi?.labNormal ?? scheme.primary;
        statusBg = isDark
            ? scheme.surface
            : (wumi?.labNormalBg ?? scheme.primaryContainer);
        statusIcon = Symbols.check_circle;
      case RefillStatus.declined:
        statusFg = wumi?.labCritical ?? scheme.error;
        statusBg = isDark
            ? scheme.surface
            : (wumi?.labCriticalBg ?? scheme.errorContainer);
        statusIcon = Symbols.cancel;
      case RefillStatus.cancelled:
        statusFg = wumi?.other ?? textSecondary;
        statusBg = isDark
            ? scheme.surface
            : (wumi?.otherBg ?? scheme.surfaceContainerHighest);
        statusIcon = Symbols.block;
      case RefillStatus.requested:
        statusFg = wumi?.pending ?? scheme.tertiary;
        statusBg = isDark
            ? scheme.surface
            : (wumi?.pendingBg ?? scheme.tertiaryContainer);
        statusIcon = Symbols.schedule;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                refill.medicationName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              _MetricPill(
                icon: statusIcon,
                label: refill.status.label,
                foreground: statusFg,
                background: statusBg,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (refill.doseSummary != null)
                Text(
                  refill.doseSummary!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: textSecondary,
                  ),
                ),
              Text(
                refill.displayFacilityName,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: textSecondary,
                ),
              ),
              if (refill.refillsAllowed != null)
                Text(
                  '${refill.refillsAllowed} refills allowed',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          if (refill.patientNote != null) ...[
            const SizedBox(height: 6),
            Text(
              'Note: ${refill.patientNote}',
              style: theme.textTheme.bodySmall?.copyWith(color: textSecondary),
            ),
          ],
          if (refill.decisionNote != null) ...[
            const SizedBox(height: 4),
            Text(
              'Clinic response: ${refill.decisionNote}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: refill.status == RefillStatus.declined
                    ? (wumi?.labCritical ?? scheme.error)
                    : scheme.onSurface,
              ),
            ),
          ],
          if (refill.canCancel) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: Key('refill_cancel_${refill.id}'),
                onPressed: isCancelling ? null : onCancel,
                icon: const Icon(Symbols.close, size: 15),
                label: Text(isCancelling ? 'Cancelling…' : 'Cancel'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    this.borderColor,
  });

  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: borderColor ?? foreground.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet for submitting a new prescription refill request
/// (`api_request_prescription_refill`).
class RequestRefillSheet extends ConsumerStatefulWidget {
  const RequestRefillSheet({
    super.key,
    required this.medications,
    this.initialMedicationRequestId,
    this.onSubmit,
    this.onSubmitted,
  });

  final List<RefillableMedicationOption> medications;
  final String? initialMedicationRequestId;

  /// Optional override callback (useful in tests). When omitted, calls
  /// [refillRepositoryProvider].
  final Future<PrescriptionRefill> Function(RequestRefillPayload payload)?
      onSubmit;

  /// Called with the created [PrescriptionRefill] after a successful submit.
  final ValueChanged<PrescriptionRefill>? onSubmitted;

  static Future<PrescriptionRefill?> show(
    BuildContext context, {
    required List<RefillableMedicationOption> medications,
    String? initialMedicationRequestId,
    Future<PrescriptionRefill> Function(RequestRefillPayload payload)? onSubmit,
  }) {
    return showModalBottomSheet<PrescriptionRefill>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => RequestRefillSheet(
        medications: medications,
        initialMedicationRequestId: initialMedicationRequestId,
        onSubmit: onSubmit,
        onSubmitted: (refill) => Navigator.of(sheetContext).pop(refill),
      ),
    );
  }

  @override
  ConsumerState<RequestRefillSheet> createState() => _RequestRefillSheetState();
}

class _RequestRefillSheetState extends ConsumerState<RequestRefillSheet> {
  late String _selectedMedicationId;
  final TextEditingController _noteController = TextEditingController();
  bool _submitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialMedicationRequestId;
    if (initial != null &&
        widget.medications.any((m) => m.medicationRequestId == initial)) {
      _selectedMedicationId = initial;
    } else if (widget.medications.isNotEmpty) {
      _selectedMedicationId = widget.medications.first.medicationRequestId;
    } else {
      _selectedMedicationId = '';
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final note = _noteController.text.trim();
    if (_selectedMedicationId.isEmpty) {
      setState(() => _errorMessage = 'Select a prescription to refill.');
      return;
    }
    if (note.length > 500) {
      setState(() => _errorMessage = 'Note must be 500 characters or fewer.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final payload = RequestRefillPayload(
      medicationRequestId: _selectedMedicationId,
      patientNote: note.isEmpty ? null : note,
    );

    try {
      final result = widget.onSubmit != null
          ? await widget.onSubmit!(payload)
          : await ref.read(refillRepositoryProvider).requestRefill(
                medicationRequestId: payload.medicationRequestId,
                patientNote: payload.patientNote,
              );
      if (!mounted) return;
      setState(() => _submitting = false);
      widget.onSubmitted?.call(result);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'Unable to request refill right now. Try again.';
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(16, 16, 16, 16 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Symbols.autorenew, size: 22, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Request prescription refill',
                  style: theme.textTheme.titleMedium,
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
          if (widget.medications.isNotEmpty)
            InputDecorator(
              decoration: InputDecoration(
                labelText: 'Prescription',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: border),
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const Key('refill_medication_dropdown'),
                  isExpanded: true,
                  isDense: true,
                  value: _selectedMedicationId,
                  items: widget.medications
                      .map(
                        (m) => DropdownMenuItem<String>(
                          value: m.medicationRequestId,
                          child: Text(
                            m.doseSummary != null
                                ? '${m.medicationName} (${m.doseSummary})'
                                : m.medicationName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: _submitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _selectedMedicationId = value);
                          }
                        },
                ),
              ),
            ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('refill_note_input'),
            controller: _noteController,
            enabled: !_submitting,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Note for clinic (optional, max 500 chars)',
              hintText: 'e.g. 3 days of tablets remaining before follow-up…',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('refill_submit_button'),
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
                : const Icon(Symbols.send, size: 18),
            label: Text(_submitting ? 'Submitting…' : 'Submit refill request'),
          ),
        ],
      ),
    );
  }
}

class _AdherenceSkeletonCard extends StatelessWidget {
  const _AdherenceSkeletonCard();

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
                'Loading medication adherence & refills…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdherenceErrorCard extends StatelessWidget {
  const _AdherenceErrorCard({required this.onRetry});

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
              'Medication adherence & refills are unavailable right now.',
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
