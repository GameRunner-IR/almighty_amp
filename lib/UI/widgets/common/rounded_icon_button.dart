import 'package:flutter/material.dart';

import '../../theme.dart';

class RoundedIconButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget icon;
  final String? tooltip;
  final double borderRadius;

  const RoundedIconButton(
      {Key? key,
      this.onPressed,
      required this.icon,
      this.tooltip,
      this.borderRadius = 6})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Container(
      decoration: BoxDecoration(
        color: enabled
            ? AppColors.accent.withValues(alpha: 0.14)
            : AppColors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: enabled
              ? AppColors.accent.withValues(alpha: 0.55)
              : AppColors.outlineVariant,
        ),
      ),
      child: IconTheme(
        data: IconThemeData(
          color: enabled ? AppColors.accent : AppColors.textDisabled,
        ),
        child: IconButton(
          constraints: ButtonTheme.of(context).constraints,
          icon: icon,
          onPressed: onPressed,
          tooltip: tooltip,
        ),
      ),
    );
  }
}
