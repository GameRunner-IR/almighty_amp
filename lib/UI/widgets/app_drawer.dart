import 'package:flutter/material.dart';
import 'package:almighty_amp/UI/app_tabs.dart';
import 'package:almighty_amp/UI/widgets/NuxAppBar.dart';
import 'package:almighty_amp/UI/widgets/VolumeDrawer.dart';

import '../theme.dart';

class AppDrawer extends StatefulWidget {
  final void Function(int) onSwitchPageIndex;
  final int currentIndex;
  final List<AppTab> tabs;

  const AppDrawer({
    required this.onSwitchPageIndex,
    required this.currentIndex,
    required this.tabs,
    Key? key,
  }) : super(key: key);

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  static const expandedState = "expandedState";

  bool isExpanded = false;
  bool isBottomDrawerOpen = false;
  bool expandChildren = false;

  @override
  void initState() {
    super.initState();
    isExpanded = PageStorage.of(context)
            .readState(context, identifier: expandedState) as bool? ??
        false;
    expandChildren = isExpanded;
  }

  void _onExpandChange(bool expand) {
    isExpanded = expand;
    PageStorage.of(context)
        .writeState(context, isExpanded, identifier: expandedState);
    if (isExpanded == false) expandChildren = false;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        if (details.delta.dx > 5) {
          //open
          _onExpandChange(true);
        } else if (details.delta.dx < -5) {
          //close
          _onExpandChange(false);
        }
      },
      child: AnimatedContainer(
        color: AppColors.surface,
        onEnd: () {
          if (isExpanded) expandChildren = true;
          setState(() {});
        },
        duration: const Duration(milliseconds: 200),
        width: isExpanded ? 230 : 56,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MAAppBar(
                elevation: 0,
                expanded: expandChildren,
                showExpandButton: true,
                onExpandStateChanged: _onExpandChange,
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < widget.tabs.length; i++)
                        _DrawerTile(
                          tileIndex: i,
                          tab: widget.tabs[i],
                          onSwitchPageIndex: widget.onSwitchPageIndex,
                          currentIndex: widget.currentIndex,
                          expanded: expandChildren,
                        ),
                    ],
                  ),
                ),
              ),
              if (isExpanded)
                BottomDrawer(
                  isBottomDrawerOpen: isBottomDrawerOpen,
                  onExpandChange: (val) => setState(() {
                    isBottomDrawerOpen = val;
                  }),
                  child: const VolumeSlider(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerTile extends StatelessWidget {
  final int tileIndex;
  final AppTab tab;
  final int currentIndex;
  final bool expanded;
  final void Function(int p1) onSwitchPageIndex;

  const _DrawerTile(
      {Key? key,
      required this.onSwitchPageIndex,
      required this.currentIndex,
      required this.tileIndex,
      required this.tab,
      required this.expanded})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color =
        tileIndex == currentIndex ? colorScheme.primary : AppColors.textSecondary;
    if (expanded) {
      return ListTile(
        selected: tileIndex == currentIndex,
        title: Text(tab.label),
        leading: Icon(tab.icon),
        minLeadingWidth: 10,
        onTap: () => onSwitchPageIndex(tileIndex),
      );
    } else {
      return Padding(
        padding: const EdgeInsets.all(4),
        child: IconButton(
            onPressed: () => onSwitchPageIndex(tileIndex),
            icon: Icon(
              tab.icon,
              color: color,
            )),
      );
    }
  }
}
