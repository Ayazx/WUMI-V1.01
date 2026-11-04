import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/appointments/data/specialty_repository.dart';
import '../../l10n/app_localizations.dart';
import '../theme/app_theme_extension.dart';

/// The specialty picker (D7-10 / D7-40) — ONE widget, used by BOTH capture
/// surfaces: the doctor path of the registration screen and the admin
/// approve-with-role card.
///
/// It is shared deliberately. The two surfaces ask the same question of the same
/// catalogue with the same rules, and the project has already paid for the
/// alternative: a chip copied per file drifted seven ways and turned a
/// one-line contrast fix into a cross-file hunt (DF-71 / DF-90). A widget used
/// in more than one place is ONE widget.
///
/// Behaviour:
///   • The catalogue comes from the server ([specialtyCatalogProvider] →
///     `api_list_specialties`). Nothing here hard-codes a specialty name: a
///     second, drifting copy of a regulated list is precisely what D7-40 exists
///     to prevent.
///   • Search matches the display name AND the patient-facing aliases, so
///     "ENT" finds Otorhinolaryngology and "child specialist" finds Pediatrics.
///   • Multi-select (D7-10): "Cardiology + Internal Medicine" is one doctor, not
///     two records. The FIRST selection becomes the primary; a chosen primary is
///     marked and can be changed by tapping its star.
///   • Every option row is a ≥48dp target with a visible label above the field;
///     nothing relies on placeholder text alone.
class SpecialtyMultiSelect extends ConsumerStatefulWidget {
  const SpecialtyMultiSelect({
    super.key,
    required this.selected,
    required this.primaryCode,
    required this.onChanged,
    this.enabled = true,
    this.errorText,
  });

  /// The currently selected specialty codes.
  final List<String> selected;

  /// The code marked primary (must be one of [selected], or null).
  final String? primaryCode;

  /// Emits the new (codes, primary) pair. The primary is kept inside the
  /// selection at all times — dropping the primary promotes the next code — so
  /// the caller can never submit a `primary_not_in_set` the server would refuse.
  final void Function(List<String> codes, String? primaryCode) onChanged;

  final bool enabled;

  /// A validation message rendered under the control (specialty is mandatory).
  final String? errorText;

  @override
  ConsumerState<SpecialtyMultiSelect> createState() =>
      _SpecialtyMultiSelectState();
}

class _SpecialtyMultiSelectState extends ConsumerState<SpecialtyMultiSelect> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggle(Specialty s) {
    final next = List<String>.from(widget.selected);
    String? primary = widget.primaryCode;

    if (next.contains(s.code)) {
      next.remove(s.code);
      // Dropping the primary promotes the next remaining code rather than
      // leaving a dangling primary the server would reject.
      if (primary == s.code) primary = next.isEmpty ? null : next.first;
    } else {
      next.add(s.code);
      primary ??= s.code;
    }
    widget.onChanged(next, primary);
  }

  void _makePrimary(String code) {
    if (!widget.selected.contains(code)) return;
    widget.onChanged(List<String>.from(widget.selected), code);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final theme = Theme.of(context);
    final catalogAsync = ref.watch(specialtyCatalogProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Label always visible above the control — never placeholder-only.
        Text(l10n.specialtyFieldLabel, style: theme.textTheme.labelLarge),
        SizedBox(height: dimens.xs),
        Text(
          l10n.specialtyFieldHelper,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        SizedBox(height: dimens.sm),

        // ── The current selection, as removable chips ──────────────────────
        if (widget.selected.isNotEmpty)
          catalogAsync.maybeWhen(
            data: (catalog) => Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: Wrap(
                spacing: dimens.sm,
                runSpacing: dimens.xs,
                children: [
                  for (final code in widget.selected)
                    _SelectedSpecialtyChip(
                      label: _displayFor(catalog, code),
                      isPrimary: code == widget.primaryCode,
                      enabled: widget.enabled,
                      onMakePrimary: () => _makePrimary(code),
                      onRemove: () => _toggleByCode(catalog, code),
                    ),
                ],
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),

        // ── Search ─────────────────────────────────────────────────────────
        TextField(
          controller: _searchCtrl,
          enabled: widget.enabled,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: l10n.specialtySearchLabel,
            hintText: l10n.specialtySearchHint,
            prefixIcon: const Icon(Icons.search),
            errorText: widget.errorText,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        SizedBox(height: dimens.sm),

        // ── The catalogue ──────────────────────────────────────────────────
        catalogAsync.when(
          loading: () => Padding(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: const Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => _CatalogError(
            onRetry: () => ref.invalidate(specialtyCatalogProvider),
          ),
          data: (catalog) {
            final matches = catalog
                .where((s) => s.matches(_query))
                .toList(growable: false);
            if (matches.isEmpty) {
              return Padding(
                padding: EdgeInsetsDirectional.all(dimens.md),
                child: Text(
                  l10n.specialtyNoMatch(_query),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              );
            }
            // Bounded so the picker never becomes a 57-row wall on a small
            // screen; the search field is how you reach the rest.
            final shown = matches.take(_query.trim().isEmpty ? 8 : 20).toList();
            return Container(
              decoration: BoxDecoration(
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
              child: Column(
                children: [
                  for (final s in shown)
                    _SpecialtyOptionRow(
                      specialty: s,
                      query: _query,
                      isSelected: widget.selected.contains(s.code),
                      enabled: widget.enabled,
                      onTap: () => _toggle(s),
                    ),
                  if (matches.length > shown.length)
                    Padding(
                      padding: EdgeInsetsDirectional.all(dimens.sm),
                      child: Text(
                        l10n.specialtyMoreResults(
                          matches.length - shown.length,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  void _toggleByCode(List<Specialty> catalog, String code) {
    final match = catalog.where((s) => s.code == code);
    if (match.isNotEmpty) _toggle(match.first);
  }

  /// The regulated display name for a code. Falls back to the code itself rather
  /// than rendering an empty chip if the catalogue has not resolved yet.
  String _displayFor(List<Specialty> catalog, String code) {
    for (final s in catalog) {
      if (s.code == code) return s.display;
    }
    return code;
  }
}

/// One catalogue row. Title = the regulated display name; the sub-line is the
/// "also called …" alias hint (D7-40: Appendix III is a training list, so the
/// alias is often what the reader actually recognises).
class _SpecialtyOptionRow extends StatelessWidget {
  const _SpecialtyOptionRow({
    required this.specialty,
    required this.query,
    required this.isSelected,
    required this.enabled,
    required this.onTap,
  });

  final Specialty specialty;
  final String query;
  final bool isSelected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final hint = specialty.aliasHintFor(query);
    final l10n = AppLocalizations.of(context)!;

    return InkWell(
      onTap: enabled ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: dimens.sm,
          vertical: dimens.xs,
        ),
        child: Row(
          children: [
            // State is carried by an icon + the checkbox, never colour alone.
            Checkbox(
              value: isSelected,
              onChanged: enabled ? (_) => onTap() : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(specialty.display, style: theme.textTheme.bodyLarge),
                  if (hint != null)
                    Text(
                      l10n.specialtyAlsoCalled(hint),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  // A basic-science subject is holdable but not bookable — say
                  // so, rather than silently hiding it from a doctor who really
                  // holds it.
                  //
                  // INSIDE the Expanded column, not beside it: as a trailing
                  // non-flex sibling this unbounded Text was measured FIRST and
                  // took ~66dp off the regulated specialty NAME's column (~246
                  // → ~181dp), i.e. the identity yielded width to its own
                  // metadata. It belongs to the row, so it sits under the row.
                  if (!specialty.isBookable)
                    Text(
                      l10n.specialtyNotBookable,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A selected specialty. The star is a STATUS glyph — filled on the primary,
/// outlined otherwise — and the promote action is the chip BODY, which is a
/// ≥48dp target. Removing is the chip's own delete affordance.
class _SelectedSpecialtyChip extends StatelessWidget {
  const _SelectedSpecialtyChip({
    required this.label,
    required this.isPrimary,
    required this.enabled,
    required this.onMakePrimary,
    required this.onRemove,
  });

  final String label;
  final bool isPrimary;
  final bool enabled;
  final VoidCallback onMakePrimary;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final l10n = AppLocalizations.of(context)!;

    return InputChip(
      // PROMOTE IS THE CHIP BODY, not a button hidden in the avatar.
      //
      // It used to be an `IconButton` with `padding: zero` +
      // `VisualDensity.compact` + `BoxConstraints(24, 24)`, which together
      // collapsed the HIT region to 24dp square — half the QUAL-01 floor — and
      // it was the ONLY way to promote a specialty (the chip carried neither
      // `onPressed` nor `onSelected`), so there was no larger ancestor target to
      // fall back on. Growing that button is not an option: a chip cannot host a
      // 48dp control at all, because `_RenderChip.performLayout` asserts
      // `sizes.content >= boxSize.height` and a 48dp avatar throws during
      // layout — verified by running the picker's own widget tests.
      //
      // `RawChip` already wraps itself in a `_ChipRedirectingHitDetectionWidget`
      // with `minHeight: kMinInteractiveDimension` whenever the tap-target size
      // is `padded`, so the body IS a ≥48dp target. Pinned explicitly rather
      // than inherited, because `ThemeData` defaults it to `shrinkWrap` (40dp)
      // on the desktop/web targets.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onPressed: enabled && !isPrimary ? onMakePrimary : null,
      tooltip: isPrimary ? null : l10n.specialtyMakePrimary,
      // Being primary is a STATE, so the star is a status glyph. As an
      // IconButton it rendered on the primary chip with `onPressed: null` — a
      // visually near-identical DEAD control. Nothing is lost by demoting it:
      // the chip's own label already spells the state out ("… (primary)").
      avatar: Icon(isPrimary ? Icons.star : Icons.star_border, size: 18),
      label: Text(isPrimary ? l10n.specialtyPrimaryChip(label) : label),
      backgroundColor: isPrimary ? colors.accentSoft : null,
      onDeleted: enabled ? onRemove : null,
      deleteButtonTooltipMessage: l10n.specialtyRemove(label),
    );
  }
}

class _CatalogError extends StatelessWidget {
  const _CatalogError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.specialtyCatalogError,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SizedBox(height: dimens.sm),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.specialtyRetry),
          ),
        ],
      ),
    );
  }
}
