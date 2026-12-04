import 'package:flutter/material.dart';

import '../../../bluetooth/devices/effects/Processor.dart';
import '../../theme.dart';
import '../neon.dart';

class EffectChainButton extends StatelessWidget {
  final ProcessorInfo effectInfo;
  final bool enabled;
  final bool selected;
  final bool reorderable;
  final Color color;
  final GestureTapCallback? onTap;
  final GestureTapCallback? onDoubleTap;
  final int index;

  const EffectChainButton(
      {Key? key,
      required this.effectInfo,
      required this.enabled,
      required this.selected,
      required this.color,
      this.onTap,
      this.onDoubleTap,
      required this.index,
      required this.reorderable})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    Color _color = enabled ? color : AppColors.textDisabled;

    // Only two visual states: an active processor is always fully lit (the
    // former selected style), and a switched-off processor stays dormant even
    // when it is the selected slot.
    final BoxDecoration buttonDecoration = enabled
        ? BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            border: Border.all(color: AppColors.accent, width: 1.5),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _color.withValues(alpha: 0.42),
                AppColors.surfaceContainerHigh,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: _color.withValues(alpha: 0.60),
                blurRadius: 16,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: AppColors.accent.withValues(alpha: 0.45),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          )
        : Neon.dormantBox(radius: 8);

    return ReorderableDragStartListener(
      index: index,
      child: AspectRatio(
        aspectRatio: 0.8,
        child: FittedBox(
          fit: BoxFit.fitHeight,
          child: Semantics(
            label: effectInfo.longName,
            selected: selected,
            child: GestureDetector(
              onTap: onTap,
              onHorizontalDragStart: reorderable ? null : (details) {},
              onVerticalDragStart: (details) {
                onDoubleTap?.call();
              },
              child: Transform.translate(
                offset: Offset(0, selected ? -5 : 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      padding: const EdgeInsets.all(3),
                      decoration: buttonDecoration,
                      child: Icon(
                        effectInfo.icon,
                        //size: 30,
                        color: enabled
                            ? AppColors.textPrimary
                            : AppColors.textDisabled,
                        shadows: enabled
                            ? Neon.iconGlow(
                                _color,
                                alpha: 0.50,
                                blur: 8,
                              )
                            : null,
                      ),
                    ),
                    ExcludeSemantics(
                      child: Text(
                        effectInfo.shortName,
                        style: TextStyle(
                            fontSize: 10,
                            color: enabled
                                ? AppColors.textPrimary
                                : AppColors.textDisabled),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
