import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme_extension.dart';

/// Phase 0 skeleton shell for the Nurse / Head Nurse role.
///
/// Production route — present in all builds. Real nurse home screen
/// is delivered in a later phase when auth and clinical workflows are in place.
class NurseSkeletonScreen extends ConsumerWidget {
  const NurseSkeletonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.roleNurse),
      ),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.roleNurse,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              SizedBox(height: dimens.sm),
              Text(
                'Phase 0 skeleton',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
