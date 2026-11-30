import 'package:flutter/foundation.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:almighty_amp/midi/MidiControllerManager.dart';
import 'package:almighty_amp/midi/controllers/UsbMidiController.dart';

import '../platform/platformUtils.dart';
import 'ControllerConstants.dart';
import 'controllers/MidiController.dart';

class UsbMidiManager {
  List<MidiDevice> _devices = [];
  final Function(HotkeyControl) onHotkeyReceived;
  final Function() onMidiDeviceFound;

  final List<UsbMidiController> _controllers = [];

  bool usbMidiSupported = false;

  UsbMidiManager(this.onHotkeyReceived, this.onMidiDeviceFound) {
    _init();
  }

  _init() async {
    if (PlatformUtils.isAndroid) {
      var deviceInfoPlugin = DeviceInfoPlugin();
      final androidInfo = await deviceInfoPlugin.androidInfo;
      usbMidiSupported = (androidInfo.version.sdkInt) >= 23;
    } else if (PlatformUtils.isIOS) {
      //TODO: Check if all ios versions support midi
      usbMidiSupported = true;
    }
    if (usbMidiSupported) {
      MidiCommand().onMidiDataReceived!.listen(_onDataReceive);
      MidiCommand().onMidiSetupChanged!.listen(_onMidiSetupChanged);
    }
  }

  Future<List<MidiController>> getDevices() async {
    if (!usbMidiSupported) return [];
    _devices = await MidiCommand().devices ?? [];

    _controllers.clear();
    for (var dev in _devices) {
      var udev = UsbMidiController(dev, onHotkeyReceived);
      _controllers.add(udev);
    }
    return _controllers;
  }

  // connectToDevice(MidiDevice device) {
  //   MidiCommand().connectToDevice(device);
  // }

  _onMidiSetupChanged(MidiSetupChange change) {
    // Mapped from the old string events:
    // deviceFound -> onMidiDeviceFound, deviceLost -> checkForDisconnection,
    // deviceOpened / onDeviceStatusChanged had no action.
    var ctls = MidiControllerManager().controllers;

    switch (change) {
      case MidiSetupChange.deviceAppeared:
        onMidiDeviceFound();
        break;
      case MidiSetupChange.deviceDisappeared:
      case MidiSetupChange.deviceDisconnected:
        for (var ctl in ctls) {
          if (ctl is UsbMidiController) ctl.checkForDisconnection();
        }
        break;
      case MidiSetupChange.deviceConnected:
      case MidiSetupChange.deviceStateChanged:
        break;
    }
    debugPrint("OnMidiSetupChanged: ${change.name}");
  }

  _onDataReceive(MidiDataReceivedEvent event) {
    //find which device this belongs to
    var ctls = MidiControllerManager().controllers;
    for (var ctl in ctls) {
      if (ctl.id == event.device.id) {
        (ctl as UsbMidiController).onDataReceivedLoopback(event.message.data);
      }
    }
  }
}
