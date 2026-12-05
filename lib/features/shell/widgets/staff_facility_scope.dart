import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/auth/active_facility_provider.dart';
import '../../../l10n/app_localizations.dart';

/// Scopes administrative reads to a membership selected by the operator.
class StaffFacilityScope extends ConsumerWidget {
  const StaffFacilityScope({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final facilities = ref.watch(myFacilitiesProvider);
    final selected = ref.watch(activeFacilityProvider);
    return facilities.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => ListTile(
        title: Text(l10n.staffFacilityReadError),
        trailing: TextButton(
          onPressed: () => ref.invalidate(myFacilitiesProvider),
          child: Text(l10n.worklistRetry),
        ),
      ),
      data: (items) {
        if (items.isEmpty) return Text(l10n.staffNoMemberships);
        if (items.length == 1) {
          return ListTile(
            leading: const Icon(Symbols.local_hospital),
            title: Text(items.first.name),
            subtitle: Text(l10n.staffFacility),
          );
        }
        return InputDecorator(
          decoration: InputDecoration(labelText: l10n.staffFacility),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: selected?.organizationId,
              hint: Text(l10n.staffChooseFacility),
              items: [
                for (final item in items)
                  DropdownMenuItem(
                    value: item.organizationId,
                    child: Text(item.name),
                  ),
              ],
              onChanged: ref.read(selectedFacilityProvider.notifier).select,
            ),
          ),
        );
      },
    );
  }
}
