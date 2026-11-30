import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:almighty_amp/UI/app_tabs.dart';
import 'package:almighty_amp/UI/pages/drumsPage.dart';
import 'package:almighty_amp/UI/pages/mk2LooperPage.dart';
import 'package:almighty_amp/UI/utils.dart';
import 'package:almighty_amp/UI/widgets/NuxAppBar.dart';

import '../bluetooth/NuxDeviceControl.dart';
import '../bluetooth/bleMidiHandler.dart';
import '../bluetooth/ble_controllers/BLEController.dart';
import '../main.dart';
import '../midi/MidiControllerManager.dart';
import '../platform/platformUtils.dart';
import 'pages/jamTracks.dart';
import 'pages/presetEditor.dart';
import 'pages/settings.dart';
import 'popups/alertDialogs.dart';
import 'theme.dart';
import 'widgets/VolumeDrawer.dart';
import 'widgets/app_drawer.dart';
import 'widgets/bottomBar.dart';
import 'widgets/common/nestedWillPopScope.dart';
import 'widgets/presets/preset_list/presetList.dart';

class MainTabs extends StatefulWidget {
  final MidiControllerManager midiMan = MidiControllerManager();

  MainTabs({Key? key}) : super(key: key);

  @override
  State<MainTabs> createState() => MainTabsState();
}

class MainTabsState extends State<MainTabs> with TickerProviderStateMixin {
  int _currentIndex = 0;
  late BuildContext dialogContext;
  late TabController controller;
  late TabVisibilityController _visibilityController;
  late List<AppTab> _appTabs;
  late List<Widget> _tabs;

  bool isBottomDrawerOpen = false;

  bool connectionFailed = false;
  late Timer _timeout;
  StateSetter? dialogSetState;

  @override
  void initState() {
    if (!AppThemeConfig.allowRotation) {
      SystemChrome.setPreferredOrientations(
          [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight
      ]);
    }

    super.initState();

    // Handlers are indexed by tab position; Presets stays at index 1 and the
    // Looper is inserted before Settings, so six slots cover every layout.
    _visibilityController = TabVisibilityController(6);

    _appTabs = appTabsForDevice(NuxDeviceControl.instance().device);
    _tabs = _createTabs(_appTabs);

    controller =
        TabController(initialIndex: 0, length: _tabs.length, vsync: this);

    // controller.addListener(() {
    //   setState(() {
    //     _visibilityController.onTabChanged(_currentIndex, controller.index);
    //     _currentIndex = controller.index;
    //   });
    // });

    NuxDeviceControl.instance().connectStatus.listen(connectionStateListener);
    NuxDeviceControl.instance().addListener(onDeviceChanged);

    BLEMidiHandler.instance().initBle(bleErrorHandler);
  }

  List<Widget> _createTabs(List<AppTab> tabs) {
    return tabs.map((tab) {
      switch (tab) {
        case AppTab.editor:
          return const PresetEditor();
        case AppTab.presets:
          return PresetList(
              visibilityEventHandler:
                  _visibilityController.getEventHandler(1));
        case AppTab.drums:
          return const DrumsPage();
        case AppTab.jamTracks:
          return const JamTracks();
        case AppTab.looper:
          return const MightyMk2LooperPage();
        case AppTab.settings:
          return const Settings();
      }
    }).toList();
  }

  void bleErrorHandler(BleError error, dynamic data) {
    {
      switch (error) {
        case BleError.unavailable:
          if (!PlatformUtils.isIOS) {
            AlertDialogs.showInfoDialog(context,
                title: "Warning!",
                description: "Your device does not support bluetooth!",
                confirmButton: "OK");
          }
          break;
        case BleError.permissionDenied:
          AlertDialogs.showLocationPrompt(context, false, null);
          break;
        case BleError.locationServiceOff:
          AlertDialogs.showInfoDialog(context,
              title: "Location service is disabled!",
              description:
                  "Please, enable location service. It is required for Bluetooth connection to work.",
              confirmButton: "OK");
          break;
        case BleError.scanPermissionDenied:
          AlertDialogs.showInfoDialog(context,
              title: "Bluetooth permissions required!",
              description:
                  "Please, grant bluetooth scan and connect permissions. They are required for Almighty Amp to work.",
              confirmButton: "OK");
          break;
      }
    }
  }

  @override
  void dispose() {
    NuxDeviceControl.instance().removeListener(onDeviceChanged);
    controller.dispose();
    super.dispose();
  }

  void onConnectionTimeout() async {
    connectionFailed = true;
    if (dialogSetState != null) {
      dialogSetState?.call(() {});
      await Future.delayed(const Duration(seconds: 3));
      Navigator.pop(context);
      dialogSetState = null;
      BLEMidiHandler.instance().disconnectDevice();
    }
  }

  void connectionStateListener(DeviceConnectionState event) {
    switch (event) {
      case DeviceConnectionState.connectionBegin:
        if (dialogSetState != null) break;
        connectionFailed = false;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (BuildContext context) {
            dialogContext = context;
            return StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                dialogSetState = setState;
                return NestedWillPopScope(
                  onWillPop: () => Future.value(false),
                  child: Dialog(
                    backgroundColor: Colors.grey[700],
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (!connectionFailed)
                            const CircularProgressIndicator.adaptive(),
                          if (connectionFailed)
                            const Icon(
                              Icons.error,
                              color: Colors.red,
                            ),
                          const SizedBox(
                            width: 8,
                          ),
                          Text(connectionFailed
                              ? "Connection Failed!"
                              : "Connecting"),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );

        //setup a timer in case something fails
        _timeout = Timer(const Duration(seconds: 10), onConnectionTimeout);

        break;
      case DeviceConnectionState.presetsLoaded:
        //if the device is connected in this step, then it's
        //just a reset, not connect
        if (NuxDeviceControl.instance().isConnectionComplete()) {
          dialogSetState = null;
          if (_timeout.isActive) {
            _timeout.cancel();
            Navigator.pop(context);
          }
        }
        debugPrint("presets loaded");
        break;
      case DeviceConnectionState.connectionComplete:
        dialogSetState = null;
        if (_timeout.isActive) {
          _timeout.cancel();
          Navigator.pop(context);
        }
        break;
      case DeviceConnectionState.disconnected:
        break;
    }
  }

  Future<bool> _willPopCallback() async {
    Completer<bool> confirmation = Completer<bool>();
    AlertDialogs.showConfirmDialog(context,
        title: "Exit Almighty Amp?",
        cancelButton: "No",
        confirmButton: "Yes",
        confirmColor: Colors.red,
        description: "Are you sure?", onConfirm: (val) {
      if (val) {
        //disconnect device if connected
        BLEMidiHandler.instance().disconnectDevice();
      }
      confirmation.complete(val);
    });
    return confirmation.future;
  }

  void onDeviceChanged() {
    final newTabs = appTabsForDevice(NuxDeviceControl.instance().device);
    if (newTabs.length != _appTabs.length) {
      // Preserve the selected page when Looper is inserted or removed.
      final currentTab = _appTabs[_currentIndex];
      final newIndex = newTabs.indexOf(currentTab);
      _currentIndex = newIndex >= 0
          ? newIndex
          : clampTabIndex(_currentIndex, newTabs.length);
      _appTabs = newTabs;
      _tabs = _createTabs(_appTabs);
      controller.dispose();
      controller = TabController(
          initialIndex: _currentIndex, length: _tabs.length, vsync: this);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final layoutMode = getLayoutMode(mediaQuery);

    //WARNING: Workaround for a flutter bug - if the app is started with screen off,
    //one of the widgets throws an exception and the app scaffold is empty
    if (screenWidth < 10) return const SizedBox();
    return PageStorage(
      bucket: bucketGlobal,
      child: FocusScope(
        autofocus: true,
        onKey: (node, event) {
          if (event.runtimeType.toString() == 'RawKeyDownEvent' &&
              event.logicalKey.keyId != 0x100001005) {
            MidiControllerManager().onHIDData(event);
          }
          return KeyEventResult.skipRemainingHandlers;
        },
        child: NestedWillPopScope(
          onWillPop: _willPopCallback,
          child: Scaffold(
            resizeToAvoidBottomInset: controller.index == 1,
            appBar: layoutMode != LayoutMode.navBar ? null : const MAAppBar(),
            body: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Row(
                  children: [
                    if (layoutMode == LayoutMode.drawer)
                      AppDrawer(
                        onSwitchPageIndex: _onSwitchPageIndex,
                        currentIndex: _currentIndex,
                        tabs: _appTabs,
                      ),
                    Expanded(
                      child: layoutMode == LayoutMode.navBar
                          ? TabBarView(
                              physics: const NeverScrollableScrollPhysics(),
                              controller: controller,
                              children: _tabs,
                            )
                          : _tabs.elementAt(_currentIndex),
                    ),
                  ],
                ),
                if (layoutMode != LayoutMode.drawer && _currentIndex != 3)
                  BottomDrawer(
                    isBottomDrawerOpen: isBottomDrawerOpen,
                    onExpandChange: (val) => setState(() {
                      isBottomDrawerOpen = val;
                    }),
                    child: VolumeSlider(),
                  ),
              ],
            ),
            bottomNavigationBar: layoutMode == LayoutMode.navBar
                ? GestureDetector(
                    onVerticalDragUpdate: _onBottomBarSwipe,
                    child: BottomBar(
                      index: _currentIndex,
                      tabs: _appTabs,
                      onTap: _onSwitchPageIndex,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  void _onBottomBarSwipe(DragUpdateDetails details) {
    if (details.delta.dy < 0) {
      //open
      setState(() {
        isBottomDrawerOpen = true;
      });
    } else {
      //close
      setState(() {
        isBottomDrawerOpen = false;
      });
    }
  }

  void _onSwitchPageIndex(int index) {
    setState(() {
      _visibilityController.onTabChanged(_currentIndex, index);
      _currentIndex = index;
      controller.animateTo(_currentIndex);
    });
  }
}

class TabVisibilityEventHandler {
  void Function()? onTabSelected;
  void Function()? onTabDeselected;
}

class TabVisibilityController {
  late List<TabVisibilityEventHandler> eventHandlers;
  TabVisibilityController(int tabAmount) {
    eventHandlers =
        List.generate(tabAmount, (index) => TabVisibilityEventHandler());
  }

  TabVisibilityEventHandler getEventHandler(int tab) {
    return eventHandlers[tab];
  }

  void onTabChanged(int oldTab, int newTab) {
    eventHandlers[oldTab].onTabDeselected?.call();
    eventHandlers[newTab].onTabSelected?.call();
  }
}
