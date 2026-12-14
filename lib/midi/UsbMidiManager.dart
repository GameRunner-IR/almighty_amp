import 'package:flutter/foundation.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:almighty_amp/midi/MidiControllerManager.dart';
import 'package:almighty_amp/midi/controllers/UsbMidiController.dart';

import '../platform/platformUtils.dart';
import 'ControllerConstants.dart';
import 'controllers/MidiController.dart';
import 'midiScanDiagnostics.dart';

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
    final diag = MidiScanDiagnostics();
    diag.log(
      'USB-INIT',
      'platform android=${PlatformUtils.isAndroid} '
      'ios=${PlatformUtils.isIOS} windows=${PlatformUtils.isWindows} '
      'web=${PlatformUtils.isWeb}',
    );
    try {
      if (PlatformUtils.isAndroid) {
        var deviceInfoPlugin = DeviceInfoPlugin();
        final androidInfo = await deviceInfoPlugin.androidInfo;
        usbMidiSupported = (androidInfo.version.sdkInt) >= 23;
        diag.log(
          'USB-INIT',
          'android sdkInt=${androidInfo.version.sdkInt} '
          'model=${androidInfo.model} usbMidiSupported=$usbMidiSupported '
          '(requires SDK 23+)',
        );
      } else if (PlatformUtils.isIOS) {
        //TODO: Check if all ios versions support midi
        usbMidiSupported = true;
        diag.log('USB-INIT', 'iOS detected: usbMidiSupported=true');
      } else {
        diag.log(
          'USB-INIT',
          'USB MIDI disabled on this platform '
          '(support: Android 6+/iOS only)',
        );
      }
      if (usbMidiSupported) {
        MidiCommand().onMidiDataReceived?.listen(_onDataReceive);
        MidiCommand().onMidiSetupChanged?.listen(_onMidiSetupChanged);
        diag.log('USB-INIT', 'subscribed to MIDI data/setup events');
      }
    } catch (e, stackTrace) {
      diag.error('USB-INIT', 'initializing USB MIDI failed: $e');
      debugPrint('$stackTrace');
    }
  }

  Future<List<MidiController>> getDevices() async {
    final diag = MidiScanDiagnostics();
    if (!usbMidiSupported) {
      diag.log('USB', 'USB MIDI enumeration skipped: not supported here');
      return [];
    }
    try {
      _devices = await MidiCommand().devices ?? [];
    } catch (e, stackTrace) {
      diag.error('USB', 'enumerating MIDI devices failed: $e');
      debugPrint('$stackTrace');
      return [];
    }

    _controllers.clear();
    for (var dev in _devices) {
      var udev = UsbMidiController(dev, onHotkeyReceived);
      _controllers.add(udev);
    }

    final detail = _devices.isEmpty
        ? 'none reported by the platform'
        : _devices
            .map((d) => '"${d.name}" id=${d.id} type=${d.type.name} '
                'connected=${d.connected} '
                'in=${d.inputPorts.length} out=${d.outputPorts.length}')
            .join('; ');
    diag.logScanResult(
      'usb-devices',
      _devices.map((d) => '${d.id}|${d.name}').join('|'),
      'USB MIDI devices (${_devices.length}): $detail',
    );

    return _controllers;
  }

  // connectToDevice(MidiDevice device) {
  //   MidiCommand().connectToDevice(device);
  // }

  _onMidiSetupChanged(MidiSetupChange change) {
    MidiScanDiagnostics().log(
      'USB',
      'MIDI setup change: ${change.name} '
      '(visible controllers=${MidiControllerManager().controllers.length})',
    );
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
    var matched = false;
    for (var ctl in ctls) {
      if (ctl.id == event.device.id) {
        matched = true;
        (ctl as UsbMidiController).onDataReceivedLoopback(event.message.data);
      }
    }
    if (!matched) {
      MidiScanDiagnostics().logScanResult(
        'usb-data-${event.device.id}',
        '',
        'MIDI data received from an unlisted device '
        '"${event.device.name}" id=${event.device.id}',
      );
    }
  }
}
