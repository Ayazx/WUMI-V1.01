import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import 'widgets/auth_atoms.dart';

/// Email-delivery integration point (UI-SPEC supporting / DF-08, D-36).
///
/// A READ-ONLY status screen. It shows that email currently flows through
/// Supabase's built-in SMTP (≈2 auth-emails/hour project-wide) and that a custom
/// SMTP provider is NOT yet configured. No credentials are entered or stored
/// here — the actual SMTP secret lives in the Supabase project's Auth settings,
/// never in the app (threat T-01-48: status only, no secrets).
///
/// This is the honest built-then-STOPPED integration point (ENGINEERING.md §2.1):
/// the email verification + password-reset flows are production-complete; only
/// the delivery channel is gated on the custom-SMTP credential.
///
// DF-08 integration point. Full activation pending the custom SMTP credential
// (STOP per D-36). Reached from the kDebugMode jump-to-screen menu; NOT a
// tappable row in Security Settings (the locked UI-SPEC §5.1 uses inline
// "coming soon", founder-approved 2026-06-22).
class EmailDeliveryScreen extends StatelessWidget {
  const EmailDeliveryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.emailDeliveryTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Card(
                  margin: EdgeInsetsDirectional.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(dimens.radiusLg),
                    side: BorderSide(color: colors.border),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(Symbols.mail, color: colors.primary),
                        title: Text(l10n.emailDeliveryProviderLabel),
                        subtitle: Text(l10n.emailDeliveryProviderValue),
                      ),
                      Divider(height: 1, color: colors.border),
                      ListTile(
                        leading: Icon(Symbols.settings, color: colors.primary),
                        title: Text(l10n.emailDeliveryCustomSmtpLabel),
                        isThreeLine: true,
                        // Status as text+icon, never color-only (a11y) — and
                        // BELOW the subtitle, not in `trailing`. `ListTile`
                        // lays `trailing` out against LOOSE constraints first
                        // and only then tightens the text column to
                        // `tileWidth - titleStart - adjustedTrailingWidth`, so
                        // an intrinsic-width chip there is served BEFORE the
                        // title: on a 360dp device it left the "Custom SMTP"
                        // column ~82dp and wrapped a one-line label onto three.
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(l10n.emailDeliveryCustomSmtpValue),
                            SizedBox(height: dimens.xs),
                            StatusPill(
                              label: l10n.statusNotConfigured,
                              icon: Symbols.info,
                              // DF-124: in light mode the pill's fill IS
                              // `lightTint` (`accentSoft`), and `textSecondary`
                              // on that measures 4.34 / 4.40 / 4.25 across the
                              // three themes — under the 4.5 AA floor. The
                              // TextTheme ink (`textPrimary`) is the label's own
                              // colour and measures 12.27 / 13.40 / 12.07 there.
                              fg: Theme.of(context).textTheme.labelSmall!.color!,
                              lightTint: colors.accentSoft,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: dimens.lg),
                AuthInfoRegion(
                  message: l10n.emailDeliveryInfoBanner,
                  icon: Symbols.outgoing_mail,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// The private `_StatusChip` that lived here is gone: it was the shared
// `StatusPill`'s box, purpose and composition (a rounded tinted chip carrying
// icon + label) under a per-file name, differing only in its type ramp and in
// missing the `Flexible`/ellipsis. `status_pill.dart` names `_StatusChip`
// explicitly as one of the copies it exists to collapse (DF-71, founder rule
// "a widget used in more than one place MUST be ONE shared widget"), so the
// call site above now uses it directly.
