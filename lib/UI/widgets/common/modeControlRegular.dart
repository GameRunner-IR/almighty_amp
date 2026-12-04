import 'package:flutter/material.dart';

import '../../theme.dart';
import '../neon.dart';

class ModeControlRegular extends StatelessWidget {
  final List<String> options;
  final int selected;
  final void Function(int index)? onSelected;
  final TextStyle? textStyle;
  final bool illuminated;
  const ModeControlRegular(
      {super.key,
      required this.options,
      required this.selected,
      this.onSelected,
      this.textStyle,
      this.illuminated = false});

  Widget _modeButton(String mode) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Text(mode, style: textStyle),
    );
  }

  @override
  Widget build(BuildContext context) {
    List<bool> active =
        List.generate(options.length, (i) => i == selected ? true : false);
    final Widget buttons = ToggleButtons(
      fillColor: AppColors.accent,
      selectedBorderColor: AppColors.accent,
      borderColor: AppColors.outline,
      color: AppColors.textMuted,
      selectedColor: AppColors.onAccent,
      borderRadius: BorderRadius.circular(8),
      isSelected: active,
      onPressed: onSelected,
      children: [
        for (var i = 0; i < options.length; i++) _modeButton(options[i])
      ],
    );
    if (!illuminated) return buttons;
    return NeonGlow(
      color: AppColors.accent,
      alpha: 0.40,
      blur: 12,
      borderRadius: BorderRadius.circular(8),
      child: buttons,
    );
  }
}
