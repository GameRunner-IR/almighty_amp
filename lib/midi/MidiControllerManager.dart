import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';
import 'package:almighty_amp/midi/UsbMidiManager.dart';
import 'package:almighty_amp/midi/controllers/BleMidiController.dart';
import 'package:almighty_amp/midi/controllers/HidController.dart';
import 'package:path/path.dart' as path;

import '../bluetooth/ble_controllers/BLEController.dart';
import '../platform/platformUtils.dart';
import '../platform/midi_banks_storage.dart';
import 'BleMidiManager.dart';
import 'ControllerConstants.dart';
import 'controllers/MidiController.dart';
import 'midiScanDiagnostics.dart';

typedef MidiDataOverride = void Function(
    MidiController ctrl, int code, int? sliderValue, String name);

class MidiControllerManager extends ChangeNotifier {
  static final MidiControllerManager _controller = MidiControllerManager._();

  late BleMidiManager _bleMidiManager;
  late UsbMidiManager _usbMidiManager;

  bool get isScanning => _bleMidiManager.isScanning;
  List<MidiController> get controllers => _controllers;
  final List<MidiController> _controllers = [];

  late MidiController _hidController;

  MidiDataOverride? dataOverride;

  final StreamController<HotkeyControl> _midiCommandController =
      StreamController<HotkeyControl>.broadcast();

  Stream<HotkeyControl> get controllerStream => _midiCommandController.stream;

  //file stuff for saving controller assignments
  static const controllersFile = "midicontrollers.json";

  String filePath = "";
  late Directory? storageDirectory;
  late File _controllersFile;
  List<dynamic> _controllersData = [];

  factory MidiControllerManager() {
    return _controller;
  }

  MidiControllerManager._() {
    _bleMidiManager = BleMidiManager(_onHotkeyReceived);
    _usbMidiManager = UsbMidiManager(_onHotkeyReceived, scanUsb);
    _hidController = HidController(_onHotkeyReceived);
    _controllers.add(_hidController);
    _bleMidiManager.addListener(_onBleMidiManagerChanged);
    loadConfig().then(
      (_) async {
        await Future.delayed(const Duration(seconds: 1));
        scanUsb();
      },
    );

    BLEMidiHandler.instance().status.listen(_statusListener);
  }

  void _statusListener(MidiSetupStatus statusValue) {
    switch (statusValue) {
      case MidiSetupStatus.deviceFound:
        // Generic BLE-MIDI controllers are registered through BleMidiManager;
        // discovery must not auto-connect during a manual scan.
        break;
      default:
        break;
    }
  }

  startScan() {
    MidiScanDiagnostics().log(
      'LIST',
      'startScan requested: clearing list and scanning USB + BLE',
    );
    notifyListeners();
    _controllers.clear();

    //add the hid controller by default
    _controllers.add(_hidController);
    _loadControllerHotkeys(_hidController);
    _logVisibleDevices();

    //scan for usb midi devices
    scanUsb();

    _bleMidiManager.startScan();
  }

  scanUsb() {
    MidiScanDiagnostics().log('USB', 'scanUsb triggered');
    _usbMidiManager.getDevices().then(_connectAvailableUsbDevices);
  }

  stopScan() {
    MidiScanDiagnostics().log('LIST', 'stopScan requested');
    _bleMidiManager.stopScan();
    _logVisibleDevices();
    notifyListeners();
  }

  _connectAvailableUsbDevices(List<MidiController> devices) {
    final diag = MidiScanDiagnostics();
    diag.log('USB', 'registering ${devices.length} USB MIDI controller(s)');
    for (var dev in devices) {
      if (_controllers.contains(dev)) {
        _controllers.remove(dev);
      }
      _controllers.add(dev);
      dev.setOnStatus(onControllerStatus);
      dev.setOnDataReceived(onControllerData);
      final hasConfig = _loadControllerHotkeys(dev) == true;
      if (hasConfig && !dev.connected) {
        diag.log(
          'USB',
          'auto-connecting "${dev.name}" (saved hotkeys found)',
        );
        dev.connect();
      }
    }
    _logVisibleDevices();
    notifyListeners();
  }

  Future<void> connectAvailableBLEDevices() async {
    // The shared BLE transport keeps a single link, so connect one controller
    // at a time and stop after the first success. Firing every connect at once
    // would invalidate earlier attempts and leave orphaned links.
    if (_controllers.any((c) => c is BleMidiController && c.connected)) return;
    for (final c in _controllers) {
      if (c is! BleMidiController) continue;
      if (await c.connect()) return;
    }
  }

  _onBleMidiManagerChanged() {
    final added = <String>[];
    //check for new device
    for (var dev in _bleMidiManager.controllers) {
      if (!_controllers.contains(dev)) {
        _controllers.add(dev);
        dev.setOnStatus(onControllerStatus);
        dev.setOnDataReceived(onControllerData);
        _loadControllerHotkeys(dev);
        added.add(dev.name);
      }
    }
    if (added.isNotEmpty) {
      MidiScanDiagnostics().log(
        'LIST',
        'added BLE controller(s): ${added.join(", ")}',
      );
    }
    _logVisibleDevices();
    notifyListeners();
  }

  /// Logs the current "Available Devices" list in a stable, de-duplicated way
  /// so the in-app diagnostics show exactly what the page renders.
  void _logVisibleDevices() {
    final names = _controllers
        .map((c) =>
            '"${c.name}" [${c.type.name}]${c.connected ? " connected" : ""}')
        .join(', ');
    MidiScanDiagnostics().logScanResult(
      'visible-list',
      _controllers
          .map((c) => '${c.name}|${c.type.name}|${c.connected}')
          .join('|'),
      'Available Devices (${_controllers.length}): '
      '${_controllers.isEmpty ? "empty" : names}',
    );
  }

  onControllerStatus(MidiController ctrl, ControllerStatus status) {
    notifyListeners();
  }

  onControllerData(MidiController ctrl, List<int> data) {
    bool consumed = false;
    int code = 0;
    int? value = 0;
    String name = "";
    for (int i = 0; i < data.length - 1; i++) {
      //check midi message start
      if (data[i] >= 0x80 && data[i + 1] < 0x80) {
        int status = data[i] & 0xf0;
        switch (status) {
          case MidiConstants.NoteOn:
            if (data.length - i < 3) break;
            code = data[i] << 16 | data[i + 1] << 8;
            value = data[i + 2];
            if (value == 0) return;
            if (dataOverride != null) {
              name = "NO ${data[i + 1].toRadixString(16)}";
            }
            consumed = true;
            break;
          case MidiConstants.PolyAfterTouch:
            if (data.length - i < 3) break;
            code = data[i] << 8 | data[i + 1] << 8;
            value = data[i + 2];
            if (dataOverride != null) {
              name = "PKP ${data[i + 1].toRadixString(16).padLeft(2, '0')}";
            }
            consumed = true;
            break;
          case MidiConstants.ControlChange:
            if (data.length - i < 3) break;
            code = data[i] << 16 | data[i + 1] << 8 | data[i + 2];
            value = data[i + 2];
            if (dataOverride != null) {
              name =
                  "CC ${data[i + 1].toRadixString(16).padLeft(2, '0')} ${data[i + 2].toRadixString(16).padLeft(2, '0')}";
            }
            consumed = true;
            break;
          case MidiConstants.ProgramChange:
            if (data.length - i < 2) break;
            code = data[i] << 16 | data[i + 1] << 8;
            value = null;

            if (dataOverride != null) {
              name = "PC ${data[i + 1].toRadixString(16).padLeft(2, '0')}";
            }
            consumed = true;
            break;
          case MidiConstants.ChannelPressure:
            if (data.length - i < 2) break;
            code = data[i] << 8;
            value = data[i + 1];
            name = "CP";
            consumed = true;
            break;
          case MidiConstants.PitchBend:
            if (data.length - i < 3) break;
            code = data[i] << 8;
            value = data[i + 1] | data[i + 2] << 7;
            name = "PB";
            consumed = true;
            break;
        }
      }
      if (consumed) break;
    }

    //decode message
    _onControlMessage(ctrl, code, value, name);
  }

  onHIDData(RawKeyEvent event) {
    _onControlMessage(_hidController, event.physicalKey.usbHidUsage, null,
        event.logicalKey.keyLabel);
  }

  _onControlMessage(
      MidiController ctrl, int code, int? sliderValue, String name) {
    //do whatever you do
    if (dataOverride != null) {
      dataOverride!.call(ctrl, code, sliderValue, name);
    } else {
      //execute function
      var hk = ctrl.getHotkeyByCode(code, false);
      final handled =
          MidiBanksStorage().handleHotkey(ctrl, code, hk, sliderValue);
      if (handled) return;
      hk?.execute(sliderValue);
    }
  }

  overrideOnData(MidiDataOverride override) {
    dataOverride = override;
  }

  cancelOnDataOverride() {
    dataOverride = null;
  }

  Future<void> loadConfig() async {
    await _getDirectory();

    try {
      var exists = await _controllersFile.exists();
      if (exists) {
        var ctrlJson = await _controllersFile.readAsString();
        _controllersData = json.decode(ctrlJson);
        _loadControllerHotkeys(_hidController);
      }
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  saveConfig() async {
    //generate controllers data
    _controllersData.clear();

    //while json encode does this, it's needed here as well
    //so prepare it manually
    for (var c in _controllers) {
      _controllersData.add(c.toJson());
    }

    String jsonData = json.encode(_controllersData);
    await _controllersFile.writeAsString(jsonData);
  }

  _getDirectory() async {
    storageDirectory = await PlatformUtils.getAppDataDirectory();
    filePath = path.join(storageDirectory?.path ?? "", controllersFile);
    _controllersFile = File(filePath);
  }

  bool _loadControllerHotkeys(MidiController ctrl) {
    for (var config in _controllersData) {
      if (config is Map<String, dynamic>) {
        if (config["name"] == ctrl.name) {
          ctrl.fromJson(config, _onHotkeyReceived);
          return true;
        }
      }
    }
    return false;
  }

  void _onHotkeyReceived(HotkeyControl hotkey) {
    _midiCommandController.add(hotkey);
  }
}
