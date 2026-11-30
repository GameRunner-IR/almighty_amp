import 'package:flutter/material.dart';

import '../bluetooth/devices/NuxDevice.dart';
import 'mightierIcons.dart';

/// Every top-level page, in the order used by both the bottom bar and drawer.
enum AppTab {
  editor,
  presets,
  drums,
  jamTracks,
  looper,
  settings,
}

/// Returns the visible tabs for [device].
///
/// The Looper is a dedicated page only for the Mighty MKII family. Other
/// devices keep the original five-tab layout.
List<AppTab> appTabsForDevice(NuxDevice device) {
  return <AppTab>[
    AppTab.editor,
    AppTab.presets,
    AppTab.drums,
    AppTab.jamTracks,
    if (device.supportsLooperTab) AppTab.looper,
    AppTab.settings,
  ];
}

/// Keeps a selected tab index valid after the device (and tab count) changes.
int clampTabIndex(int index, int tabCount) {
  if (tabCount <= 0) return 0;
  if (index < 0) return 0;
  if (index >= tabCount) return tabCount - 1;
  return index;
}

extension AppTabPresentation on AppTab {
  String get label {
    switch (this) {
      case AppTab.editor:
        return 'Editor';
      case AppTab.presets:
        return 'Presets';
      case AppTab.drums:
        return 'Drums';
      case AppTab.jamTracks:
        return 'Jam Tracks';
      case AppTab.looper:
        return 'Looper';
      case AppTab.settings:
        return 'Settings';
    }
  }

  IconData get icon {
    switch (this) {
      case AppTab.editor:
        return MightierIcons.sliders;
      case AppTab.presets:
        return Icons.list;
      case AppTab.drums:
        return MightierIcons.drum;
      case AppTab.jamTracks:
        return Icons.queue_music;
      case AppTab.looper:
        return MightierIcons.repeat;
      case AppTab.settings:
        return Icons.settings;
    }
  }
}
