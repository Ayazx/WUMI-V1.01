import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';

/// Displays the turnaround-time (TAT) SLA target & elapsed status for critical
/// and urgent lab orders (migration 0211 defaults: STAT 60m, Urgent 240m,
/// Routine 1440m).
class LabTatSlaBadge extends StatelessWidget {
  const LabTatSlaBadge({
    super.key,
    required this.priority,
    required this.orderedAt,
    this.now,
    this.statTargetMinutes = 60,
    this.urgentTargetMinutes = 240,
    this.routineTargetMinutes = 1440,
  });

  final String priority;
  final DateTime orderedAt;
  final DateTime? now;
  final int statTargetMinutes;
  final int urgentTargetMinutes;
  final int routineTargetMinutes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final normalized = priority.toLowerCase();
    final targetMinutes = switch (normalized) {
      'stat' => statTargetMinutes,
      'urgent' => urgentTargetMinutes,
      _ => routineTargetMinutes,
    };
    final elapsedMinutes =
        (now ?? DateTime.now()).difference(orderedAt).inMinutes.clamp(0, 99999);
    final remaining = targetMinutes - elapsedMinutes;
    final breached = remaining < 0;
    final warning = !breached && remaining <= (targetMinutes * 0.25).round();

    final Color fg;
    final Color bg;
    if (breached) {
      fg = wumi?.labCritical ?? scheme.error;
      bg = isDark
          ? fg.withValues(alpha: 0.18)
          : (wumi?.labCriticalBg ?? scheme.errorContainer);
    } else if (warning) {
      fg = wumi?.labAbnormal ?? scheme.tertiary;
      bg = isDark
          ? fg.withValues(alpha: 0.18)
          : (wumi?.labAbnormalBg ?? scheme.tertiaryContainer);
    } else {
      fg = wumi?.labNormal ?? scheme.primary;
      bg = isDark
          ? fg.withValues(alpha: 0.18)
          : (wumi?.labNormalBg ?? scheme.primaryContainer);
    }

    final label = breached
        ? 'SLA +${(-remaining)}m'
        : 'SLA ${_formatMinutes(remaining)} left';

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs / 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            breached ? Symbols.timer_off : Symbols.schedule,
            size: 13,
            color: fg,
          ),
          SizedBox(width: dimens.xs / 2),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }

  static String _formatMinutes(int minutes) {
    if (minutes >= 120) return '${(minutes / 60).floor()}h';
    return '${minutes}m';
  }
}
