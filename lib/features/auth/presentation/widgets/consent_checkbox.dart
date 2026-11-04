import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';

/// The PDPB-2023 explicit-consent checkbox required at registration for EVERY
/// actor (D-35 — health data = sensitive personal data; UI-SPEC 1.3).
///
/// Registration submit is blocked until [value] is true (the consuming screen
/// enforces that). The label is a required, screen-reader-labeled control with a
/// ≥48 dp tap target; the privacy-notice link is a sibling text-button.
///
/// Flat (Treatment A floor rule): no elevation/glass; a plain row the user reads.
class ConsentCheckbox extends StatelessWidget {
  const ConsentCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.onPrivacyNoticeTap,
  });

  /// Whether consent is currently granted.
  final bool value;

  /// Called when the user toggles consent.
  final ValueChanged<bool> onChanged;

  /// Optional handler for the "Privacy notice" link (opens the notice). Phase 1
  /// shows the link; the full notice viewer is a later surface.
  final VoidCallback? onPrivacyNoticeTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      label: l10n.authConsentLabel,
      checked: value,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Checkbox tap target is ≥48 dp via the surrounding SizedBox.
          SizedBox(
            width: 48,
            height: 48,
            child: Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The whole label row is also tappable to toggle (larger target).
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(!value),
                    child: Text(
                      l10n.authConsentLabel,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: onPrivacyNoticeTap,
                    style: TextButton.styleFrom(
                      padding: EdgeInsetsDirectional.zero,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      alignment: AlignmentDirectional.centerStart,
                      foregroundColor: colors.primary,
                    ),
                    child: Text(l10n.authConsentLink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
