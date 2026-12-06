import 'package:flutter/material.dart';

import 'inpatient_models_and_repository.dart';

/// Responsive, 360x640-safe Inpatient Bed Operations board summary card.
class InpatientBoardCard extends StatelessWidget {
  const InpatientBoardCard({
    super.key,
    required this.board,
    this.onSelectBed,
  });

  final InpatientBoard board;
  final void Function(InpatientBedItem bed)? onSelectBed;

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
                    'Inpatient beds',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${board.occupiedCount}/${board.beds.length} occupied',
                  style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (board.beds.isEmpty)
              Text(
                'No beds configured for this hospital.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              )
            else
              ...board.beds.map((bed) {
                final subtitle = bed.stay != null
                    ? 'Patient ${bed.stay!.patientAppId} · ${bed.stay!.encounterStatus}'
                    : (bed.active ? 'Available' : 'Out of service');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${bed.ward} · ${bed.label}'),
                  subtitle: Text(subtitle),
                  trailing: Chip(
                    label: Text(bed.occupied ? 'Occupied' : (bed.active ? 'Free' : 'Inactive')),
                    visualDensity: VisualDensity.compact,
                  ),
                  onTap: onSelectBed != null ? () => onSelectBed!(bed) : null,
                );
              }),
          ],
        ),
      ),
    );
  }
}
