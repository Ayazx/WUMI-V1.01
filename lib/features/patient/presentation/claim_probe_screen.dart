import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../auth/presentation/widgets/otp_code_field.dart';
import '../domain/claim_match.dart';
import '../providers/claim_flow_provider.dart';
import 'widgets/complete_missing_info_form.dart';

/// A4c — the masked "Is this your account?" probe (02-UI-SPEC §A4c, D2-05).
///
/// Flow: CNIC entry → masked match card (name initials / partial DoB / masked CNIC
/// `XXXXX-•••••••-•`, never the full CNIC) → "Yes, this is me" reveals the claim-code field →
/// a correct code advances to the shared [CompleteMissingInfoForm] completion step. One wrong
/// code shows an inline retry; a SECOND wrong code (or "No, not mine" declining a match with
/// no further code path) renders the audited ADMIN-REVIEW terminal — an honest dead-end, never
/// a silent merge (T-02-40/41). An already-claimed match renders the A4d branch inline (locked
/// DF-29 copy, no code field).
class ClaimProbeScreen extends ConsumerStatefulWidget {
  const ClaimProbeScreen({super.key});

  @override
  ConsumerState<ClaimProbeScreen> createState() => _ClaimProbeScreenState();
}

class _ClaimProbeScreenState extends ConsumerState<ClaimProbeScreen> {
  final _cnicCtrl = TextEditingController();
  final _codeCtrl = OtpCodeController();
  String _code = '';
  CompleteMissingInfoValue _missingInfo = const CompleteMissingInfoValue();
  final _emailCtrl = TextEditingController();

  @override
  void dispose() {
    _cnicCtrl.dispose();
    _codeCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _probe() async {
    final l10n = AppLocalizations.of(context)!;
    final stripped = _cnicCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (stripped.length != 13) return;
    await ref.read(claimFlowProvider.notifier).probe(
          cnic: stripped,
          errorMessage: l10n.claimGenericError,
          rateLimitedMessage: l10n.claimRateLimited(60),
          offlineMessage: l10n.claimOfflineError,
          noMatchMessage: l10n.claimAlreadyRegistered,
        );
  }

  Future<void> _submitCode(String patientId) async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(claimFlowProvider.notifier).submitCode(
          patientId: patientId,
          code: _code,
          invalidCodeMessage: l10n.claimWrongOnceError,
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
      appBar: AppBar(title: Text(l10n.claimA4cTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          child: _buildBody(context, l10n, dimens, state),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    WumiDimens dimens,
    ClaimFlowState state,
  ) {
    switch (state.step) {
      case ClaimStep.adminReview:
        return _AdminReviewTerminal(body: state.errorText ?? l10n.claimAdminReviewBody);
      case ClaimStep.alreadyClaimed:
        return _AlreadyClaimedBranch();
      case ClaimStep.completeInfo:
        return _buildCompleteInfo(context, l10n, dimens, state);
      case ClaimStep.done:
        return AuthInfoRegion(message: l10n.claimA4bSuccess, success: true);
      case ClaimStep.probeEntry:
      case ClaimStep.probeMatch:
      case ClaimStep.codeEntry:
        return _buildProbeAndMatch(context, l10n, dimens, state);
    }
  }

  Widget _buildProbeAndMatch(
    BuildContext context,
    AppLocalizations l10n,
    WumiDimens dimens,
    ClaimFlowState state,
  ) {
    final match = state.match;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.claimA4cTitle, style: Theme.of(context).textTheme.headlineMedium),
        SizedBox(height: dimens.sm),
        Text(l10n.claimA4cBody, style: Theme.of(context).textTheme.bodyMedium),
        SizedBox(height: dimens.lg),
        if (match == null) ...[
          TextField(
            key: const Key('claimProbe_cnicField'),
            controller: _cnicCtrl,
            keyboardType: TextInputType.number,
            enabled: !state.busy,
            decoration: InputDecoration(
              labelText: l10n.identityCnicLabel,
              helperText: l10n.identityCnicHelper,
            ),
          ),
          if (state.errorText != null) ...[
            SizedBox(height: dimens.md),
            AuthErrorRegion(message: state.errorText!),
          ],
          SizedBox(height: dimens.lg),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              key: const Key('claimProbe_probeSubmit'),
              onPressed: state.busy ? null : _probe,
              child: state.busy
                  ? const AuthButtonSpinner()
                  : Text(l10n.claimA4cCta),
            ),
          ),
        ] else ...[
          _MaskedMatchCard(match: match, maskedLabel: l10n.claimMaskedAnnounce),
          SizedBox(height: dimens.lg),
          if (state.step == ClaimStep.probeMatch) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('claimProbe_notMine'),
                    onPressed: () =>
                        ref.read(claimFlowProvider.notifier).declineMatch(),
                    child: Text(l10n.claimA4cNotMine),
                  ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: ElevatedButton(
                    key: const Key('claimProbe_yesThisIsMe'),
                    onPressed: () =>
                        ref.read(claimFlowProvider.notifier).confirmMatch(),
                    child: Text(l10n.claimA4cYesThisIsMe),
                  ),
                ),
              ],
            ),
          ] else ...[
            Text(l10n.claimA4cEnterCode, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.sm),
            OtpCodeField(
              label: l10n.claimA4cEnterCode,
              length: 6,
              controller: _codeCtrl,
              enabled: !state.busy,
              onChanged: (c) => setState(() => _code = c),
            ),
            if (state.errorText != null) ...[
              SizedBox(height: dimens.md),
              AuthErrorRegion(message: state.errorText!),
            ],
            if (state.rateLimited) ...[
              SizedBox(height: dimens.md),
              AuthInfoRegion(message: l10n.claimRateLimited(60)),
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
                key: const Key('claimProbe_claimSubmit'),
                onPressed: (state.busy || _code.length < 6)
                    ? null
                    : () => _submitCode(match.patientId),
                child: state.busy
                    ? const AuthButtonSpinner()
                    : Text(l10n.claimA4cCta),
              ),
            ),
          ],
        ],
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
          key: const Key('claimProbe_emailField'),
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
            key: const Key('claimProbe_completeSubmit'),
            onPressed: state.busy ? null : _completeInfo,
            child: state.busy
                ? const AuthButtonSpinner()
                : Text(l10n.claimCompleteCta),
          ),
        ),
      ],
    );
  }
}

/// The masked, read-only match card (T-02-38) — announces "masked" for screen readers on
/// every non-plaintext field; NEVER renders the full CNIC.
class _MaskedMatchCard extends StatelessWidget {
  const _MaskedMatchCard({required this.match, required this.maskedLabel});

  final ClaimMatch match;
  final String maskedLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    final rows = <(String, String?)>[
      ('Name', _initials()),
      ('Year of birth', match.birthYear?.toString()),
      ('CNIC', match.cnicMasked),
    ];

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in rows)
            if (row.$2 != null)
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
                child: Semantics(
                  label: '${row.$1}: ${row.$2} ($maskedLabel)',
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(row.$1, style: theme.textTheme.bodySmall),
                      ),
                      Text(row.$2!, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  String? _initials() {
    final given = match.givenNameInitial;
    final family = match.familyNameInitial;
    if (given == null && family == null) return null;
    return [given, family].where((e) => e != null).join(' ');
  }
}

/// The audited ADMIN-REVIEW terminal (T-02-40/41) — icon + text `errorRed`/shield, never a
/// silent merge, no further code field.
class _AdminReviewTerminal extends StatelessWidget {
  const _AdminReviewTerminal({required this.body});

  final String body;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      key: const Key('claimProbe_adminReviewTerminal'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Symbols.shield, color: colors.labCritical, size: 28),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                l10n.claimAdminReviewTitle,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(color: colors.labCritical),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        Text(body, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

/// A4d — the locked DF-29 "already registered" branch: NO code field, only log-in/reset.
class _AlreadyClaimedBranch extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Column(
      key: const Key('claimProbe_alreadyClaimedBranch'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AuthErrorRegion(message: l10n.claimAlreadyRegistered),
        SizedBox(height: dimens.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => context.go('/login'),
            child: Text(l10n.claimLogInInstead),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => context.go('/forgot-password'),
            child: Text(l10n.claimResetPassword),
          ),
        ),
      ],
    );
  }
}
