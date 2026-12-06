import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../providers/prescribe_provider.dart';

/// The STRUCTURED dosage fields (composition ⑧, D4-25) — dose quantity + unit /
/// route / frequency / duration / dispense quantity / refills (typed, stored PLAIN
/// so the Phase-6 interaction checks can read them) + the free-text instructions
/// (encrypted server-side). Dose + unit are the minimum to prescribe (they gate the
/// CTA via `PrescriptionDraft.hasRequiredDosage`). Write-only fields (onChanged →
/// the notifier); tokens-only, directional.
class DosageForm extends ConsumerWidget {
  const DosageForm({super.key, required this.args});

  final PrescribeArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final n = ref.read(prescribeProvider(args).notifier);
    final product = ref.watch(
      prescribeProvider(args).select((state) => state.marketProduct),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: _NumberField(
                label: l10n.prescribeDose,
                hint: l10n.prescribeDoseHint,
                onChanged: n.setDoseQuantity,
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: _TextField(
                label: l10n.prescribeUnit,
                hint: l10n.prescribeUnitHint,
                onChanged: n.setDoseUnit,
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: product == null
                  ? _TextField(
                      label: l10n.prescribeRoute,
                      hint: l10n.prescribeRouteHint,
                      onChanged: n.setRoute,
                    )
                  : Text(l10n.prescribeMarketRoute(product.route)),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: _TextField(
                label: l10n.prescribeFrequency,
                hint: l10n.prescribeFrequencyHint,
                onChanged: n.setFrequency,
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _NumberField(
                label: l10n.prescribeDuration,
                hint: l10n.prescribeDurationHint,
                onChanged: n.setDurationDays,
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: _NumberField(
                label: l10n.prescribeDispense,
                hint: l10n.prescribeDispenseHint,
                onChanged: n.setDispenseQuantity,
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: _NumberField(
                label: l10n.prescribeRefills,
                hint: l10n.prescribeRefillsHint,
                onChanged: n.setRefillsAllowed,
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        Text(
          l10n.prescribeInstructions,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.wumiColors.textSecondary,
          ),
        ),
        SizedBox(height: dimens.xs),
        TextField(
          minLines: 1,
          maxLines: 3,
          onChanged: n.setInstructions,
          decoration: InputDecoration(hintText: l10n.prescribeInstructionsHint),
        ),
      ],
    );
  }
}

class _TextField extends StatelessWidget {
  const _TextField({
    required this.label,
    required this.hint,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.wumiColors.textSecondary,
          ),
        ),
        SizedBox(height: dimens.xs),
        TextField(
          onChanged: onChanged,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.hint,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.wumiColors.textSecondary,
          ),
        ),
        SizedBox(height: dimens.xs),
        TextField(
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onChanged: onChanged,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}
