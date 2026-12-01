import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../data/consent_repository.dart';

/// Accessible segmented control for choosing `read_only` vs `read_write`
/// consent access level (migration 0209).
class ConsentAccessLevelPicker extends StatelessWidget {
  const ConsentAccessLevelPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ConsentAccessLevel value;
  final ValueChanged<ConsentAccessLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<ConsentAccessLevel>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
      ),
      segments: const [
        ButtonSegment<ConsentAccessLevel>(
          value: ConsentAccessLevel.readOnly,
          icon: Icon(Symbols.visibility, size: 18),
          label: Text('Read only'),
        ),
        ButtonSegment<ConsentAccessLevel>(
          value: ConsentAccessLevel.readWrite,
          icon: Icon(Symbols.edit_note, size: 18),
          label: Text('Read & write'),
        ),
      ],
      selected: {value},
      onSelectionChanged: (set) => onChanged(set.first),
    );
  }
}

/// High-visibility "Stop sharing now" control backed by `api_revoke_all_consents`.
class RevokeAllConsentsBanner extends StatelessWidget {
  const RevokeAllConsentsBanner({
    super.key,
    required this.onRevokeAll,
    this.busy = false,
  });

  final VoidCallback onRevokeAll;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final critical = wumi?.labCritical ?? scheme.error;
    final border = wumi?.border ?? scheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Symbols.gpp_bad, color: critical, size: 22),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Stop sharing immediately',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        'Revokes all active grants and rejects pending requests.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color:
                                  wumi?.textSecondary ?? scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            OutlinedButton(
              onPressed: busy ? null : onRevokeAll,
              style: OutlinedButton.styleFrom(
                foregroundColor: critical,
                side: BorderSide(color: critical),
              ),
              child: const Text('Revoke all'),
            ),
          ],
        ),
      ),
    );
  }
}
