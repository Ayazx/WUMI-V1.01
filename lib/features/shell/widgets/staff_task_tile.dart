import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';

/// A whole-row navigation target for the next task in a staff workspace.
class StaffTaskTile extends StatelessWidget {
  const StaffTaskTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Card(
      margin: EdgeInsetsDirectional.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.border),
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: ListTile(
        contentPadding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
        leading: Icon(icon, color: colors.primary),
        title: Text(label, style: Theme.of(context).textTheme.titleSmall),
        trailing: Icon(
          Directionality.of(context) == TextDirection.rtl
              ? Symbols.chevron_left
              : Symbols.chevron_right,
        ),
        onTap: onTap,
      ),
    );
  }
}
