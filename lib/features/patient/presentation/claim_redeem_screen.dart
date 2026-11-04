import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../auth/presentation/widgets/otp_code_field.dart';
import '../domain/claim_match.dart';
import '../providers/claim_flow_provider.dart';
import 'widgets/complete_missing_info_form.dart';

/// A4b — walk-in claim-code redemption (02-UI-SPEC §A4b, D2-05).
///
/// The App ID identifying the unclaimed record ([patientId]) is printed on the walk-in slip
/// alongside the claim code (both handed to the patient at the front desk) — this screen takes
/// the code and, on a correct match, composes the SHARED [CompleteMissingInfoForm] (email /
/// password+strength / DoB / phone) before the record is considered fully claimed. An invalid
/// code shows the locked invalid-code copy; an offline attempt surfaces the offline state (M6
/// — `api_complete_claim_info` is online-only, D2-25).
class ClaimRedeemScreen extends ConsumerStatefulWidget {
  const ClaimRedeemScreen({super.key, required this.patientId});

  /// The unclaimed `patients.id` printed (as an App ID lookup) on the walk-in slip.
  final String patientId;

  @override
  ConsumerState<ClaimRedeemScreen> createState() => _ClaimRedeemScreenState();
}

class _ClaimRedeemScreenState extends ConsumerState<ClaimRedeemScreen> {
  final _codeCtrl = OtpCodeController();
  String _code = '';
  final _emailCtrl = TextEditingController();
  CompleteMissingInfoValue _missingInfo = const CompleteMissingInfoValue();

  @override
  void dispose() {
    _codeCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCode() async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(claimFlowProvider.notifier).submitCode(
          patientId: widget.patientId,
          code: _code,
          invalidCodeMessage: l10n.claimInvalidCodeError,
          adminReviewMessage: l10n.claimAdminReviewBody,
          alreadyClaimedMessage: l10n.claimAlreadyRegistered,
          errorMessage: l10n.claimGenericError,
          offlineMessage: l10n.claimOfflineError,
        );
    _codeCtrl.clear();
  }

  Future<void> _completeInfo() async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(claimFlowProvider.notifier).completeInfo(
          email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
          birthDate: _missingInfo.birthDate,
          gender: _missingInfo.gender,
          phone: _missingInfo.phone,
          errorMessage: l10n.claimGenericError,
          offlineMessage: l10n.claimOfflineError,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final state = ref.watch(claimFlowProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.claimA4bTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: state.step == ClaimStep.completeInfo
              ? _buildCompleteInfo(context, l10n, dimens, state)
              : _buildCodeEntry(context, l10n, dimens, state),
        ),
      ),
    );
  }

  Widget _buildCodeEntry(
    BuildContext context,
    AppLocalizations l10n,
    WumiDimens dimens,
    ClaimFlowState state,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.claimA4bTitle, style: Theme.of(context).textTheme.headlineMedium),
        SizedBox(height: dimens.sm),
        Text(l10n.claimCodeLabel, style: Theme.of(context).textTheme.titleMedium),
        SizedBox(height: dimens.xs),
        Text(
          l10n.claimCodeHelper,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: context.wumiColors.textSecondary),
        ),
        SizedBox(height: dimens.sm),
        OtpCodeField(
          label: l10n.claimCodeLabel,
          length: 6,
          controller: _codeCtrl,
          enabled: !state.busy,
          onChanged: (c) => setState(() => _code = c),
        ),
        if (state.errorText != null) ...[
          SizedBox(height: dimens.md),
          AuthErrorRegion(message: state.errorText!),
        ],
        if (state.offline) ...[
          SizedBox(height: dimens.md),
          AuthInfoRegion(message: l10n.claimOfflineError),
        ],
        SizedBox(height: dimens.lg),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            key: const Key('claimRedeem_claimSubmit'),
            onPressed: (state.busy || _code.length < 6) ? null : _submitCode,
            child: state.busy
                ? const AuthButtonSpinner()
                : Text(l10n.claimA4bCta),
          ),
        ),
      ],
    );
  }

  Widget _buildCompleteInfo(
    BuildContext context,
    AppLocalizations l10n,
    WumiDimens dimens,
    ClaimFlowState state,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.claimCompleteDetailsTitle,
            style: Theme.of(context).textTheme.headlineMedium),
        SizedBox(height: dimens.lg),
        TextField(
          key: const Key('claimRedeem_emailField'),
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(labelText: l10n.authEmailLabel),
        ),
        SizedBox(height: dimens.md),
        CompleteMissingInfoForm(
          showPhone: true,
          onChanged: (value) => setState(() => _missingInfo = value),
        ),
        if (state.errorText != null) ...[
          SizedBox(height: dimens.md),
          AuthErrorRegion(message: state.errorText!),
        ],
        if (state.offline) ...[
          SizedBox(height: dimens.md),
          AuthInfoRegion(message: l10n.claimOfflineError),
        ],
        SizedBox(height: dimens.lg),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            key: const Key('claimRedeem_completeSubmit'),
            onPressed: state.busy ? null : _completeInfo,
            child: state.busy
                ? const AuthButtonSpinner()
                : Text(l10n.claimCompleteCta),
          ),
        ),
        if (state.step == ClaimStep.done) ...[
          SizedBox(height: dimens.md),
          AuthInfoRegion(message: l10n.claimA4bSuccess, success: true),
        ],
      ],
    );
  }
}
