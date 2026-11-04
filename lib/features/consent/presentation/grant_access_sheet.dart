import '../../../core/l10n/app_date_format.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/presentation/widgets/role_label.dart';
import '../data/consent_repository.dart';
import '../domain/consent_grant.dart';
import '../domain/grantee_search_result.dart';
import '../providers/consent_list_provider.dart';
import '../providers/grantee_search_provider.dart';

/// The patient-initiated grant flow (Plans 02-10/02-11 — the SC3/CR-02 gap
/// closure): a `radiusLg` bottom sheet walking **target → scope → optional
/// expiry → confirm** (02-UI-SPEC §A3, Treatment B Warm Depth).
///
/// The TARGET step is built strictly to the founder-approved **Variant A ·
/// "Directory search"** Locked Composition (02-UI-SPEC.md amendment,
/// 2026-07-03): a segmented Doctor & staff | Facility toggle, a ~350 ms
/// debounced search field (provider queries client-gated at >= 3 chars,
/// mirroring the server's `query_too_short` rule), selectable result rows
/// (avatar initials + display name + localized role/facility-type sublabel),
/// and a 52 dp Continue that enables ONLY with a selection. **Free text is
/// never submittable** (T-02-65) — the tapped row IS the
/// [GranteeSearchResult], and its concrete id threads into
/// `ConsentListNotifier.grant()` as `granteeUserId`/`granteeFacilityId`, so
/// `api_grant_consent` always receives a real grantee (never the CR-02
/// inert NULL-grantee row).
///
/// The scope step is SINGLE-select ([RadioGroup], IN-04): whole record OR
/// exactly one category — per-single-record grants are out of scope (D2-12).
/// The expiry step is skippable (null = no expiry); a picked date lands in
/// `consents.expires_at` via `p_expires_at`. The confirm step re-displays the
/// RESOLVED selection before the terminal action (the T-02-64/T-02-66
/// wrong-person mitigation). Outcome states (queued-offline banner, action
/// error) render on the consent list itself after the sheet closes.
class GrantAccessSheet extends ConsumerStatefulWidget {
  const GrantAccessSheet({super.key});

  /// Opens the sheet with the locked `radiusLg` top corners.
  static Future<void> show(BuildContext context) {
    final dimens = context.wumiDimens;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusLg),
        ),
      ),
      builder: (_) => const GrantAccessSheet(),
    );
  }

  @override
  ConsumerState<GrantAccessSheet> createState() => _GrantAccessSheetState();
}

class _GrantAccessSheetState extends ConsumerState<GrantAccessSheet> {
  /// The locked Variant A debounce (~350 ms).
  static const Duration _kDebounce = Duration(milliseconds: 350);

  /// Client-side minimum for PROVIDER name queries — mirrors the server's
  /// `query_too_short` gate (T-02-60) so a short query never even fires.
  static const int _kMinProviderQueryChars = 3;

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  int _step = 0;
  ConsentGranteeType _segment = ConsentGranteeType.provider;
  GranteeSearchResult? _selection;
  ConsentScope? _scope;
  ConsentCategory? _category;
  DateTime? _expiresAt;
  bool _submitting = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ── Target-step search (locked Variant A) ─────────────────────────────

  /// Facility queries need only be non-empty (the locked row's "facility
  /// name filter"); provider queries need >= 3 chars.
  int get _minChars => _segment == ConsentGranteeType.provider
      ? _kMinProviderQueryChars
      : 1;

  void _onQueryChanged(String raw) {
    _debounce?.cancel();
    final query = raw.trim();
    if (query.length < _minChars) {
      ref.read(granteeSearchProvider.notifier).clear();
      return;
    }
    _debounce = Timer(_kDebounce, () => _runSearch(query));
  }

  void _runSearch(String query) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    // Deliberately not awaited — results land in granteeSearchProvider.
    unawaited(ref.read(granteeSearchProvider.notifier).search(
          query: query,
          type: _segment,
          errorMessage: l10n.consentActionError,
          rateLimitedMessage: l10n.consentGranteeSearchRateLimited,
        ));
  }

  void _onSegmentChanged(Set<ConsentGranteeType> selected) {
    final segment = selected.single;
    if (segment == _segment) return;
    setState(() {
      _segment = segment;
      // Locked Variant A: switching segments CLEARS the selection and
      // re-targets the same field (the current query re-fires under the new
      // type if it passes that type's minimum).
      _selection = null;
    });
    _onQueryChanged(_searchController.text);
  }

  // ── Step flow ─────────────────────────────────────────────────────────

  bool get _canContinue => switch (_step) {
        0 => _selection != null,
        1 => _scope == ConsentScope.whole ||
            (_scope == ConsentScope.category && _category != null),
        _ => true,
      };

  void _next() => setState(() => _step += 1);

  void _back() => setState(() => _step -= 1);

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final tomorrow =
        DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiresAt ?? tomorrow,
      // Future dates only (an already-lapsed grant would be inert).
      firstDate: tomorrow,
      lastDate: DateTime(now.year + 5, now.month, now.day),
    );
    if (picked == null || !mounted) return;
    setState(() => _expiresAt = picked);
  }

  Future<void> _confirmGrant() async {
    final selection = _selection;
    final scope = _scope;
    if (selection == null || scope == null) return; // gated upstream
    final l10n = AppLocalizations.of(context)!;

    setState(() => _submitting = true);
    // grant() never throws — failure/queued outcomes land in the consent
    // list's own actionError/queuedOffline banners after the sheet closes.
    await ref.read(consentListProvider.notifier).grant(
          granteeType: selection.type,
          granteeUserId: selection.type == ConsentGranteeType.provider
              ? selection.id
              : null,
          granteeFacilityId: selection.type == ConsentGranteeType.facility
              ? selection.id
              : null,
          scope: scope,
          category: scope == ConsentScope.category ? _category : null,
          expiresAt: _expiresAt,
          errorMessage: l10n.consentActionError,
        );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    // Keep the search state alive for the whole sheet lifetime (so going
    // back to the target step re-shows the results + selection).
    ref.watch(granteeSearchProvider);
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    return Padding(
      // Lift the sheet above the keyboard while searching.
      padding: EdgeInsetsDirectional.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: AnimatedSwitcher(
            // Locked motion budget: sub-300 ms ease-out, reduced-motion
            // honored (GPU-only fade — no layout-thrashing slide).
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 250),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut,
            child: KeyedSubtree(
              key: ValueKey<int>(_step),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StepHeader(
                    title: switch (_step) {
                      0 => l10n.consentGrantFlowTargetStep,
                      1 => l10n.consentGrantFlowScopeStep,
                      2 => l10n.consentGrantFlowExpiryStep,
                      _ => l10n.consentGrantFlowConfirmStep,
                    },
                    onBack: _step > 0 && !_submitting ? _back : null,
                    backTooltip: l10n.consentGrantBack,
                  ),
                  SizedBox(height: dimens.md),
                  switch (_step) {
                    0 => _buildTargetStep(context, l10n),
                    1 => _buildScopeStep(context, l10n),
                    2 => _buildExpiryStep(context, l10n),
                    _ => _buildConfirmStep(context, l10n),
                  },
                  SizedBox(height: dimens.lg),
                  if (_step < 3)
                    SizedBox(
                      height: 52, // locked 52 dp primary CTA
                      child: FilledButton(
                        onPressed: _canContinue ? _next : null,
                        child: Text(l10n.consentGrantContinue),
                      ),
                    )
                  else
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: _submitting ? null : _confirmGrant,
                        child: _submitting
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(l10n.consentGrantCta),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Step 1: target (locked Variant A "Directory search") ─────────────

  Widget _buildTargetStep(BuildContext context, AppLocalizations l10n) {
    final dimens = context.wumiDimens;
    final searchState = ref.watch(granteeSearchProvider);
    final query = _searchController.text.trim();
    final gatePassed = query.length >= _minChars;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<ConsentGranteeType>(
          segments: [
            ButtonSegment(
              value: ConsentGranteeType.provider,
              label: Text(l10n.consentGrantSegmentProviders),
              icon: const Icon(Symbols.stethoscope),
            ),
            ButtonSegment(
              value: ConsentGranteeType.facility,
              label: Text(l10n.consentGrantSegmentFacilities),
              icon: const Icon(Symbols.local_hospital),
            ),
          ],
          selected: {_segment},
          onSelectionChanged: _onSegmentChanged,
        ),
        SizedBox(height: dimens.md),
        TextField(
          controller: _searchController,
          onChanged: _onQueryChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: l10n.consentGranteeSearchLabel,
            helperText: _segment == ConsentGranteeType.provider
                ? l10n.consentGranteeSearchMinCharsHelper
                : l10n.consentGranteeSearchFacilityHelper,
            prefixIcon: const Icon(Symbols.search),
            // Locked P2 "searching" state: inline progress IN the field.
            suffixIcon: searchState.isLoading
                ? const Padding(
                    padding: EdgeInsetsDirectional.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
        ),
        SizedBox(height: dimens.md),
        switch (searchState) {
          AsyncValue(:final error?) => _SearchError(
              message: error is ConsentException
                  ? error.message
                  : l10n.consentActionError,
              retryLabel: l10n.consentGranteeSearchRetry,
              onRetry: gatePassed ? () => _runSearch(query) : null,
            ),
          AsyncValue(:final value?) when gatePassed && value.isEmpty &&
                  !searchState.isLoading =>
            Padding(
              padding: EdgeInsetsDirectional.all(dimens.sm),
              child: Text(
                l10n.consentGranteeSearchEmpty,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: context.wumiColors.textSecondary,
                    ),
              ),
            ),
          AsyncValue(:final value?) when gatePassed => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final result in value)
                  Padding(
                    padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
                    child: _GranteeResultRow(
                      result: result,
                      selected: _selection?.id == result.id &&
                          _selection?.type == result.type,
                      sublabel: _localizedSublabel(l10n, result),
                      onTap: () => setState(() => _selection = result),
                    ),
                  ),
              ],
            ),
          _ => const SizedBox.shrink(),
        },
      ],
    );
  }

  /// Localizes the raw sublabel token the server projects — the role token
  /// for providers ([roleLabel], the shared 9-role mapper), the
  /// facility-type token for facilities (unknown tokens render as-is:
  /// the type vocabulary hardens in Phase 8).
  String? _localizedSublabel(AppLocalizations l10n, GranteeSearchResult result) {
    final raw = result.sublabel;
    if (raw == null) return null;
    return switch (result.type) {
      ConsentGranteeType.provider => roleLabel(l10n, raw),
      ConsentGranteeType.facility => switch (raw) {
          'hospital' => l10n.facilityTypeHospital,
          'clinic' => l10n.facilityTypeClinic,
          'lab' => l10n.facilityTypeLab,
          'pharmacy' => l10n.facilityTypePharmacy,
          _ => raw,
        },
    };
  }

  // ── Step 2: scope (single-select, IN-04) ──────────────────────────────

  Widget _buildScopeStep(BuildContext context, AppLocalizations l10n) {
    final dimens = context.wumiDimens;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // RadioGroup is the non-deprecated post-Flutter-3.32 API (the
        // security_settings_screen.dart convention): the group's value +
        // change handler live on the ancestor; each RadioListTile only
        // declares its own value. SINGLE-select by construction — the
        // server's consents.category is a single column (IN-04), so
        // multi-select checkboxes would misrepresent the contract.
        RadioGroup<ConsentScope>(
          groupValue: _scope,
          onChanged: (scope) => setState(() {
            _scope = scope;
            if (scope != ConsentScope.category) _category = null;
          }),
          child: Column(
            children: [
              RadioListTile<ConsentScope>(
                value: ConsentScope.whole,
                title: Text(l10n.consentScopeWhole),
                secondary: const Icon(Symbols.folder_shared),
              ),
              RadioListTile<ConsentScope>(
                value: ConsentScope.category,
                title: Text(l10n.consentScopeCategoryOption),
                secondary: const Icon(Symbols.category),
              ),
            ],
          ),
        ),
        if (_scope == ConsentScope.category)
          Padding(
            padding: EdgeInsetsDirectional.only(start: dimens.lg),
            child: RadioGroup<ConsentCategory>(
              groupValue: _category,
              onChanged: (category) => setState(() => _category = category),
              child: Column(
                children: [
                  RadioListTile<ConsentCategory>(
                    value: ConsentCategory.labs,
                    title: Text(l10n.consentCategoryLabs),
                    secondary: const Icon(Symbols.science),
                  ),
                  RadioListTile<ConsentCategory>(
                    value: ConsentCategory.prescriptions,
                    title: Text(l10n.consentCategoryPrescriptions),
                    secondary: const Icon(Symbols.medication),
                  ),
                  RadioListTile<ConsentCategory>(
                    value: ConsentCategory.encounters,
                    title: Text(l10n.consentCategoryEncounters),
                    secondary: const Icon(Symbols.description),
                  ),
                  RadioListTile<ConsentCategory>(
                    value: ConsentCategory.imaging,
                    title: Text(l10n.consentCategoryImaging),
                    secondary: const Icon(Symbols.image),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ── Step 3: optional expiry (skippable — null = no expiry) ────────────

  Widget _buildExpiryStep(BuildContext context, AppLocalizations l10n) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final expiresAt = _expiresAt;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsetsDirectional.all(dimens.md),
          decoration: BoxDecoration(
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(dimens.radiusMd),
          ),
          child: Row(
            children: [
              Icon(Symbols.schedule, size: 20, color: colors.textSecondary),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  expiresAt == null
                      ? l10n.consentGrantNoExpiry
                      : AppDateFormat.of('d MMM yyyy').format(expiresAt),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              if (expiresAt != null)
                IconButton(
                  tooltip: l10n.consentGrantClearExpiry,
                  icon: const Icon(Symbols.close),
                  onPressed: () => setState(() => _expiresAt = null),
                ),
            ],
          ),
        ),
        SizedBox(height: dimens.md),
        SizedBox(
          height: 48,
          child: OutlinedButton.icon(
            onPressed: _pickExpiry,
            icon: const Icon(Symbols.calendar_month),
            label: Text(l10n.consentGrantFlowExpiryPicker),
          ),
        ),
      ],
    );
  }

  // ── Step 4: confirm (re-displays the RESOLVED selection, T-02-66) ─────

  Widget _buildConfirmStep(BuildContext context, AppLocalizations l10n) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final selection = _selection;
    if (selection == null) return const SizedBox.shrink();

    final scopeLabel = _scope == ConsentScope.whole
        ? l10n.consentScopeWhole
        : switch (_category) {
            ConsentCategory.labs => l10n.consentCategoryLabs,
            ConsentCategory.prescriptions => l10n.consentCategoryPrescriptions,
            ConsentCategory.encounters => l10n.consentCategoryEncounters,
            ConsentCategory.imaging => l10n.consentCategoryImaging,
            null => l10n.consentScopeWhole,
          };
    final sublabel = _localizedSublabel(l10n, selection);
    final expiresAt = _expiresAt;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ConfirmRow(
            icon: selection.type == ConsentGranteeType.provider
                ? Symbols.stethoscope
                : Symbols.local_hospital,
            label: l10n.consentGrantConfirmTarget,
            value: selection.label,
            detail: sublabel,
          ),
          SizedBox(height: dimens.md),
          _ConfirmRow(
            icon: Symbols.folder_shared,
            label: l10n.consentGrantConfirmScope,
            value: scopeLabel,
          ),
          SizedBox(height: dimens.md),
          _ConfirmRow(
            icon: Symbols.schedule,
            label: l10n.consentGrantConfirmExpiry,
            value: expiresAt == null
                ? l10n.consentGrantNoExpiry
                : AppDateFormat.of('d MMM yyyy').format(expiresAt),
          ),
        ],
      ),
    );
  }
}

/// Step title + the optional step-back affordance.
class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.title,
    required this.backTooltip,
    this.onBack,
  });

  final String title;
  final String backTooltip;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Row(
      children: [
        if (onBack != null) ...[
          IconButton(
            tooltip: backTooltip,
            icon: const BackButtonIcon(),
            onPressed: onBack,
          ),
          SizedBox(width: dimens.xs),
        ],
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
      ],
    );
  }
}

/// One selectable directory row — the locked Variant A selection language:
/// avatar initials + display name + localized sublabel; selected = filled
/// check_circle + `accentSoft` fill + `primary` border. Tapping the row IS
/// the grantee resolution (free text is never submittable).
class _GranteeResultRow extends StatelessWidget {
  const _GranteeResultRow({
    required this.result,
    required this.selected,
    required this.sublabel,
    required this.onTap,
  });

  /// Width of the always-present trailing selection slot — the Material default
  /// [Icon] size, so the reserved gap exactly matches the check that fills it.
  static const double _kSelectionSlotWidth = 24;

  final GranteeSearchResult result;
  final bool selected;
  final String? sublabel;
  final VoidCallback onTap;

  String get _initials {
    final parts = result.label
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    final letters = parts.take(2).map((s) => s[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      button: true,
      selected: selected,
      label: selected ? l10n.consentGranteeSelectedSemantics(result.label) : null,
      // A Material ink splash is painted in the nearest Material's ink layer,
      // which sits BELOW that Material's child — so the opaque `accentSoft` fill
      // a plain Container painted swallowed the ripple on every re-tap of an
      // already-selected row. `Ink` puts the fill INTO the ink layer instead, so
      // the splash (added later) lands on top of it. The Material is LOCAL
      // rather than the sheet's own so the ink stays inside this row instead of
      // being painted across the scrolling sheet.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: selected ? colors.accentSoft : null,
              border: Border.all(
                color: selected ? colors.primary : colors.border,
                width: selected ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(dimens.radiusMd),
            ),
            // 56 >= the 48 dp minimum tap target (QUAL-01).
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: EdgeInsetsDirectional.symmetric(
                  horizontal: dimens.md,
                  vertical: dimens.sm,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: colors.accentSoft,
                      child: Text(
                        _initials,
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: colors.primary),
                      ),
                    ),
                    SizedBox(width: dimens.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            result.label,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (sublabel != null)
                            Text(
                              sublabel!,
                              // DF-124, and note the condition: one `Text`
                              // serves BOTH row states, but only the SELECTED
                              // one is painted on `accentSoft` (the `Ink`
                              // above). `textSecondary` there measures
                              // 4.34 / 4.40 / 4.25 across the three light
                              // themes — under the 4.5 AA floor — so selected
                              // rows inherit the default TextTheme ink
                              // (`textPrimary`, 12.27 / 13.40 / 12.07).
                              //
                              // UNSELECTED rows sit on plain `surface`, where
                              // `textSecondary` measures 4.86 and is correct,
                              // so they KEEP the muted register. Dropping it
                              // there too would flatten the name/sublabel
                              // hierarchy on every row of a search result for
                              // no accessibility gain — a change wider than the
                              // contrast decision that motivated it.
                              //
                              // The override is gated on the SAME `selected`
                              // flag that fills the Ink, so `textSecondary` can
                              // never paint on `accentSoft`. That is the shape
                              // `_ThreadNode` documents, and it is why this
                              // class carries a `wcag_audit.py` ALLOWLIST entry:
                              // the two tokens co-occur in the source but never
                              // meet on screen.
                              style: selected
                                  ? Theme.of(context).textTheme.bodySmall
                                  : Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: colors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(width: dimens.sm),
                    // The check slot is reserved UNCONDITIONALLY. Rendered only
                    // `if (selected)`, the 24dp icon appeared at the instant of
                    // the tap and took 24dp away from the Expanded name column,
                    // re-wrapping the grantee's name under the user's finger —
                    // and the name is the identity the whole T-02-64 wrong-person
                    // mitigation rests on, so it must not move when it is chosen.
                    SizedBox(
                      width: _kSelectionSlotWidth,
                      child: selected
                          ? Icon(
                              Icons.check_circle,
                              size: _kSelectionSlotWidth,
                              color: colors.primary,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The P2 problem+fix error state for a failed directory search — never a
/// dead end (message + Retry).
class _SearchError extends StatelessWidget {
  const _SearchError({
    required this.message,
    required this.retryLabel,
    this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsetsDirectional.all(dimens.md),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, size: 20, color: colors.labCritical),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: colors.labCritical),
                  ),
                ),
              ],
            ),
            if (onRetry != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onRetry,
                  child: Text(retryLabel),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One labeled confirm-step row (label caption + resolved value + optional
/// sublabel detail — the T-02-64 collision disambiguator re-displayed).
class _ConfirmRow extends StatelessWidget {
  const _ConfirmRow({
    required this.icon,
    required this.label,
    required this.value,
    this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: colors.textSecondary),
        SizedBox(width: dimens.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
              Text(value, style: Theme.of(context).textTheme.bodyLarge),
              if (detail != null)
                Text(
                  detail!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
