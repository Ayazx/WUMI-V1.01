import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import 'widgets/auth_atoms.dart';

/// SMS-gateway integration point (UI-SPEC supporting / DF-13, D-29).
///
/// A READ-ONLY status screen. It shows the SMS gateway is "Not connected" and
/// explains that SMS verification activates once a provider (Twilio, Vonage, or
/// a local PK aggregator via the Supabase Send-SMS hook) is configured in the
/// Supabase project's Auth settings. No credentials are entered or stored here
/// (threat T-01-48: status only, no secrets).
///
/// This is the honest built-then-STOPPED integration point (ENGINEERING.md §2.1): the
/// phone-number verify flow + SMS-2FA factor are production-complete behind the
/// gate; only the SMS delivery channel is credential-gated. TOTP 2FA, email
/// codes, and biometric all work WITHOUT the gateway.
///
// DF-13 integration point. Full activation pending the SMS gateway credential
// (STOP per D-29). Reached from the kDebugMode jump-to-screen menu; NOT a
// tappable row in Security Settings (the locked UI-SPEC §5.1 uses inline
// "coming soon", founder-approved 2026-06-22).
class SmsGatewayScreen extends StatelessWidget {
  const SmsGatewayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.smsGatewayTitle)),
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
                  child: ListTile(
                    leading: Icon(Symbols.sms, color: colors.primary),
                    title: Text(l10n.smsGatewayStatusLabel),
                    // "Not connected" status uses the error-container treatment +
                    // an icon + text (never color-only).
                    //
                    // Bound the trailing: _RenderListTile lays `trailing` out
                    // FIRST at its intrinsic width and only then tightens the
                    // title column to the remainder, so an unbounded chip takes
                    // the "Gateway status" title's width (it is left ~88dp of the
                    // ~107dp it needs on a 360dp phone). The chip's own label is
                    // Flexible so it can use this cap — see _NotConnectedChip.
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 130),
                      child: _NotConnectedChip(label: l10n.statusNotConnected),
                    ),
                  ),
                ),
                SizedBox(height: dimens.lg),
                // Same honest "coming soon" copy as the phone-add screen (D-51).
                AuthInfoRegion(
                  message: l10n.phoneAddComingSoon,
                  icon: Symbols.sms,
                ),
                SizedBox(height: dimens.lg),
                Text(
                  l10n.smsGatewayConfigHelp,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Not connected" chip — errorContainer-toned, with an icon + text so the
/// state is never conveyed by color alone (WCAG 1.4.1).
class _NotConnectedChip extends StatelessWidget {
  const _NotConnectedChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.cloud_off, size: 16, color: scheme.onErrorContainer),
          SizedBox(width: dimens.xs),
          // Flexible so the label can actually USE the caller's maxWidth bound:
          // a `mainAxisSize.min` Row hands its non-flex children unbounded
          // constraints, so a bare Text here would take its natural width and
          // overflow the ConstrainedBox instead of fitting inside it. No
          // ellipsis — this is a status label, so it WRAPS (founder rule:
          // status text is never truncated).
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
