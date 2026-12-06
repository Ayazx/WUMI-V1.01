import 'package:flutter/material.dart';

import 'rooming_models_and_repository.dart';

/// Responsive, 360x640-safe card displaying delegated rooming vitals provenance.
class RoomingVitalsCard extends StatelessWidget {
  const RoomingVitalsCard({
    super.key,
    required this.contextData,
    this.onRecordPressed,
  });

  final AppointmentRoomingContext contextData;
  final VoidCallback? onRecordPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (!contextData.found) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No arrived appointment rooming context available.',
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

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
                    contextData.patientLabel ?? 'Rooming vitals',
                    style: theme.textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (contextData.canRecord && onRecordPressed != null)
                  FilledButton.tonal(
                    onPressed: onRecordPressed,
                    child: const Text('Record'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (contextData.batches.isEmpty)
              Text(
                'No rooming measurements recorded yet.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              )
            else
              ...contextData.batches.map((batch) {
                final m = batch.measurements;
                final parts = <String>[
                  if (m.systolic != null && m.diastolic != null)
                    'BP ${m.systolic!.toStringAsFixed(0)}/${m.diastolic!.toStringAsFixed(0)} mmHg',
                  if (m.pulse != null) 'HR ${m.pulse!.toStringAsFixed(0)} bpm',
                  if (m.temperature != null) 'Temp ${m.temperature!.toStringAsFixed(1)} °C',
                  if (m.oxygenSaturation != null)
                    'SpO₂ ${m.oxygenSaturation!.toStringAsFixed(0)}%',
                ];
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(parts.join(' · '), style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${batch.method.label} · ${batch.actorLabel ?? batch.actorRole}',
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
