import 'package:flutter/material.dart';

import 'dental_parity_models_and_repository.dart';

/// Responsive, 360x640-safe Patient Dental Stages & Estimate Acknowledgement card.
class DentalStagesCard extends StatelessWidget {
  const DentalStagesCard({
    super.key,
    required this.stages,
    this.onAcknowledgeEstimate,
  });

  final List<PatientDentalStage> stages;
  final void Function(PatientDentalStage stage)? onAcknowledgeEstimate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (stages.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No dental treatment stages recorded.',
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: stages.map((stage) {
        final toothSuffix = stage.toothCode != null ? ' · Tooth ${stage.toothCode}' : '';
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${stage.serviceName}$toothSuffix',
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Chip(
                      label: Text(stage.isCompleted ? 'Completed' : 'Planned'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${stage.organizationName} · ${stage.currency} ${stage.price.toStringAsFixed(0)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
                if (!stage.isCompleted) ...<Widget>[
                  const SizedBox(height: 8),
                  if (stage.isEstimateAcknowledged)
                    Text(
                      'Estimate acknowledged',
                      style: theme.textTheme.labelMedium?.copyWith(color: colors.primary),
                    )
                  else if (stage.estimateCanAcknowledge && onAcknowledgeEstimate != null)
                    FilledButton.tonal(
                      onPressed: () => onAcknowledgeEstimate!(stage),
                      child: const Text('Acknowledge estimate'),
                    ),
                ],
              ],
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}
