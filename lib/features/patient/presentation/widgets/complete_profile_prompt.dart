import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/prefs/wumi_prefs.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';

/// A reusable, DISMISSIBLE Treatment-B soft-prompt card (D2-21 — founder-
/// confirmed reusable pattern, 2026-06-30).
///
/// NOT a hard gate: the caller decides whether/when to show it (this widget
/// renders unconditionally when built) and dismissal PERSISTS via
/// [WumiPrefs] so it never re-nags on the next app launch. Generic enough to
/// host any future update-driven prompt — the identity-capture soft prompt on
/// the patient home (§A1 entry point) is the FIRST instance, not the only one;
/// pass a distinct [dismissKey] per prompt instance so multiple prompts can
/// coexist without colliding on the same persisted flag.
class CompleteProfilePrompt extends StatefulWidget {
  const CompleteProfilePrompt({
    super.key,
    required this.title,
    required this.body,
    required this.onTap,
    required this.dismissKey,
  });

  final String title;
  final String body;

  /// Invoked when the card itself (not the dismiss action) is tapped — e.g.
  /// navigating to the identity-capture screen.
  final VoidCallback onTap;

  /// The [WumiPrefs] key this instance's dismissal is persisted under. MUST be
  /// distinct per prompt "kind" (e.g. `WumiPrefs.kIdentityPromptDismissed`) so
  /// dismissing one reusable prompt does not hide a different one.
  final String dismissKey;

  @override
  State<CompleteProfilePrompt> createState() => _CompleteProfilePromptState();
}

class _CompleteProfilePromptState extends State<CompleteProfilePrompt> {
  bool _dismissed = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadDismissedState();
  }

  Future<void> _loadDismissedState() async {
    final prefs = await WumiPrefs.load();
    if (!mounted) return;
    setState(() {
      _dismissed = prefs.getBool(widget.dismissKey);
      _loaded = true;
    });
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    final prefs = await WumiPrefs.load();
    await prefs.setBool(widget.dismissKey, true);
  }

  @override
  Widget build(BuildContext context) {
    // Before the persisted flag loads, render nothing rather than flashing
    // the card then hiding it (or vice versa).
    if (!_loaded || _dismissed) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    // The trailing gap belongs to the CARD, not to the caller. A caller that
    // writes `CompleteProfilePrompt(...)` followed by its own `SizedBox` leaves
    // a stray gap the moment the prompt is dismissed — the card returns
    // `SizedBox.shrink()` but the caller's spacer does not know that. Owning it
    // here keeps every caller correct by construction rather than by comment.
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
      child: _card(context, l10n, colors, dimens),
    );
  }

  Widget _card(
    BuildContext context,
    AppLocalizations l10n,
    WumiColors colors,
    WumiDimens dimens,
  ) {
    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: EdgeInsetsDirectional.all(dimens.sm),
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(dimens.radiusMd),
                ),
                child: Icon(Symbols.badge, size: 24, color: colors.primary),
              ),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SizedBox(height: dimens.xs),
                    Text(
                      widget.body,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                    ),
                    SizedBox(height: dimens.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _dismiss,
                        child: Text(l10n.completeProfilePromptDismiss),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
