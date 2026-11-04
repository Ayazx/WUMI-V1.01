import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../core/widgets/clinical_form_scaffold.dart';
import '../../../../core/widgets/priority_chip.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../auth/providers/auth_state_provider.dart';
import '../data/order_repository.dart';
import '../domain/service_order.dart';
import '../providers/order_provider.dart';
import 'widgets/test_picker.dart';

/// The order-tests screen (LAB-01, approved composition ⑦) — Treatment **A · Calm
/// Clinical** (flat), a single-scroll sectioned form on the shared
/// [ClinicalFormScaffold]: a search-first coded LOINC picker whose picks build a
/// persistent "Selected (n)" list → priority chips → 🔒 clinical reason → the
/// DF-46 patient-fulfillable toggle; the sticky CTA reflects the count. Placing an
/// order derives ownership server-side FROM the in-progress encounter. Tokens-only,
/// light + dark AA.
class OrderTestScreen extends ConsumerWidget {
  const OrderTestScreen({
    super.key,
    required this.encounterId,
    this.partOfEncounterId,
  });

  /// The in-progress encounter the order attaches to (the RPC derives the
  /// patient/facility FROM it; the order can only be placed while it is in-progress).
  final String encounterId;

  /// The D4-35 care-thread link — non-null when this order was reached "Order a
  /// test FROM a visit"; threaded silently so the order joins that visit's thread.
  final String? partOfEncounterId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final args = (
      encounterId: encounterId,
      partOfEncounterId: partOfEncounterId,
    );
    final state = ref.watch(orderProvider(args));
    final notifier = ref.read(orderProvider(args).notifier);

    // Surface a write failure as a SnackBar (the selection is always kept).
    ref.listen(orderProvider(args), (prev, next) {
      if (next.actionError != null && next.actionError != prev?.actionError) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(_errorMessage(l10n, next.actionError!))),
          );
      }
    });

    return Scaffold(
      // The subtitle is the FIRST LINE OF THE BODY, not an `AppBar.bottom`. It
      // used to be a `PreferredSize(Size.fromHeight(0))` wrapping real,
      // non-empty text: Scaffold constrains the whole AppBar to
      // `toolbarHeight + bottomHeight`, and `bottom` is laid out as a non-flex
      // Column child AHEAD of the Flexible toolbar — so the subtitle took ~21dp
      // out of a 56dp budget and squashed the toolbar to 35dp, dragging the back
      // button's tap target to 48x35 (measured) against the QUAL-01 48dp floor.
      // The scaffold's own `header` slot gives it the full body width and needs
      // no declared height at all.
      appBar: AppBar(title: Text(l10n.orderTitle)),
      body: SafeArea(
        child: ClinicalFormScaffold(
          submitting: state.submitting,
          submitEnabled: state.selected.isNotEmpty,
          submitLabel: l10n.orderPlaceCta(state.selected.length),
          submitIcon: Symbols.labs,
          onSubmit: () => _placeOrders(context, ref, args),
          header: Text(
            l10n.orderSubtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.wumiColors.textSecondary,
            ),
          ),
          sections: [
            // 1 · Tests (search-first coded LOINC + persistent multi-select)
            ClinicalFormSection(
              title: l10n.orderSectionTests,
              children: [
                TestPicker(
                  selected: state.selected,
                  onAdd: notifier.addTest,
                  onRemove: notifier.removeTest,
                ),
              ],
            ),
            // 2 · Priority (D3-33 severity chips — color + icon + text)
            ClinicalFormSection(
              title: l10n.orderSectionPriority,
              children: [
                _PriorityChips(
                  selected: state.priority,
                  onSelect: notifier.setPriority,
                ),
              ],
            ),
            // 3 · Clinical reason (encrypted 🔒) + the patient-fulfillable toggle
            ClinicalFormSection(
              title: l10n.orderSectionReason,
              leadingIcon: Symbols.lock,
              children: [
                TextField(
                  minLines: 1,
                  maxLines: 3,
                  onChanged: notifier.setReason,
                  decoration: InputDecoration(hintText: l10n.orderReasonHint),
                ),
                SizedBox(height: context.wumiDimens.md),
                _PatientFulfillToggle(
                  value: state.patientFulfillable,
                  onChanged: notifier.setPatientFulfillable,
                ),
              ],
            ),
            // 4 · Order visibility (D5-01 — All labs / Specific labs)
            ClinicalFormSection(
              title: l10n.orderSectionVisibility,
              leadingIcon: Symbols.visibility,
              children: [
                _VisibilitySelector(
                  scope: state.visibilityScope,
                  onScope: notifier.setVisibilityScope,
                  labs: state.availableLabs,
                  labsLoading: state.labsLoading,
                  selectedIds: state.targetFacilityIds,
                  onToggle: notifier.toggleTargetFacility,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _placeOrders(
    BuildContext context,
    WidgetRef ref,
    OrderArgs args,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    // Mirror the provider's effective-scope rule (a 'named' pick with no labs
    // chosen is placed as 'global') so the toast matches what was actually placed.
    final s = ref.read(orderProvider(args));
    final placedNamed =
        s.visibilityScope == 'named' && s.targetFacilityIds.isNotEmpty;
    final ok = await ref.read(orderProvider(args).notifier).placeOrders();
    if (!context.mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              placedNamed ? l10n.orderPlacedNamedToast : l10n.orderPlacedToast,
            ),
          ),
        );
      // GUARDED. `/clinician/encounter/:id/order` is a TOP-LEVEL route and the
      // debug jump menu enters it with `context.go`, so the stack can be ONE page
      // deep — and in go_router 17.3.0 `context.pop()` on an empty back stack
      // THROWS `GoError('There is nothing to pop')` rather than failing quietly.
      // The orders are placed by this point, so the form is a dead end: fall back
      // to the actor's own home. Role-RESOLVED, never a hardcoded `/doctor/...`:
      // this screen is reached by doctor AND nurse, and a path a role does not own
      // is rewritten mid-flight by the router's redirect (the DF-133/DF-134
      // mechanism `roleHomePath` exists to prevent).
      if (context.canPop()) {
        context.pop();
      } else {
        final role = ref.read(authStateProvider).value?.role;
        context.go(role == null ? RouteNames.login : roleHomePath(role));
      }
    }
  }

  String _errorMessage(AppLocalizations l10n, OrderErrorKind kind) =>
      switch (kind) {
        OrderErrorKind.offline => l10n.orderErrorOffline,
        OrderErrorKind.locked => l10n.orderErrorLocked,
        OrderErrorKind.notFound => l10n.orderErrorNotFound,
        OrderErrorKind.permissionDenied => l10n.orderErrorPermission,
        OrderErrorKind.generic => l10n.orderErrorGeneric,
      };
}

/// The priority control (D4-20 / D3-33) — three severity chips (Routine slate ·
/// Urgent amber · STAT red), each color + icon + text (never color-only). The
/// selected chip is filled with a faint severity tint + a thicker severity border
/// (the AA-safe status-chip pairing: severity fg on its own light tint).
class _PriorityChips extends StatelessWidget {
  const _PriorityChips({required this.selected, required this.onSelect});

  final OrderPriority selected;
  final ValueChanged<OrderPriority> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final specs = <(OrderPriority, Color, IconData, String)>[
      (
        OrderPriority.routine,
        colors.pending,
        Symbols.schedule,
        l10n.orderPriorityRoutine,
      ),
      (
        OrderPriority.urgent,
        colors.labAbnormal,
        Symbols.priority_high,
        l10n.orderPriorityUrgent,
      ),
      (
        OrderPriority.stat,
        colors.labCritical,
        Symbols.error,
        l10n.orderPriorityStat,
      ),
    ];

    return Row(
      children: [
        for (final (priority, color, icon, label) in specs) ...[
          Expanded(
            child: SelectablePriorityChip(
              color: color,
              icon: icon,
              label: label,
              isSelected: selected == priority,
              onTap: () => onSelect(priority),
            ),
          ),
          if (priority != OrderPriority.stat) SizedBox(width: dimens.sm),
        ],
      ],
    );
  }
}

// The selectable priority chip moved VERBATIM to the shared
// `SelectablePriorityChip` (core/widgets/priority_chip.dart) — D7-34 / DF-90.
// `_PriorityChips` (PLURAL, above) is a DIFFERENT widget and stays here.

/// The DF-46 patient-fulfillable toggle (composition ⑦) — an `accentSoft` card
/// with a switch: "Ask the patient to provide this" / "Shows in their timeline to
/// fulfil". When on, the order surfaces in the patient's timeline as an actionable
/// item they fulfil (upload) into this visit.
class _PatientFulfillToggle extends StatelessWidget {
  const _PatientFulfillToggle({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.sm,
        top: dimens.xs,
        bottom: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.orderPatientFulfillTitle,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  l10n.orderPatientFulfillSubtitle,
                  // The default `onSurface` ink, not `textSecondary`: this
                  // subtitle sits on the card's `accentSoft` fill, and that
                  // pair measures 4.34 / 4.40 / 4.25 in the three light themes
                  // — under the 4.5 floor. `onSurface` on the same fill is
                  // 11.58 at worst. `bodySmall` still reads as a subtitle
                  // through its SIZE; only the ink changed, so the tinted card
                  // is unaffected.
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// The D5-01 order-visibility selector — "All labs (global)" [default] vs
/// "Specific labs" (named), and when named a multi-select of active lab facilities
/// (via `api_list_lab_facilities`). Company/area grouping is deferred (DF-68) — not
/// offered here (no fake picker). Tokens-only, light + dark AA.
class _VisibilitySelector extends StatelessWidget {
  const _VisibilitySelector({
    required this.scope,
    required this.onScope,
    required this.labs,
    required this.labsLoading,
    required this.selectedIds,
    required this.onToggle,
  });

  final String scope;
  final ValueChanged<String> onScope;
  final List<LabFacilityOption>? labs;
  final bool labsLoading;
  final List<String> selectedIds;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final named = scope == 'named';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SelectablePriorityChip(
                color: colors.primary,
                icon: Symbols.public,
                label: l10n.orderVisibilityGlobal,
                isSelected: !named,
                onTap: () => onScope('global'),
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: SelectablePriorityChip(
                color: colors.primary,
                icon: Symbols.pin_drop,
                label: l10n.orderVisibilityNamed,
                isSelected: named,
                onTap: () => onScope('named'),
              ),
            ),
          ],
        ),
        if (named) ...[
          SizedBox(height: dimens.md),
          if (labsLoading)
            Padding(
              padding: EdgeInsetsDirectional.all(dimens.sm),
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if ((labs ?? const []).isEmpty)
            Text(
              l10n.orderVisibilityNoLabs,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            )
          else
            Wrap(
              spacing: dimens.sm,
              runSpacing: dimens.xs,
              children: [
                for (final lab in labs!)
                  FilterChip(
                    label: Text(lab.name),
                    selected: selectedIds.contains(lab.id),
                    onSelected: (_) => onToggle(lab.id),
                  ),
              ],
            ),
          SizedBox(height: dimens.xs),
          Text(
            l10n.orderVisibilityHint,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

// The visibility chip was a BODY-IDENTICAL twin of `SelectablePriorityChip` and
// is deleted too (same sweep, second pass). Its tree was line-for-line the shared
// widget's — InkWell > Container(minHeight 48, sm padding, selected border) >
// Row.center[Icon(16), SizedBox(xs), Flexible(Text, ellipsis)] — differing in
// exactly ONE thing: it painted a raw `colors.primary.withValues(alpha: 0.12)`
// selected fill instead of going through `statusTintBg`. That difference IS the
// defect, not a reason to keep the copy: it made this the one selectable chip in
// the app outside the centralized mode-adaptive dark treatment, so the DF-71 fix
// did not reach it and a future one would not either. It survived the D7-34 /
// DF-90 consolidation for the documented reason — a NAME-based `PriorityChip`
// grep walks straight past `_VisibilityChip`. Probe duplicates by the BODY of
// `build()`, never by the class name (ENGINEERING.md §2 principle 8, memory
// `reusable-widgets-shared`).
