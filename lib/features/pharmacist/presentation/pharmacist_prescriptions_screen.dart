import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/pharmacy_prescriptions_list.dart';
import '../providers/pharmacy_prescriptions_provider.dart';

/// The pharmacist **Prescriptions tab** = "my dispensing work", status-filtered
/// (RX-04, D6-24; UI-SPEC §4 / approved composition `phase6-04-prescriptions-tab.html`).
/// Every script THIS pharmacy has CLAIMED (`api_get_pharmacy_prescriptions`, …0106) —
/// Pending surfaced first (the actionable work). A **Partially-filled** row's
/// **"Resume ›"** reopens the dispense screen where it was left (keyed by the script
/// id); an open-ended repeat shows "Dispensed n×" (D6-16). NO realtime (this is my
/// work, not the incoming queue); search is client-side over the loaded page.
/// Treatment B (Warm Depth list). Clones [LabResultsScreen].
class PharmacistPrescriptionsScreen extends ConsumerStatefulWidget {
  const PharmacistPrescriptionsScreen({super.key});

  @override
  ConsumerState<PharmacistPrescriptionsScreen> createState() =>
      _PharmacistPrescriptionsScreenState();
}

class _PharmacistPrescriptionsScreenState
    extends ConsumerState<PharmacistPrescriptionsScreen> {
  /// Pending is surfaced first (D6-24) — the default filter is the actionable work.
  PharmacyPrescriptionsFilter _filter = PharmacyPrescriptionsFilter.pending;
  final TextEditingController _searchCtl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final async = ref.watch(
      pharmacyPrescriptionsProvider(laneFilter: _filter.lane),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pharmacyRxTabTitle)),
      body: Column(
        children: [
          // Search (App-ID / drug / date) — filters the loaded page client-side.
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              dimens.md,
              dimens.md,
              dimens.md,
              dimens.sm,
            ),
            child: TextField(
              controller: _searchCtl,
              onChanged: (v) => setState(() => _search = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Symbols.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Symbols.close),
                        tooltip: l10n.commonClear,
                        onPressed: () {
                          _searchCtl.clear();
                          setState(() => _search = '');
                        },
                      ),
                hintText: l10n.pharmacyRxSearchHint,
              ),
            ),
          ),
          // Filter chips — Pending · Partially filled · Dispensed · Declined.
          _FilterChips(
            selected: _filter,
            onSelected: (f) => setState(() => _filter = f),
          ),
          SizedBox(height: dimens.sm),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(
                pharmacyPrescriptionsProvider(laneFilter: _filter.lane),
              ),
              child: async.when(
                loading: () => const _RxSkeleton(),
                error: (_, __) => _RxError(
                  onRetry: () => ref.invalidate(
                    pharmacyPrescriptionsProvider(laneFilter: _filter.lane),
                  ),
                ),
                data: (list) {
                  final rows = list.search(_search);
                  if (rows.isEmpty) {
                    return _RxEmpty(
                      filter: _filter,
                      searching: _search.trim().isNotEmpty,
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsetsDirectional.only(
                      start: dimens.md,
                      end: dimens.md,
                      bottom: dimens.xl,
                    ),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
                    itemBuilder: (context, i) => _RxRow(row: rows[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Filter chips (Pending · Partially filled · Dispensed · Declined) ────────────
class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onSelected});

  final PharmacyPrescriptionsFilter selected;
  final ValueChanged<PharmacyPrescriptionsFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    // Pending first (D6-24), then Partially filled / Dispensed / Declined.
    final options = <(PharmacyPrescriptionsFilter, String)>[
      (PharmacyPrescriptionsFilter.pending, l10n.pharmacyRxFilterPending),
      (PharmacyPrescriptionsFilter.partiallyFilled, l10n.pharmacyRxFilterPartial),
      (PharmacyPrescriptionsFilter.dispensed, l10n.pharmacyRxFilterDispensed),
      (PharmacyPrescriptionsFilter.declined, l10n.pharmacyRxFilterDeclined),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
        itemCount: options.length,
        separatorBuilder: (_, __) => SizedBox(width: dimens.sm),
        itemBuilder: (context, i) {
          final (value, label) = options[i];
          return ChoiceChip(
            label: Text(label),
            selected: selected == value,
            onSelected: (_) => onSelected(value),
          );
        },
      ),
    );
  }
}

// ── One prescription row — drug · App-ID · sub-line, then a footer carrying the
// status chip and (on a partial) the Resume affordance ────────────────────────
//
// The status chip and Resume used to sit BESIDE the content in a trailing
// Column. A Row measures its non-flex children at their intrinsic width first
// and hands the `Expanded` only the remainder, so that Column was served first:
// on a partially-filled row the "Partially filled" pill is ~125dp of a 296dp
// card, leaving the medication name ~163dp, where `maxLines: 2` + ellipsis then
// clipped the dose form off the end of a name like "Amoxicillin/clavulanate
// 625mg tablet". A drug name, its strength and its form are clinical content —
// they wrap, they are never truncated. Moving both affordances into a footer
// gives the name the full card width, which is the same collapsed shape the
// founder approved for AppointmentActionRow (content, then actions).
class _RxRow extends StatelessWidget {
  const _RxRow({required this.row});

  final PharmacyPrescriptionRow row;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final content = Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // No maxLines / no overflow — the full card width, wrapping at spaces.
          Text(
            row.drugLabel,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          SizedBox(height: dimens.xs),
          Text(
            _subLine(context, l10n),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.sm),
          // Status at the start, Resume at the end. A full-width Wrap rather
          // than a Row: at large text scales the two no longer fit on one line,
          // and a Wrap moves Resume to its own run instead of overflowing.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                _RxStatusChip(group: row.statusGroup),
                if (row.isResumable)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          l10n.pharmacyRxResume,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      Icon(Symbols.chevron_right,
                          size: 18, color: colors.primary),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    return Card(
      margin: EdgeInsetsDirectional.zero,
      clipBehavior: Clip.antiAlias,
      // Only a partially-filled row is tappable → resumes the dispense screen where
      // it was left (D6-12). Other rows are informational (corrections happen inside
      // the dispense record; a first fill starts from the detail).
      child: row.isResumable
          ? InkWell(
              onTap: () =>
                  context.push(RouteNames.pharmacistDispensePath(row.id)),
              child: content,
            )
          : content,
    );
  }

  String _subLine(BuildContext context, AppLocalizations l10n) {
    final parts = <String>[l10n.pharmacyRxAppIdShort(row.appIdLabel)];
    if (row.statusGroup == PharmacyPrescriptionStatusGroup.partiallyFilled &&
        row.dispenseQuantity != null) {
      // "8 of 14 tablets" — the balance-in-episode a Resume drops into (D6-12).
      final base = l10n.pharmacyRxPartialFill(
        _fmtQty(row.dispensedSoFar),
        _fmtQty(row.dispenseQuantity!),
      );
      final unit = row.dispenseUnit?.trim();
      parts.add((unit == null || unit.isEmpty) ? base : '$base $unit');
    } else if (row.isOpenEnded && row.dispenseCount > 0) {
      // Open-ended repeat script → the dispense COUNTER, not a balance (D6-16).
      parts.add(l10n.pharmacyDispenseDispensedCount(row.dispenseCount));
    } else {
      final d = row.effectiveDate;
      if (d != null) parts.add(AppDateFormat.of('d MMM yyyy').format(d.toLocal()));
    }
    return parts.join('  ·  ');
  }

  /// Drops a trailing `.0` so a whole quantity renders "14", not "14.0" (clinical
  /// precision — quantities are not locale-grouped, UI-SPEC Typography).
  static String _fmtQty(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

// ── Status chip → §2.6 tokens (never color-only: color + icon + label) ──────────
class _RxStatusChip extends StatelessWidget {
  const _RxStatusChip({required this.group});

  final PharmacyPrescriptionStatusGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final (Color fg, Color bg, IconData icon, String label) = switch (group) {
      PharmacyPrescriptionStatusGroup.pending => (
        colors.pending,
        colors.pendingBg,
        Symbols.schedule,
        l10n.pharmacyRxStatusPending,
      ),
      PharmacyPrescriptionStatusGroup.onHold => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.pause_circle,
        l10n.pharmacyRxStatusOnHold,
      ),
      PharmacyPrescriptionStatusGroup.partiallyFilled => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.hourglass_bottom,
        l10n.pharmacyRxStatusPartial,
      ),
      PharmacyPrescriptionStatusGroup.dispensed => (
        colors.labNormal,
        colors.labNormalBg,
        Symbols.verified,
        l10n.pharmacyRxStatusDispensed,
      ),
      PharmacyPrescriptionStatusGroup.declined => (
        colors.labCritical,
        colors.labCriticalBg,
        Symbols.cancel,
        l10n.pharmacyRxStatusDeclined,
      ),
    };

    return StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
  }
}

// ── P2 states ────────────────────────────────────────────────────────────────────
class _RxSkeleton extends StatelessWidget {
  const _RxSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListView.separated(
      padding: EdgeInsetsDirectional.all(dimens.md),
      itemCount: 6,
      separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
      itemBuilder: (_, __) => Container(
        height: 72,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          border: Border.all(color: colors.border),
        ),
      ),
    );
  }
}

class _RxEmpty extends StatelessWidget {
  const _RxEmpty({required this.filter, required this.searching});

  final PharmacyPrescriptionsFilter filter;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final (String title, String body) = switch ((searching, filter)) {
      (true, _) => (
        l10n.pharmacyRxSearchEmptyTitle,
        l10n.pharmacyRxSearchEmptyBody,
      ),
      (false, PharmacyPrescriptionsFilter.dispensed) => (
        l10n.pharmacyRxDispensedEmptyTitle,
        l10n.pharmacyRxDispensedEmptyBody,
      ),
      _ => (l10n.pharmacyRxEmptyTitle, l10n.pharmacyRxEmptyBody),
    };

    return ListView(
      // ListView (not Center) so pull-to-refresh works over the empty state.
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.medication, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
          child: Column(
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: dimens.sm),
              Text(
                body,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RxError extends StatelessWidget {
  const _RxError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
          child: Text(
            l10n.pharmacyRxError,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
          ),
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonal(
            onPressed: onRetry,
            child: Text(l10n.pharmacyRxRetry),
          ),
        ),
      ],
    );
  }
}
