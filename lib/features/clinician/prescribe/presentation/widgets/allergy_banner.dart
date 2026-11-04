import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';

/// The PASSIVE allergies banner (composition ⑧, D4-26) — always shown at the top of
/// the prescribe form when the patient has allergies on file. Amber (`labAbnormal`
/// on its tint) + icon + text (never color-only, DESIGN-SYSTEM §2.6). Lists the
/// allergen substances so the prescriber sees them before picking a drug.
class AllergyPassiveBanner extends StatelessWidget {
  const AllergyPassiveBanner({super.key, required this.allergens});

  final List<String> allergens;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    if (allergens.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labAbnormal,
          lightTint: colors.labAbnormalBg,
        ),
        border: statusTintBorder(context, colors.labAbnormal),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.warning_amber, size: 18, color: colors.labAbnormal),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              l10n.prescribeAllergiesOnFile(allergens.join(', ')),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.labAbnormal,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The LOADING caution banner (D4-26 fail-open fix) — shown at the top of the
/// prescribe form WHILE the patient's allergy summary is still loading. It is an
/// honest "not checked yet" state (never "no known allergies"), so a prescriber is
/// never misled into thinking the record is clear before it has loaded. Neutral
/// (secondary) register + a spinner + text.
class AllergyCheckingBanner extends StatelessWidget {
  const AllergyCheckingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.pending,
          lightTint: colors.pendingBg,
        ),
        border: statusTintBorder(context, colors.pending),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.pending,
            ),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              l10n.prescribeAllergyCheckPending,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.pending,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The BLOCKING allergy-load error banner (D4-26 fail-open fix) — shown when the
/// patient's allergy summary FAILED to load. Prescribing is unsafe without the
/// allergy list, so the CTA stays disabled and this banner offers a Retry. Red
/// (`labCritical` on its tint + border) + icon + text — never color-only.
class AllergyLoadErrorBanner extends StatelessWidget {
  const AllergyLoadErrorBanner({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labCritical,
          lightTint: colors.labCriticalBg,
        ),
        border: Border.all(color: colors.labCritical),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Symbols.error, size: 18, color: colors.labCritical),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              l10n.prescribeAllergyCheckFailed,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.labCritical,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SizedBox(width: dimens.sm),
          TextButton(
            onPressed: onRetry,
            child: Text(l10n.prescribeAllergyCheckRetry),
          ),
        ],
      ),
    );
  }
}

/// The ACTIVE allergy-match alert (composition ⑧, D4-26) — shown inline below the
/// picked medicine when it may react with one of the patient's allergies. Red
/// (`labCritical` on its tint + a `labCritical` border) + icon + text. Its presence
/// gates the Prescribe CTA behind the recorded override checkbox.
class AllergyMatchAlert extends StatelessWidget {
  const AllergyMatchAlert({super.key, required this.matched});

  final List<String> matched;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    if (matched.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: EdgeInsetsDirectional.only(top: dimens.sm),
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labCritical,
          lightTint: colors.labCriticalBg,
        ),
        border: Border.all(color: colors.labCritical),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.warning, size: 18, color: colors.labCritical),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              l10n.prescribeAllergyMatch(matched.join(', ')),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.labCritical,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The recorded-override control (composition ⑧, D4-26) — the explicit checkbox that
/// gates the Prescribe CTA when there is an allergy match. Checking it records the
/// override (a real, persisted acknowledgement — never UI-only). Rendered in the
/// `labCritical` register so the stakes stay visible.
class AllergyOverrideCheck extends StatelessWidget {
  const AllergyOverrideCheck({
    super.key,
    required this.checked,
    required this.onChanged,
  });

  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return InkWell(
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      onTap: () => onChanged(!checked),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: dimens.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Checkbox(
              value: checked,
              onChanged: (v) => onChanged(v ?? false),
              activeColor: colors.labCritical,
            ),
            Expanded(
              child: Text(
                l10n.prescribeOverrideAck,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
