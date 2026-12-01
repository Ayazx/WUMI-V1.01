import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/auth/active_facility_provider.dart';
import '../../../core/l10n/app_date_format.dart';
import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart'
    show statusTintBg, statusTintBorder;
import '../referral_models.dart';
import '../referral_providers.dart';

/// Displays the signed-in patient's active and completed specialist referrals
/// powered by `api_list_my_referrals` (migration `0216`).
///
/// Features:
/// - Priority chips (`STAT`, `URGENT`, `ROUTINE`) + lifecycle status pills
///   rendered with icon + label + WCAG-AA theme tokens (zero raw hex literals).
/// - Specialty, referring/target facility attribution, reason, and response note.
/// - Reduced-motion-safe [WumiAnimatedEntrance].
/// - `silentOnError` mode for calm embedding in `PatientHomeScreen` without
///   disrupting isolated widget tests.
class PatientReferralsCard extends ConsumerStatefulWidget {
  const PatientReferralsCard({
    super.key,
    this.silentOnError = false,
    this.maxVisible = 5,
    this.margin = EdgeInsetsDirectional.zero,
  });

  /// When true (e.g. embedded in `PatientHomeScreen`), collapses quietly on
  /// loading, error, or empty referral lists.
  final bool silentOnError;

  /// Maximum referrals displayed before offering an inline expand toggle.
  final int maxVisible;

  /// Outer margin applied only when the card renders visible content.
  final EdgeInsetsGeometry margin;

  @override
  ConsumerState<PatientReferralsCard> createState() =>
      _PatientReferralsCardState();
}

class _PatientReferralsCardState extends ConsumerState<PatientReferralsCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final asyncReferrals = ref.watch(myReferralsProvider);

    return asyncReferrals.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: const _ReferralsSkeletonCard(title: 'Specialist referrals'),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _ReferralsErrorCard(
                title: 'Specialist referrals',
                message: 'Specialist referrals unavailable right now.',
                onRetry: () => ref.invalidate(myReferralsProvider),
              ),
            ),
      data: (referrals) {
        if (referrals.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _PatientReferralsBody(
              referrals: referrals,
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

class _PatientReferralsBody extends StatelessWidget {
  const _PatientReferralsBody({
    required this.referrals,
    required this.maxVisible,
    required this.expanded,
    required this.onToggleExpand,
  });

  final List<ClinicalReferral> referrals;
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

    final active =
        referrals.where((r) => r.isActive).toList(growable: false);
    final closed =
        referrals.where((r) => r.isTerminal).toList(growable: false);
    final ordered = <ClinicalReferral>[...active, ...closed];
    final visible = expanded || ordered.length <= maxVisible
        ? ordered
        : ordered.take(maxVisible).toList(growable: false);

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
                    Icon(Symbols.clinical_notes, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Flexible(
                      child: Text(
                        'Specialist referrals',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                if (referrals.isNotEmpty)
                  Text(
                    '${active.length} active · ${closed.length} completed',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
              ],
            ),
            SizedBox(height: dimens.sm),
            if (referrals.isEmpty)
              Text(
                'No specialist referrals yet.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: textSecondary),
              )
            else ...[
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) Divider(height: dimens.md, color: border),
                _PatientReferralItem(referral: visible[i]),
              ],
              if (ordered.length > maxVisible) ...[
                SizedBox(height: dimens.xs),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: onToggleExpand,
                    child: Text(
                      expanded
                          ? 'Show fewer'
                          : 'Show all (${ordered.length})',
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

class _PatientReferralItem extends StatelessWidget {
  const _PatientReferralItem({required this.referral});

  final ClinicalReferral referral;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;

    final createdLabel = referral.createdAt != null
        ? AppDateFormat.of('d MMM yyyy').format(referral.createdAt!.toLocal())
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          referral.targetSpecialty.isNotEmpty
              ? referral.targetSpecialty
              : 'Specialist referral',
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
            _ReferralPriorityChip(priority: referral.priority),
            _ReferralStatusPill(status: referral.status),
            if (createdLabel != null)
              Text(
                createdLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
          ],
        ),
        SizedBox(height: dimens.xs),
        Text(
          '${referral.originLabel} → ${referral.destinationLabel}',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: textSecondary, fontWeight: FontWeight.w500),
        ),
        if (referral.referringClinicianName != null) ...[
          SizedBox(height: dimens.xs / 2),
          Text(
            'Referred by ${referral.referringClinicianName}',
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: textSecondary),
          ),
        ],
        if (referral.reasonText.isNotEmpty) ...[
          SizedBox(height: dimens.xs),
          Text(
            referral.reasonText,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (referral.responseNote != null &&
            referral.responseNote!.isNotEmpty) ...[
          SizedBox(height: dimens.xs),
          Container(
            width: double.infinity,
            padding: EdgeInsetsDirectional.all(dimens.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(dimens.radiusSm),
              border: Border.all(color: border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Symbols.comment, size: 14, color: primary),
                SizedBox(width: dimens.xs),
                Expanded(
                  child: Text(
                    referral.responseNote!,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Clinician & facility referrals queue powered by
/// `api_list_facility_referrals`, `api_update_referral_status`, and
/// `api_create_clinical_referral` (migration `0216`).
///
/// Features:
/// - Direction filter (`All` / `Incoming` / `Outgoing`).
/// - 1-tap `Accept` / `Complete` / `Decline` / `Cancel` status transitions
///   aligned with server authority rules.
/// - `"New Referral"` action opening [CreateReferralSheet].
/// - 100% theme-token driven & overflow-safe at `360x640` in light & dark modes.
class FacilityReferralsPanel extends ConsumerStatefulWidget {
  const FacilityReferralsPanel({
    super.key,
    this.facilityId,
    this.defaultPatientId,
    this.defaultPatientName,
    this.defaultEncounterId,
    this.title = 'Clinical referrals',
    this.silentOnError = false,
    this.onNewReferral,
  });

  /// Acting facility UUID. Falls back to [activeFacilityProvider] if omitted.
  final String? facilityId;

  /// Optional pre-filled patient UUID for [CreateReferralSheet].
  final String? defaultPatientId;

  /// Optional pre-filled patient display name for [CreateReferralSheet].
  final String? defaultPatientName;

  /// Optional encounter UUID attached to newly created referrals.
  final String? defaultEncounterId;

  /// Card header label.
  final String title;

  /// When true (e.g. embedded on `ClinicianWorklistScreen`), hides loading and
  /// provider errors quietly so existing home tests stay isolated.
  final bool silentOnError;

  /// Optional custom handler for the `"New Referral"` button. When omitted,
  /// opens [CreateReferralSheet] in a modal bottom sheet.
  final VoidCallback? onNewReferral;

  @override
  ConsumerState<FacilityReferralsPanel> createState() =>
      _FacilityReferralsPanelState();
}

class _FacilityReferralsPanelState
    extends ConsumerState<FacilityReferralsPanel> {
  String _direction = 'all';
  String? _busyReferralId;
  String? _actionError;

  String? _resolveFacilityId() {
    if (widget.facilityId != null && widget.facilityId!.isNotEmpty) {
      return widget.facilityId;
    }
    try {
      return ref.watch(activeFacilityProvider)?.organizationId;
    } catch (_) {
      return null;
    }
  }

  Future<void> _transitionReferral(
    String facilityId,
    ClinicalReferral referral,
    ReferralStatus nextStatus,
  ) async {
    if (_busyReferralId != null) return;
    setState(() {
      _busyReferralId = referral.id;
      _actionError = null;
    });
    try {
      await ref.read(referralRepositoryProvider).updateReferralStatus(
            referralId: referral.id,
            facilityId: facilityId,
            status: nextStatus,
          );
      if (!mounted) return;
      ref.invalidate(facilityReferralsProvider);
      ref.invalidate(myReferralsProvider);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _actionError = 'Could not update referral status. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _busyReferralId = null);
      }
    }
  }

  Future<void> _openCreateSheet(String facilityId) async {
    if (widget.onNewReferral != null) {
      widget.onNewReferral!();
      return;
    }
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => CreateReferralSheet(
        fromFacilityId: facilityId,
        initialPatientId: widget.defaultPatientId,
        initialPatientName: widget.defaultPatientName,
        encounterId: widget.defaultEncounterId,
      ),
    );
    if (created == true && mounted) {
      ref.invalidate(facilityReferralsProvider);
      ref.invalidate(myReferralsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final facilityId = _resolveFacilityId();
    if (facilityId == null || facilityId.isEmpty) {
      return const SizedBox.shrink();
    }

    final query = (
      facilityId: facilityId,
      direction: _direction,
      status: null,
    );
    final asyncReferrals = ref.watch(facilityReferralsProvider(query));

    return asyncReferrals.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : _ReferralsSkeletonCard(title: widget.title),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : _ReferralsErrorCard(
              title: widget.title,
              message: 'Clinical referrals unavailable right now.',
              onRetry: () => ref.invalidate(facilityReferralsProvider(query)),
            ),
      data: (referrals) => WumiAnimatedEntrance(
        child: _FacilityReferralsCardBody(
          title: widget.title,
          facilityId: facilityId,
          direction: _direction,
          referrals: referrals,
          busyReferralId: _busyReferralId,
          actionError: _actionError,
          onDirectionChanged: (dir) => setState(() {
            _direction = dir;
            _actionError = null;
          }),
          onNewReferral: () => _openCreateSheet(facilityId),
          onTransition: (refItem, nextStatus) =>
              _transitionReferral(facilityId, refItem, nextStatus),
        ),
      ),
    );
  }
}

class _FacilityReferralsCardBody extends StatelessWidget {
  const _FacilityReferralsCardBody({
    required this.title,
    required this.facilityId,
    required this.direction,
    required this.referrals,
    required this.busyReferralId,
    required this.actionError,
    required this.onDirectionChanged,
    required this.onNewReferral,
    required this.onTransition,
  });

  final String title;
  final String facilityId;
  final String direction;
  final List<ClinicalReferral> referrals;
  final String? busyReferralId;
  final String? actionError;
  final ValueChanged<String> onDirectionChanged;
  final VoidCallback onNewReferral;
  final void Function(ClinicalReferral referral, ReferralStatus status)
      onTransition;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final critical = wumi?.labCritical ?? scheme.error;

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
              runSpacing: dimens.sm,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.send_and_archive, size: 20, color: primary),
                    SizedBox(width: dimens.xs),
                    Flexible(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                FilledButton.tonalIcon(
                  onPressed: onNewReferral,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsetsDirectional.symmetric(
                      horizontal: dimens.sm + 4,
                      vertical: dimens.xs + 2,
                    ),
                  ),
                  icon: const Icon(Symbols.add, size: 16),
                  label: const Text('New Referral'),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                segments: const [
                  ButtonSegment<String>(value: 'all', label: Text('All')),
                  ButtonSegment<String>(
                    value: 'incoming',
                    label: Text('Incoming'),
                  ),
                  ButtonSegment<String>(
                    value: 'outgoing',
                    label: Text('Outgoing'),
                  ),
                ],
                selected: {direction},
                onSelectionChanged: (set) => onDirectionChanged(set.first),
              ),
            ),
            if (actionError != null) ...[
              SizedBox(height: dimens.sm),
              Container(
                width: double.infinity,
                padding: EdgeInsetsDirectional.all(dimens.sm),
                decoration: BoxDecoration(
                  color: statusTintBg(
                    context,
                    fg: critical,
                    lightTint: wumi?.labCriticalBg ?? scheme.errorContainer,
                  ),
                  borderRadius: BorderRadius.circular(dimens.radiusSm),
                  border: statusTintBorder(context, critical),
                ),
                child: Text(
                  actionError!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: critical, fontWeight: FontWeight.w500),
                ),
              ),
            ],
            SizedBox(height: dimens.md),
            if (referrals.isEmpty)
              Text(
                'No referrals in this view yet.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: textSecondary),
              )
            else
              for (var i = 0; i < referrals.length; i++) ...[
                if (i > 0) Divider(height: dimens.md, color: border),
                _FacilityReferralItem(
                  referral: referrals[i],
                  facilityId: facilityId,
                  isBusy: busyReferralId == referrals[i].id,
                  anyBusy: busyReferralId != null,
                  onTransition: (status) => onTransition(referrals[i], status),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _FacilityReferralItem extends StatelessWidget {
  const _FacilityReferralItem({
    required this.referral,
    required this.facilityId,
    required this.isBusy,
    required this.anyBusy,
    required this.onTransition,
  });

  final ClinicalReferral referral;
  final String facilityId;
  final bool isBusy;
  final bool anyBusy;
  final ValueChanged<ReferralStatus> onTransition;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final primary = wumi?.primary ?? scheme.primary;
    final critical = wumi?.labCritical ?? scheme.error;
    final normal = wumi?.labNormal ?? scheme.primary;

    final canRespond = referral.canRespondFrom(facilityId);
    final canCancel = referral.canCancelFrom(facilityId);
    final patientLabel =
        (referral.patientName != null && referral.patientName!.isNotEmpty)
            ? referral.patientName!
            : 'Patient';
    final directionLabel = referral.isIncoming
        ? 'Incoming'
        : (referral.isOutgoing ? 'Outgoing' : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: dimens.xs,
          runSpacing: dimens.xs / 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              patientLabel,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (referral.patientAppId != null &&
                referral.patientAppId!.isNotEmpty)
              Text(
                referral.patientAppId!,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            if (directionLabel != null)
              _ReferralBadge(
                label: directionLabel,
                icon: referral.isIncoming
                    ? Symbols.call_received
                    : Symbols.call_made,
                fg: primary,
                lightTint: wumi?.accentSoft ?? scheme.primaryContainer,
              ),
          ],
        ),
        SizedBox(height: dimens.xs),
        Wrap(
          spacing: dimens.xs,
          runSpacing: dimens.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              referral.targetSpecialty,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: primary),
            ),
            _ReferralPriorityChip(priority: referral.priority),
            _ReferralStatusPill(status: referral.status),
          ],
        ),
        SizedBox(height: dimens.xs),
        Text(
          '${referral.originLabel} → ${referral.destinationLabel}',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: textSecondary),
        ),
        if (referral.reasonText.isNotEmpty) ...[
          SizedBox(height: dimens.xs / 2),
          Text(
            referral.reasonText,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (referral.clinicalNotes != null &&
            referral.clinicalNotes!.isNotEmpty) ...[
          SizedBox(height: dimens.xs / 2),
          Text(
            'Notes: ${referral.clinicalNotes!}',
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: textSecondary),
          ),
        ],
        if (canRespond || canCancel) ...[
          SizedBox(height: dimens.sm),
          Wrap(
            spacing: dimens.xs,
            runSpacing: dimens.xs,
            children: [
              if (canRespond && referral.status == ReferralStatus.pending)
                FilledButton.tonal(
                  onPressed: anyBusy
                      ? null
                      : () => onTransition(ReferralStatus.accepted),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: isBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Accept'),
                ),
              if (canRespond &&
                  (referral.status == ReferralStatus.accepted ||
                      referral.status == ReferralStatus.pending))
                OutlinedButton(
                  onPressed: anyBusy
                      ? null
                      : () => onTransition(ReferralStatus.completed),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: normal,
                    side: BorderSide(color: normal.withValues(alpha: 0.5)),
                  ),
                  child: const Text('Complete'),
                ),
              if (canRespond && !referral.isTerminal)
                OutlinedButton(
                  onPressed: anyBusy
                      ? null
                      : () => onTransition(ReferralStatus.declined),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: critical,
                    side: BorderSide(color: critical.withValues(alpha: 0.5)),
                  ),
                  child: const Text('Decline'),
                ),
              if (canCancel && !referral.isTerminal)
                TextButton(
                  onPressed: anyBusy
                      ? null
                      : () => onTransition(ReferralStatus.cancelled),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: textSecondary,
                  ),
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Modal bottom sheet to author a new cross-facility clinical referral via
/// `api_create_clinical_referral` (migration `0216`).
///
/// Includes:
/// - Target specialty selector (`kReferralSpecialties` + custom specialty input)
/// - Priority segmented chips (`routine` / `urgent` / `stat`)
/// - Clinical reason input enforcing `>= 10` trimmed characters (DB contract)
/// - Optional clinical notes input
/// - Submit handler with loading + calm inline error handling
class CreateReferralSheet extends ConsumerStatefulWidget {
  const CreateReferralSheet({
    super.key,
    required this.fromFacilityId,
    this.initialPatientId,
    this.initialPatientName,
    this.initialToFacilityId,
    this.encounterId,
    this.onSubmit,
    this.onCreated,
  });

  /// Acting originating facility UUID.
  final String fromFacilityId;

  /// Pre-selected patient UUID (when omitted, shows a validated Patient ID field).
  final String? initialPatientId;

  /// Optional display name shown alongside [initialPatientId].
  final String? initialPatientName;

  /// Optional target facility UUID (null creates an open specialty referral).
  final String? initialToFacilityId;

  /// Optional encounter UUID linking the referral to an active encounter.
  final String? encounterId;

  /// Optional custom submit override (useful for parent orchestration or tests).
  final Future<void> Function(CreateReferralPayload payload)? onSubmit;

  /// Optional callback invoked after successful creation.
  final VoidCallback? onCreated;

  @override
  ConsumerState<CreateReferralSheet> createState() =>
      _CreateReferralSheetState();
}

class _CreateReferralSheetState extends ConsumerState<CreateReferralSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _patientIdController;
  final TextEditingController _customSpecialtyController =
      TextEditingController();
  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String _selectedSpecialty = kReferralSpecialties.first;
  ReferralPriority _priority = ReferralPriority.routine;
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
    _customSpecialtyController.dispose();
    _reasonController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String get _resolvedSpecialty {
    if (_selectedSpecialty == 'Other') {
      return _customSpecialtyController.text.trim();
    }
    return _selectedSpecialty;
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final patientId = _hasPresetPatient
        ? widget.initialPatientId!.trim()
        : _patientIdController.text.trim();
    final notes = _notesController.text.trim();

    final payload = CreateReferralPayload(
      patientId: patientId,
      fromFacilityId: widget.fromFacilityId,
      targetSpecialty: _resolvedSpecialty,
      reasonText: _reasonController.text.trim(),
      priority: _priority,
      toFacilityId: widget.initialToFacilityId,
      encounterId: widget.encounterId,
      clinicalNotes: notes.isEmpty ? null : notes,
    );

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      if (widget.onSubmit != null) {
        await widget.onSubmit!(payload);
      } else {
        await ref.read(referralRepositoryProvider).createReferral(
              patientId: payload.patientId,
              fromFacilityId: payload.fromFacilityId,
              targetSpecialty: payload.targetSpecialty,
              reasonText: payload.reasonText,
              priority: payload.priority,
              toFacilityId: payload.toFacilityId,
              encounterId: payload.encounterId,
              clinicalNotes: payload.clinicalNotes,
            );
        if (mounted) {
          ref.invalidate(facilityReferralsProvider);
          ref.invalidate(myReferralsProvider);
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
        _submitError = 'Could not create clinical referral. Please try again.';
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
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;
    final critical = wumi?.labCritical ?? scheme.error;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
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
                  Icon(Symbols.send_and_archive, size: 20, color: primary),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: Text(
                      'New clinical referral',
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
              DropdownButtonFormField<String>(
                initialValue: _selectedSpecialty,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Target specialty',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final specialty in kReferralSpecialties)
                    DropdownMenuItem<String>(
                      value: specialty,
                      child: Text(
                        specialty,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedSpecialty = value);
                        }
                      },
              ),
              if (_selectedSpecialty == 'Other') ...[
                SizedBox(height: dimens.sm),
                TextFormField(
                  controller: _customSpecialtyController,
                  decoration: const InputDecoration(
                    labelText: 'Specify specialty',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (_selectedSpecialty == 'Other' &&
                        (value == null || value.trim().isEmpty)) {
                      return 'Enter a target specialty.';
                    }
                    return null;
                  },
                ),
              ],
              SizedBox(height: dimens.md),
              Text(
                'Priority',
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: textSecondary),
              ),
              SizedBox(height: dimens.xs),
              Row(
                children: [
                  for (var i = 0; i < ReferralPriority.values.length; i++) ...[
                    if (i > 0) SizedBox(width: dimens.xs),
                    Expanded(
                      child: _PrioritySegmentChip(
                        priority: ReferralPriority.values[i],
                        selected: _priority == ReferralPriority.values[i],
                        onTap: _submitting
                            ? null
                            : () => setState(
                                  () => _priority = ReferralPriority.values[i],
                                ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _reasonController,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Clinical reason',
                  hintText: 'Summarize clinical findings and reason for referral',
                  helperText: 'Minimum 10 characters',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final trimmed = value?.trim() ?? '';
                  if (trimmed.length < 10) {
                    return 'Clinical reason must be at least 10 characters.';
                  }
                  return null;
                },
              ),
              SizedBox(height: dimens.md),
              TextFormField(
                controller: _notesController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Clinical notes (optional)',
                  hintText: 'Relevant meds, labs, or follow-up instructions',
                  border: OutlineInputBorder(),
                ),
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
                      : const Icon(Symbols.send, size: 18),
                  label: Text(_submitting ? 'Sending...' : 'Send referral'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrioritySegmentChip extends StatelessWidget {
  const _PrioritySegmentChip({
    required this.priority,
    required this.selected,
    required this.onTap,
  });

  final ReferralPriority priority;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final (fg, lightTint, icon) = switch (priority) {
      ReferralPriority.routine => (
          wumi?.pending ?? scheme.onSurfaceVariant,
          wumi?.pendingBg ?? scheme.surfaceContainerHighest,
          Symbols.schedule,
        ),
      ReferralPriority.urgent => (
          wumi?.labAbnormal ?? scheme.tertiary,
          wumi?.labAbnormalBg ?? scheme.tertiaryContainer,
          Symbols.priority_high,
        ),
      ReferralPriority.stat => (
          wumi?.labCritical ?? scheme.error,
          wumi?.labCriticalBg ?? scheme.errorContainer,
          Symbols.error,
        ),
    };

    return Semantics(
      button: true,
      selected: selected,
      label: '${priority.displayLabel} priority',
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: dimens.xs + 2,
            vertical: dimens.sm,
          ),
          decoration: BoxDecoration(
            color: selected
                ? statusTintBg(context, fg: fg, lightTint: lightTint)
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
            border: Border.all(
              color: selected ? fg : border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: selected ? fg : textSecondary),
              SizedBox(width: dimens.xs),
              Flexible(
                child: Text(
                  priority.displayLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? fg : textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReferralPriorityChip extends StatelessWidget {
  const _ReferralPriorityChip({required this.priority});

  final ReferralPriority priority;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final (fg, bg, icon) = switch (priority) {
      ReferralPriority.stat => (
          wumi?.labCritical ?? scheme.error,
          wumi?.labCriticalBg ?? scheme.errorContainer,
          Symbols.error,
        ),
      ReferralPriority.urgent => (
          wumi?.labAbnormal ?? scheme.tertiary,
          wumi?.labAbnormalBg ?? scheme.tertiaryContainer,
          Symbols.priority_high,
        ),
      ReferralPriority.routine => (
          wumi?.pending ?? scheme.onSurfaceVariant,
          wumi?.pendingBg ?? scheme.surfaceContainerHighest,
          Symbols.schedule,
        ),
    };
    return _ReferralBadge(
      label: priority.chipLabel,
      icon: icon,
      fg: fg,
      lightTint: bg,
    );
  }
}

class _ReferralStatusPill extends StatelessWidget {
  const _ReferralStatusPill({required this.status});

  final ReferralStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final (fg, bg, icon) = switch (status) {
      ReferralStatus.pending => (
          wumi?.labAbnormal ?? scheme.tertiary,
          wumi?.labAbnormalBg ?? scheme.tertiaryContainer,
          Symbols.schedule_send,
        ),
      ReferralStatus.accepted => (
          wumi?.primary ?? scheme.primary,
          wumi?.accentSoft ?? scheme.primaryContainer,
          Symbols.task_alt,
        ),
      ReferralStatus.completed => (
          wumi?.labNormal ?? scheme.primary,
          wumi?.labNormalBg ?? scheme.secondaryContainer,
          Symbols.check_circle,
        ),
      ReferralStatus.declined => (
          wumi?.labCritical ?? scheme.error,
          wumi?.labCriticalBg ?? scheme.errorContainer,
          Symbols.cancel,
        ),
      ReferralStatus.cancelled => (
          wumi?.other ?? scheme.onSurfaceVariant,
          wumi?.otherBg ?? scheme.surfaceContainerHighest,
          Symbols.block,
        ),
    };
    return _ReferralBadge(
      label: status.label,
      icon: icon,
      fg: fg,
      lightTint: bg,
    );
  }
}

class _ReferralBadge extends StatelessWidget {
  const _ReferralBadge({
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

class _ReferralsSkeletonCard extends StatelessWidget {
  const _ReferralsSkeletonCard({required this.title});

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

class _ReferralsErrorCard extends StatelessWidget {
  const _ReferralsErrorCard({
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
