import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme_extension.dart';

/// Phase 0 skeleton shell for the Super Admin role (platform-wide).
///
/// Production route — present in all builds. Real super admin home screen
/// is delivered in a later phase when platform administration is in place.
class SuperAdminSkeletonScreen extends ConsumerWidget {
  const SuperAdminSkeletonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.roleSuperAdmin),
      ),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.roleSuperAdmin,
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
