import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';

import '../bluetooth/ble_controllers/BLEController.dart';
import 'ControllerConstants.dart';
import 'MidiControllerManager.dart';
import 'controllers/BleMidiController.dart';
import 'midiScanDiagnostics.dart';

class BleMidiManager extends ChangeNotifier {
  //List<MidiDevice> _devices = [];

  bool get isScanning => BLEMidiHandler.instance().isScanning;
  bool _firstTimeScanned = false;
  final Function(HotkeyControl) onHotkeyReceived;

  List<BleMidiController> get controllers => _controllers;
  final List<BleMidiController> _controllers = [];

  bool usbMidiSupported = false;

  StreamSubscription<bool>? _bleScanSub;

  BleMidiManager(this.onHotkeyReceived) {
    BLEMidiHandler.instance().status.listen(_bleStatusListener);
  }

  void startScan() {
    if (BLEMidiHandler.instance().isScanning) {
      MidiScanDiagnostics().log(
        'BLE',
        'BleMidiManager.startScan ignored: a scan is already running',
      );
      return;
    }

    for (int i = controllers.length - 1; i >= 0; i--) {
      if (!controllers[i].connected) controllers.removeAt(i);
    }
    MidiScanDiagnostics().log(
      'BLE',
      'BleMidiManager.startScan: kept ${controllers.length} connected '
      'controller(s), starting scan',
    );

    _bleScanSub =
        BLEMidiHandler.instance().isScanningStream.listen(_scanStatusListener);
    BLEMidiHandler.instance().startScanning(true);
  }

  void stopScan() {
    BLEMidiHandler.instance().stopScanning();
    _unsubscribeScanListener();
  }

  void createControllers() {
    var ctrls = BLEMidiHandler.instance().controllerDevices;
    for (var ctl in ctrls) {
      var blectl = BleMidiController(ctl, onHotkeyReceived);
      if (!_controllers.contains(blectl)) {
        _controllers.add(blectl);
        MidiScanDiagnostics().log(
          'BLE',
          'registered controller "${blectl.name}" id=${blectl.id}',
        );
      }
    }
  }

  void _unsubscribeScanListener() {
    _bleScanSub?.cancel();
  }

  void _scanStatusListener(bool scanning) {
    if (scanning == false) _unsubscribeScanListener();
    notifyListeners();
  }

  void _bleStatusListener(MidiSetupStatus status) {
    switch (status) {
      case MidiSetupStatus.bluetoothOff:
        // TODO: Handle this case.
        break;
      case MidiSetupStatus.deviceIdle:
        if (!_firstTimeScanned) {
          _firstTimeScanned = true;
          unawaited(MidiControllerManager().connectAvailableBLEDevices());
        }
        break;
      case MidiSetupStatus.deviceSearching:
        // TODO: Handle this case.
        break;
      case MidiSetupStatus.deviceFound:
        createControllers();
        break;
      case MidiSetupStatus.deviceConnecting:
        // TODO: Handle this case.
        break;
      case MidiSetupStatus.deviceConnected:
        // TODO: Handle this case.
        break;
      case MidiSetupStatus.deviceDisconnected:
        // TODO: Handle this case.
        break;
      case MidiSetupStatus.unknown:
        // TODO: Handle this case.
        break;
    }

    notifyListeners();
  }
}
