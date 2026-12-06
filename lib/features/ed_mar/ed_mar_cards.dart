import 'package:flutter/material.dart';

import 'ed_mar_models_and_repository.dart';

/// Responsive, 360x640-safe ED Triage Board summary card.
class EdTriageBoardCard extends StatelessWidget {
  const EdTriageBoardCard({
    super.key,
    required this.board,
    this.onSelectCase,
  });

  final EdTriageBoard board;
  final void Function(EdTriageCaseItem item)? onSelectCase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'ED triage board',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${board.cases.length} active',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (board.cases.isEmpty)
              Text(
                'No active ED triage cases.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              )
            else
              ...board.cases.map(
                (item) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${item.patientAppId} · ${item.chiefComplaint}'),
                  subtitle: Text('Status: ${item.status}'),
                  trailing: Chip(
                    label: Text(item.acuityLevel.toUpperCase()),
                    visualDensity: VisualDensity.compact,
                  ),
                  onTap: onSelectCase != null ? () => onSelectCase!(item) : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Responsive, 360x640-safe Inpatient MAR & Shift Handover card.
class StayMarCard extends StatelessWidget {
  const StayMarCard({
    super.key,
    required this.board,
    this.onAdministerSlot,
  });

  final StayMarBoard board;
  final void Function(MarSlotItem slot)? onAdministerSlot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Medication administration (MAR)',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${board.slots.length} due',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (board.slots.isEmpty)
              Text(
                'No scheduled MAR doses for this stay.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              )
            else
              ...board.slots.map(
                (slot) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${slot.medicationName} · ${slot.doseLabel}'),
                  subtitle: Text('${slot.route} · ${slot.status}'),
                  trailing: board.canMar && onAdministerSlot != null
                      ? FilledButton.tonal(
                          onPressed: () => onAdministerSlot!(slot),
                          child: const Text('Verify 5R'),
                        )
                      : Chip(
                          label: Text(slot.status),
                          visualDensity: VisualDensity.compact,
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
