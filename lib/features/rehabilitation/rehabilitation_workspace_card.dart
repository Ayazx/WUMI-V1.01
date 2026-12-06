import 'package:flutter/material.dart';

import 'rehabilitation_models_and_repository.dart';

/// Responsive, 360x640-safe Rehabilitation Care Plan summary & journal card.
class RehabilitationWorkspaceCard extends StatelessWidget {
  const RehabilitationWorkspaceCard({
    super.key,
    required this.workspace,
    this.onAddProgress,
  });

  final RehabilitationWorkspace workspace;
  final void Function(RehabilitationPlan plan)? onAddProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (workspace.plans.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No active rehabilitation care plans for this encounter.',
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: workspace.plans.map((plan) {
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
                        plan.title,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Chip(
                      label: Text(plan.status),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${plan.targetMetric}: ${plan.currentValue ?? 'Baseline'} → ${plan.targetValue}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  plan.careInstructions,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '${plan.journal.length} journal entries · v${plan.version}',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    if (workspace.editable && plan.isActive && onAddProgress != null)
                      TextButton(
                        onPressed: () => onAddProgress!(plan),
                        child: const Text('Log progress'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}
