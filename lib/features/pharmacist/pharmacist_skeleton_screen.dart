import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme_extension.dart';

/// Phase 0 skeleton shell for the Pharmacist role.
///
/// Production route — present in all builds. Real pharmacist home screen
/// is delivered in a later phase when prescription workflows are in place.
class PharmacistSkeletonScreen extends ConsumerWidget {
  const PharmacistSkeletonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.rolePharmacist),
      ),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.rolePharmacist,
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
