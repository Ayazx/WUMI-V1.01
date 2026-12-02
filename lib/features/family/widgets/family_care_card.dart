import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../family_models.dart';
import '../family_providers.dart';

/// Patient Home & Profile card displaying managed Family Dependents (with WMH
/// App ID and relationship chips) and Trusted Caregivers backed by
/// `api_list_my_family_care` (migration `0220`).
///
/// Features:
/// - Reduced-motion-safe [WumiAnimatedEntrance].
/// - `silentOnError: true` support for calm embedding in `PatientHomeScreen`.
/// - Responsive `Wrap` layouts verified overflow-free at `360x640` in light
///   and dark themes.
class FamilyCareCard extends ConsumerStatefulWidget {
  const FamilyCareCard({
    super.key,
    this.silentOnError = false,
    this.showActions = true,
    this.margin = EdgeInsetsDirectional.zero,
    this.onAddDependent,
    this.onRevokeRelationship,
  });

  /// When true (e.g. embedded in `PatientHomeScreen`), collapses quietly on
  /// loading, error, or empty family care summary.
  final bool silentOnError;

  /// Whether to show the inline "Add dependent" and "Remove" actions.
  final bool showActions;

  /// Outer margin applied only when visible content renders.
  final EdgeInsetsGeometry margin;

  /// Optional callback when tapping "Add dependent". When omitted, opens
  /// [AddDependentSheet.show].
  final VoidCallback? onAddDependent;

  /// Optional override callback when revoking a family link. When omitted,
  /// calls [familyRepositoryProvider].
  final Future<void> Function(String relationshipId)? onRevokeRelationship;

  @override
  ConsumerState<FamilyCareCard> createState() => _FamilyCareCardState();
}

class _FamilyCareCardState extends ConsumerState<FamilyCareCard> {
  String? _revokingId;

  Future<void> _handleRevoke(String relationshipId) async {
    setState(() => _revokingId = relationshipId);
    try {
      if (widget.onRevokeRelationship != null) {
        await widget.onRevokeRelationship!(relationshipId);
      } else {
        await ref
            .read(familyRepositoryProvider)
            .revokeFamilyProxy(relationshipId);
      }
      if (!mounted) return;
      ref.invalidate(myFamilyCareProvider);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Unable to update family link right now.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _revokingId = null);
      }
    }
  }

  Future<void> _handleAddDependent(BuildContext context) async {
    if (widget.onAddDependent != null) {
      widget.onAddDependent!();
      return;
    }
    final created = await AddDependentSheet.show(context);
    if (created != null && mounted) {
      ref.invalidate(myFamilyCareProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncSummary = ref.watch(myFamilyCareProvider);

    return asyncSummary.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: const _FamilyCareSkeletonCard(),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _FamilyCareErrorCard(
                onRetry: () => ref.invalidate(myFamilyCareProvider),
              ),
            ),
      data: (summary) {
        if (summary.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _FamilyCareCardBody(
              summary: summary,
              showActions: widget.showActions,
              revokingId: _revokingId,
              onAddDependent: () => _handleAddDependent(context),
              onRevoke: _handleRevoke,
            ),
          ),
        );
      },
    );
  }
}

class _FamilyCareCardBody extends StatelessWidget {
  const _FamilyCareCardBody({
    required this.summary,
    required this.showActions,
    required this.revokingId,
    required this.onAddDependent,
    required this.onRevoke,
  });

  final FamilyCareSummary summary;
  final bool showActions;
  final String? revokingId;
  final VoidCallback onAddDependent;
  final ValueChanged<String> onRevoke;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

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
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Symbols.family_restroom, size: 20, color: primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Family & Proxy Care',
                          style: theme.textTheme.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (showActions)
                    TextButton.icon(
                      key: const Key('family_add_dependent_button'),
                      onPressed: onAddDependent,
                      icon: const Icon(Symbols.person_add, size: 16),
                      label: const Text('Add dependent'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (summary.isEmpty)
              Text(
                'No dependents or trusted caregivers linked yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: textSecondary,
                ),
              )
            else ...[
              if (summary.dependents.isNotEmpty) ...[
                Text(
                  'Dependents I manage (${summary.dependents.length})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: textSecondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < summary.dependents.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _DependentTile(
                    dependent: summary.dependents[i],
                    showActions: showActions,
                    isRevoking:
                        revokingId == summary.dependents[i].relationshipId,
                    onRevoke: () =>
                        onRevoke(summary.dependents[i].relationshipId),
                  ),
                ],
              ],
              if (summary.dependents.isNotEmpty &&
                  summary.caregivers.isNotEmpty)
                Divider(height: 24, color: border),
              if (summary.caregivers.isNotEmpty) ...[
                Text(
                  'Trusted caregivers (${summary.caregivers.length})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: textSecondary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < summary.caregivers.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _CaregiverTile(
                    caregiver: summary.caregivers[i],
                    showActions: showActions,
                    isRevoking:
                        revokingId == summary.caregivers[i].relationshipId,
                    onRevoke: () =>
                        onRevoke(summary.caregivers[i].relationshipId),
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

class _DependentTile extends StatelessWidget {
  const _DependentTile({
    required this.dependent,
    required this.showActions,
    required this.isRevoking,
    required this.onRevoke,
  });

  final FamilyDependent dependent;
  final bool showActions;
  final bool isRevoking;
  final VoidCallback onRevoke;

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
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                dependent.displayName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              _BadgeChip(
                label: dependent.relationship.label,
                foreground: scheme.onPrimaryContainer,
                background: scheme.primaryContainer,
              ),
              if (dependent.appId != null)
                _BadgeChip(
                  label: dependent.appId!,
                  foreground: textSecondary,
                  background: scheme.surfaceContainerHighest,
                  borderColor: border,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                dependent.gender.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: textSecondary,
                ),
              ),
              if (dependent.birthDate != null)
                Text(
                  'DOB ${_formatDate(dependent.birthDate!)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (dependent.canManageConsents)
                Text(
                  'Consent management',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: wumi?.consentGranted ?? scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (showActions) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: Key('family_revoke_${dependent.relationshipId}'),
                onPressed: isRevoking ? null : onRevoke,
                icon: const Icon(Symbols.link_off, size: 15),
                label: Text(isRevoking ? 'Removing…' : 'Remove link'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CaregiverTile extends StatelessWidget {
  const _CaregiverTile({
    required this.caregiver,
    required this.showActions,
    required this.isRevoking,
    required this.onRevoke,
  });

  final FamilyCaregiver caregiver;
  final bool showActions;
  final bool isRevoking;
  final VoidCallback onRevoke;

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
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    caregiver.displayName,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _BadgeChip(
                    label: caregiver.relationship.label,
                    foreground: scheme.onSecondaryContainer,
                    background: scheme.secondaryContainer,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                caregiver.canManageConsents
                    ? 'Can view chart & manage consents'
                    : 'Read-only family proxy access',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: textSecondary,
                ),
              ),
            ],
          ),
          if (showActions)
            TextButton.icon(
              key: Key('family_revoke_${caregiver.relationshipId}'),
              onPressed: isRevoking ? null : onRevoke,
              icon: const Icon(Symbols.person_remove, size: 15),
              label: Text(isRevoking ? 'Revoking…' : 'Revoke'),
            ),
        ],
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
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

/// Modal bottom sheet for adding a new family dependent patient profile
/// (`api_create_dependent_patient`).
class AddDependentSheet extends ConsumerStatefulWidget {
  const AddDependentSheet({
    super.key,
    this.onCreate,
    this.onCreated,
  });

  /// Optional override callback for creating a dependent (useful in tests).
  /// When omitted, calls [familyRepositoryProvider].
  final Future<CreatedDependentResult> Function(
    CreateDependentPayload payload,
  )? onCreate;

  /// Called with the created dependent receipt after a successful save.
  final ValueChanged<CreatedDependentResult>? onCreated;

  /// Opens [AddDependentSheet] as a modal bottom sheet.
  static Future<CreatedDependentResult?> show(
    BuildContext context, {
    Future<CreatedDependentResult> Function(CreateDependentPayload payload)?
        onCreate,
  }) {
    return showModalBottomSheet<CreatedDependentResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => AddDependentSheet(
        onCreate: onCreate,
        onCreated: (result) => Navigator.of(sheetContext).pop(result),
      ),
    );
  }

  @override
  ConsumerState<AddDependentSheet> createState() => _AddDependentSheetState();
}

class _AddDependentSheetState extends ConsumerState<AddDependentSheet> {
  final TextEditingController _givenNameController = TextEditingController();
  final TextEditingController _familyNameController = TextEditingController();

  DependentGender _selectedGender = DependentGender.female;
  FamilyRelationship _selectedRelationship = FamilyRelationship.child;
  DateTime _birthDate = DateTime(2020, 1, 1);
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _givenNameController.dispose();
    _familyNameController.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate.isAfter(now) ? now : _birthDate,
      firstDate: DateTime(1900, 1, 1),
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() => _birthDate = picked);
    }
  }

  Future<void> _submit() async {
    final given = _givenNameController.text.trim();
    final family = _familyNameController.text.trim();
    final today = DateTime.now();

    if (given.isEmpty) {
      setState(() => _errorMessage = 'Enter the dependent\'s given name.');
      return;
    }
    if (family.isEmpty) {
      setState(() => _errorMessage = 'Enter the dependent\'s family name.');
      return;
    }
    if (_birthDate.isAfter(today)) {
      setState(() => _errorMessage = 'Birth date cannot be in the future.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final payload = CreateDependentPayload(
      givenName: given,
      familyName: family,
      gender: _selectedGender,
      birthDate: _birthDate,
      relationship: _selectedRelationship,
    );

    try {
      final result = widget.onCreate != null
          ? await widget.onCreate!(payload)
          : await ref.read(familyRepositoryProvider).createDependentPatient(
                givenName: payload.givenName,
                familyName: payload.familyName,
                gender: payload.gender,
                birthDate: payload.birthDate,
                relationship: payload.relationship,
              );
      if (!mounted) return;
      ref.invalidate(myFamilyCareProvider);
      setState(() => _submitting = false);
      widget.onCreated?.call(result);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'Unable to add family dependent right now. Try again.';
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
              Icon(Symbols.family_restroom, size: 22, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Add family dependent',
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
          TextField(
            key: const Key('dependent_given_name_input'),
            controller: _givenNameController,
            enabled: !_submitting,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Given name',
              hintText: 'e.g. Amina',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('dependent_family_name_input'),
            controller: _familyNameController,
            enabled: !_submitting,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Family name',
              hintText: 'e.g. Khan',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
          ),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Relationship',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<FamilyRelationship>(
                key: const Key('dependent_relationship_dropdown'),
                isExpanded: true,
                isDense: true,
                value: _selectedRelationship,
                items: FamilyRelationship.values
                    .map(
                      (r) => DropdownMenuItem<FamilyRelationship>(
                        value: r,
                        child: Text(r.label),
                      ),
                    )
                    .toList(growable: false),
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedRelationship = value);
                        }
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Gender',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<DependentGender>(
                key: const Key('dependent_gender_dropdown'),
                isExpanded: true,
                isDense: true,
                value: _selectedGender,
                items: DependentGender.values
                    .map(
                      (g) => DropdownMenuItem<DependentGender>(
                        value: g,
                        child: Text(g.label),
                      ),
                    )
                    .toList(growable: false),
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedGender = value);
                        }
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('dependent_birthdate_button'),
            onPressed: _submitting ? null : _pickBirthDate,
            icon: const Icon(Symbols.calendar_today, size: 16),
            label: Text('Date of birth: ${_formatDate(_birthDate)}'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('dependent_submit_button'),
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
                : const Icon(Symbols.person_add, size: 18),
            label: Text(_submitting ? 'Creating profile…' : 'Create dependent'),
          ),
        ],
      ),
    );
  }
}

class _FamilyCareSkeletonCard extends StatelessWidget {
  const _FamilyCareSkeletonCard();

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
                'Loading family profiles…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FamilyCareErrorCard extends StatelessWidget {
  const _FamilyCareErrorCard({required this.onRetry});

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
              'Family care profiles are unavailable right now.',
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
  const months = <String>[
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
