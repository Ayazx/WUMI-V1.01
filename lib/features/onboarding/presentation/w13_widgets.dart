import 'package:flutter/material.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../l10n/app_localizations.dart';
import '../data/w13_rpc.dart';

/// Plain-language copy for a wave-13 refusal code: what happened and what to do
/// next (master prompt §14.1). Unknown codes get the generic retry line.
String w13ErrorText(AppLocalizations l, Object error) {
  final code = error is W13Failure ? error.code : 'request_failed';
  return switch (code) {
    'offline' => l.w13ErrOffline,
    'rate_limited' => l.w13ErrRateLimited,
    'version_conflict' || 'request_conflict' => l.w13ErrVersionConflict,
    'invalid_identifier' => l.w13ErrInvalidIdentifier,
    'invalid_phone' => l.w13ErrInvalidPhone,
    'minimum_identity_required' => l.w13ErrMinimumIdentity,
    'cnic_matches_existing_record' => l.w13ErrExistingRecord,
    'otp_expired' => l.w13ErrOtpExpired,
    'wrong_code' => l.w13WelcomeWrongCode,
    'illegal_onboarding_transition' => l.w13ErrIllegalTransition,
    'invalid_section_payload' || 'invalid_answer' || 'invalid_argument' => l.w13ErrInvalidInput,
    'uncoded_entry_requires_description' => l.w13ErrDescriptionRequired,
    'feature_disabled' => l.w13ErrFeatureOff,
    'listing_not_found' => l.w13ErrListingNotFound,
    'order_required' => l.w13ErrOrderRequired,
    'self_order_disabled' => l.w13ErrSelfOrderOff,
    'home_collection_unavailable' => l.w13ErrHomeCollectionUnavailable,
    'address_required' => l.w13ErrAddressRequired,
    'booking_not_cancellable' => l.w13ErrBookingNotCancellable,
    'not_pending_practitioner' => l.w13ErrNotPendingPractitioner,
    'specialty_required' || 'specialty_not_bookable' => l.w13ErrSpecialtyRequired,
    'dental_specialty_required' => l.w13ErrDentalSpecialtyRequired,
    'medical_specialty_required' => l.w13ErrMedicalSpecialtyRequired,
    'qualification_evidence_required' => l.w13ErrQualificationEvidence,
    'invalid_registration_number' => l.w13ErrRegistrationNumber,
    'duplicate_open_request' => l.w13ErrDuplicateRequest,
    'file_too_large' => l.w13ErrFileTooLarge,
    'unsupported_mime' => l.w13ErrUnsupportedFile,
    'not_authorized' || 'not_authenticated' => l.w13ErrNotAuthorized,
    _ => l.w13ErrGeneric,
  };
}

/// The page frame every wave-13 step uses: app bar, optional "Step n of m",
/// a 760dp reading column, scrollable body.
class W13Page extends StatelessWidget {
  const W13Page({
    super.key,
    required this.title,
    required this.children,
    this.progress,
    this.progressLabel,
    this.actions,
  });

  final String title;
  final List<Widget> children;

  /// 0..1; drawn as a labelled bar under the app bar when set.
  final double? progress;
  final String? progressLabel;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: SafeArea(
        child: Align(
          alignment: AlignmentDirectional.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              children: [
                if (progress != null) ...[
                  if (progressLabel != null)
                    Text(progressLabel!, style: Theme.of(context).textTheme.labelMedium),
                  SizedBox(height: dimens.xs),
                  Semantics(
                    label: progressLabel,
                    value: '${(progress! * 100).round()}%',
                    child: ExcludeSemantics(
                      child: LinearProgressIndicator(value: progress),
                    ),
                  ),
                  SizedBox(height: dimens.lg),
                ],
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A large, fully tappable answer card (≥ 64dp, whole-card target, a radio-like
/// selected state announced to screen readers).
class W13ChoiceTile extends StatelessWidget {
  const W13ChoiceTile({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.selected = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? colors.accentSoft : theme.colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            side: BorderSide(
              color: selected ? colors.primary : colors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: EdgeInsetsDirectional.all(dimens.md),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: colors.primary),
                      SizedBox(width: dimens.md),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          if (subtitle != null) ...[
                            SizedBox(height: dimens.xs),
                            Text(
                              subtitle!,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: colors.textSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: colors.textSecondary),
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

/// A full-width primary button (52dp) with a busy spinner.
class W13PrimaryButton extends StatelessWidget {
  const W13PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          onPressed: busy ? null : onPressed,
          child: busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(label),
        ),
      );
}

/// Inline error for the last action, or nothing.
class W13ErrorLine extends StatelessWidget {
  const W13ErrorLine({super.key, required this.error});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    final e = error;
    if (e == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsetsDirectional.only(top: context.wumiDimens.md),
      child: InlineBanner(
        message: w13ErrorText(AppLocalizations.of(context)!, e),
        isError: !(e is W13Failure && e.offline),
      ),
    );
  }
}

/// "Reported by patient" / pending-review honesty label (H-2, H-8).
class W13HonestyChip extends StatelessWidget {
  const W13HonestyChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.sm, vertical: dimens.xs),
      decoration: BoxDecoration(
        color: colors.pendingBg,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.pending),
      ),
    );
  }
}
