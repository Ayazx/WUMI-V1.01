import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../../practice_onboarding/presentation/practice_onboarding_screens.dart';
import '../providers/auth_actions_provider.dart';
import '../providers/perm_version_refresher_provider.dart';

/// Awaiting-approval holding screen (UI-SPEC 8.1 — Treatment A · Calm Clinical).
///
/// The GoRouter redirect lands `status='pending'` no-code staff here after email
/// verification (D-34). Read-only: brand mark + "Almost there" + what-happens-next
/// + a single "Log out" action (which runs the full D-40 purge via signOut). No
/// app navigation is available (deny-by-default until an admin approves).
///
/// DC-2 (2026-06-25): while shown, this screen polls `perm_version` every 15 s
/// (plus once immediately) via the AUTHZ-07 refresher. When an admin approves the
/// account (`api_approve_staff_member` bumps perm_version + flips status→active),
/// the next poll re-mints the JWT and the GoRouter redirect routes the user into
/// their role shell — no manual relogin. The screen never navigates itself.
class AwaitingApprovalScreen extends ConsumerStatefulWidget {
  const AwaitingApprovalScreen({super.key});

  @override
  ConsumerState<AwaitingApprovalScreen> createState() =>
      _AwaitingApprovalScreenState();
}

class _AwaitingApprovalScreenState
    extends ConsumerState<AwaitingApprovalScreen> {
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    // DC-2: poll perm_version while waiting so an admin approval live-routes the
    // user out (~15 s) without a manual relogin. Fire once immediately, then on
    // a 15 s cadence. A plain ref.read is correct for a keepAlive provider.
    ref.read(permVersionRefresherProvider.notifier).run();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => ref.read(permVersionRefresherProvider.notifier).run(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final busy = ref.watch(authActionsProvider).isLoading;

    final email = ref.watch(supabaseClientProvider).auth.currentUser?.email;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: WumiLogo(height: 56),
                  ),
                  SizedBox(height: dimens.xl),
                  // Status icon — paired with the title + body text (not color-only).
                  Icon(Icons.hourglass_top_outlined,
                      size: 48, color: colors.primary),
                  SizedBox(height: dimens.md),
                  Text(
                    l10n.authAwaitingApprovalTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.authAwaitingApprovalBodyDetail,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (email != null) ...[
                    SizedBox(height: dimens.md),
                    Text(
                      l10n.authSignedInAs(email),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                    ),
                  ],
                  // Wave 13: a pending solo doctor/dentist sends credentials from here.
                  const SoloPracticeAwaitingCard(),
                  SizedBox(height: dimens.xl),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => ref
                              .read(authActionsProvider.notifier)
                              .signOut(),
                      icon: const Icon(Icons.logout),
                      label: Text(l10n.authLogOut),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
