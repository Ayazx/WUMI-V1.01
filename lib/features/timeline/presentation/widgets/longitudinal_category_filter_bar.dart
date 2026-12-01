import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/theme/app_theme_extension.dart';

/// Category filter chips aligned with `api_get_patient_longitudinal_timeline`
/// (`p_categories`, migration 0214).
class LongitudinalCategoryFilterBar extends StatelessWidget {
  const LongitudinalCategoryFilterBar({
    super.key,
    required this.selectedCategories,
    required this.onChanged,
  });

  final Set<String> selectedCategories;
  final ValueChanged<Set<String>> onChanged;

  static const _categories = <(String, String)>[
    ('encounters', 'Visits'),
    ('labs', 'Labs'),
    ('prescriptions', 'Meds'),
    ('imaging', 'Imaging'),
    ('consent', 'Access'),
  ];

  @override
  Widget build(BuildContext context) {
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          FilterChip(
            label: const Text('All'),
            selected: selectedCategories.isEmpty,
            onSelected: (_) => onChanged(const <String>{}),
          ),
          for (final (key, label) in _categories) ...[
            SizedBox(width: dimens.xs),
            FilterChip(
              label: Text(label),
              selected: selectedCategories.contains(key),
              onSelected: (selected) {
                final next = Set<String>.from(selectedCategories);
                if (selected) {
                  next.add(key);
                } else {
                  next.remove(key);
                }
                onChanged(next);
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// High-contrast critical lab result indicator chip (never color-only: icon + label).
class CriticalLabBadge extends StatelessWidget {
  const CriticalLabBadge({
    super.key,
    this.label = 'Critical lab',
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wumi = Theme.of(context).extension<WumiColors>();
    final dimens =
        Theme.of(context).extension<WumiDimens>() ?? WumiDimens.defaults;
    final fg = wumi?.labCritical ?? scheme.error;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? fg.withValues(alpha: 0.18)
        : (wumi?.labCriticalBg ?? scheme.errorContainer);

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs / 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: Border.all(color: fg.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.priority_high, size: 14, color: fg),
          SizedBox(width: dimens.xs / 2),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
