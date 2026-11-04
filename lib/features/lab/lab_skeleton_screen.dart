import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme_extension.dart';

/// Phase 0 skeleton shell for the Lab Technician / Lab Admin role.
///
/// Production route — present in all builds. Real lab home screen
/// is delivered in a later phase when diagnostic reports are in place.
class LabSkeletonScreen extends ConsumerWidget {
  const LabSkeletonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.roleLab),
      ),
      body: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.roleLab,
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
