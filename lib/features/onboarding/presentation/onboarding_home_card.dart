import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/prefs/wumi_prefs.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../patient/presentation/widgets/complete_profile_prompt.dart';
import '../data/onboarding_repository.dart';
import '../providers/onboarding_providers.dart';

/// The patient-home progress card for an unfinished onboarding branch (same
/// steps and percentages as the web's onboarding card). It replaces the old
/// identity soft prompt; that prompt is still shown when the onboarding state
/// cannot be read (a server without migration 261), so no patient loses the way in.
class OnboardingHomeCard extends ConsumerWidget {
  const OnboardingHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final async = ref.watch(onboardingStateProvider);
    if (async.hasError) {
      return CompleteProfilePrompt(
        title: l.completeProfilePromptTitle,
        body: l.completeProfilePromptBody,
        dismissKey: WumiPrefs.kIdentityPromptDismissed,
        onTap: () => context.push(RouteNames.identityCapture),
      );
    }
    final s = async.value;
    if (s == null || s.isDone || s.slug == null) return const SizedBox.shrink();
    final (title, body, action) = cardCopy(l, s.nextStep);
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.lg),
      child: Card(
        key: const Key('onboardingHomeCard'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              SizedBox(height: dimens.xs),
              Text(body, style: theme.textTheme.bodyMedium?.copyWith(color: colors.textSecondary)),
              SizedBox(height: dimens.sm),
              Semantics(
                label: l.w13WelcomeProgressLabel,
                value: '${s.percent}%',
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(value: s.percent / 100),
                ),
              ),
              SizedBox(height: dimens.sm),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.tonal(
                  onPressed: () => context.push('${RouteNames.welcome}/${s.slug}'),
                  child: Text(action),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Title, body and button label for each unfinished `next_step`.
  static (String, String, String) cardCopy(AppLocalizations l, String step) => switch (step) {
        'answer_entry_question' => (l.w13CardStartTitle, l.w13CardStartBody, l.w13CardStart),
        'find_record' => (l.w13CardFindTitle, l.w13CardFindBody, l.w13CardContinue),
        'confirm_match' => (l.w13CardConfirmTitle, l.w13CardConfirmBody, l.w13CardContinue),
        'claim_with_code' => (l.w13CardCodeTitle, l.w13CardCodeBody, l.w13CardEnterCode),
        'claim_with_otp' => (l.w13CardOtpTitle, l.w13CardOtpBody, l.w13CardEnterCode),
        'claim_in_person_pending' => (l.w13WelcomeDeskTitle, l.w13CardDeskBody, l.w13CardWhatToBring),
        'choose_path' => (l.w13CardStartTitle, l.w13CardChooseBody, l.w13CardContinue),
        'minimum_identity' => (l.w13CardIdentityTitle, l.w13CardIdentityBody, l.w13CardContinue),
        'intake' => (l.w13CardIntakeTitle, l.w13CardIntakeBody, l.w13CardContinue),
        _ => (l.w13CardWaitingTitle, l.w13CardWaitingBody, l.w13CardDetails),
      };

  /// Exposed for tests: every unfinished step has copy.
  static List<String> get unfinishedSteps =>
      kOnboardingNextSteps.where((s) => s != 'done').toList();
}
