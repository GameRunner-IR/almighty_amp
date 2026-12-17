// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty8BT.dart';
import 'package:almighty_amp/platform/simpleSharedPrefs.dart';
import 'package:almighty_amp/utilities/list_extenstions.dart';
import 'package:undo/undo.dart';

import 'bleMidiHandler.dart';

import 'ble_controllers/BLEController.dart';
import '../platform/windows_bluetooth_audio_manager.dart';
import 'devices/NuxConstants.dart';
import 'devices/NuxDevice.dart';
import 'devices/NuxMighty2040BT.dart';
import 'devices/NuxMighty20Mk2.dart';
import 'devices/NuxMighty40Mk2.dart';
import 'devices/NuxMighty60Mk2.dart';
import 'devices/NuxMightyLite.dart';
import 'devices/NuxMightyLiteMk2.dart';
import 'devices/NuxMightyPlugAir.dart';
import 'devices/NuxMightyPlugPro.dart';
import 'devices/NuxMightySpace.dart';
import 'devices/effects/Processor.dart';

enum DeviceConnectionState {
  connectionBegin,
  presetsLoaded,
  connectionComplete,
  disconnected,
}

class NuxDiagnosticData {
  String device = "";
  bool connected = false;
  String lastNuxPreset = "";

  Map<String, dynamic> toMap(bool includeJsonPreset) {
    var data = <String, dynamic>{};
    data['device'] = device;
    data['connected'] = connected;
    data['lastNuxPreset'] = lastNuxPreset;

    if (includeJsonPreset) {
      data['jsonPreset'] = NuxDeviceControl.instance().device.presetToJson();
    }

    return data;
  }
}

class NuxDeviceControl extends ChangeNotifier {
  static final NuxDeviceControl _nuxDeviceControl = NuxDeviceControl._();

  final BLEMidiHandler _midiHandler = BLEMidiHandler.instance();

  factory NuxDeviceControl.instance() {
    return _nuxDeviceControl;
  }

  NuxDiagnosticData diagData = NuxDiagnosticData();

  //holds current device
  late NuxDevice _device;
  StreamSubscription<List<int>>? rxSubscription;
  Timer? batteryTimer;

  //Preset Name Stuff
  String _presetName = "";
  String presetCategory = "";
  String presetUUID = "";

  String get presetName => _presetName;
  set presetName(String name) {
    _presetName = name;
    presetNameNotifier.value = name;
  }

  ValueNotifier presetNameNotifier = ValueNotifier<String>("");
  ValueNotifier<double> masterVolumeNotifier = ValueNotifier<double>(100);

  double _masterVolume = 100;

  ChangeStack get changes => device.selectedPatch.changes;

  bool developer = false;
  Function(List<int>)? onDataReceiveDebug;

  double get masterVolume {
    if (device.fakeMasterVolume) {
      return _masterVolume;
    } else {
      return device.selectedPatch.volume;
    }
  }

  set masterVolume(double vol) {
    masterVolumeNotifier.value = vol;
    if (device.fakeMasterVolume) {
      _masterVolume = vol;
      if (isConnected) {
        device.sendAmpLevel();
      }
    } else {
      device.selectedPatch.volume = vol;
    }
  }

  //connect status control
  final StreamController<DeviceConnectionState> _connectStatus =
      StreamController.broadcast();
  final StreamController<int> _batteryPercentage =
      StreamController<int>.broadcast();

  Stream<DeviceConnectionState> get connectStatus => _connectStatus.stream;
  Stream<int> get batteryPercentage => _batteryPercentage.stream;

  bool get isConnected => _midiHandler.connectedDevice != null;

  /// Remote id of the amp whose connection attempt is still in flight.
  /// Repeated advertisements of the same device are ignored while it is set.
  String? _pendingConnectionId;

  //list of all different nux devices
  final List<NuxDevice> _deviceInstances = <NuxDevice>[];

  List<NuxDevice> get deviceList => _deviceInstances;

  List<String> deviceBLEName() {
    var names = <String>[];
    for (int i = 0; i < _deviceInstances.length; i++) {
      names.addAll(_deviceInstances[i].productBLENames);
    }
    return names;
  }

  List<String> get deviceNameList {
    var names = <String>[];
    for (int i = 0; i < _deviceInstances.length; i++) {
      names.add(_deviceInstances[i].productNameShort);
    }
    return names;
  }

  int get deviceIndex {
    for (int i = 0; i < _deviceInstances.length; i++) {
      if (_device == _deviceInstances[i]) return i;
    }
    return 0;
  }

  set deviceIndex(int index) {
    _clearAllDevicesStack();
    clearPresetData();
    _device = _deviceInstances[index];

    updateDiagnosticsData();
    SharedPrefs().setValue(SettingsKeys.device, _device.productStringId);
    SharedPrefs().setValue(SettingsKeys.deviceVersion, _device.productVersion);
    notifyListeners();
  }

  List<String> get deviceVersionsList {
    var names = <String>[];
    for (int i = 0; i < device.getAvailableVersions(); i++) {
      names.add(device.getProductNameVersion(i));
    }
    return names;
  }

  int get deviceFirmwareVersion => device.productVersion;

  set deviceFirmwareVersion(int ver) {
    _clearDeviceStack();
    clearPresetData();
    device.setFirmwareVersionByIndex(ver);
    SharedPrefs().setValue(SettingsKeys.deviceVersion, ver);
  }

  NuxDevice deviceFromBLEId(String id) {
    for (int i = 0; i < _deviceInstances.length; i++) {
      if (_deviceInstances[i].productBLENames.containsPartial(id)) {
        return _deviceInstances[i];
      }
    }

    //return plug/air by default
    return _deviceInstances[0];
  }

  String getDeviceNameFromId(String id) {
    for (int i = 0; i < _deviceInstances.length; i++) {
      if (_deviceInstances[i].productStringId == id) {
        return _deviceInstances[i].productNameShort;
      }
    }
    return "Unknown";
  }

  NuxDevice? getDeviceFromId(String id) {
    for (int i = 0; i < _deviceInstances.length; i++) {
      if (_deviceInstances[i].productStringId == id) return _deviceInstances[i];
    }
    return null;
  }

  NuxDevice? getDeviceFromPresetClass(String presetClass) {
    for (int i = 0; i < _deviceInstances.length; i++) {
      if (_deviceInstances[i].presetClass == presetClass) {
        return _deviceInstances[i];
      }
    }
    return null;
  }

  _clearDeviceStack({NuxDevice? device}) {
    bool notify = device == null;
    device ??= _device;
    for (int i = 0; i < device.channelsCount; i++) {
      device.presets[i].changes.clearHistory();
    }

    if (notify) notifyListeners();
  }

  _clearAllDevicesStack() {
    for (int i = 0; i < _deviceInstances.length; i++) {
      _clearDeviceStack(device: _deviceInstances[i]);
    }
  }

  undoStackChanged() {
    notifyListeners();
  }

  void clearPresetData() {
    presetName = "";
    presetCategory = "";
    presetUUID = "";
  }

  forceNotifyListeners() {
    notifyListeners();
  }

  factory NuxDeviceControl() {
    return _nuxDeviceControl;
  }

  NuxDeviceControl._() {
    _midiHandler.setAmpDeviceIdProvider(deviceBLEName);
    _midiHandler.status.listen(_statusListener);

    //create all supported devices
    _deviceInstances.add(NuxMightyPlug(this));
    _deviceInstances.add(NuxMightyPlugPro(this));
    _deviceInstances.add(NuxMightySpace(this));
    _deviceInstances.add(NuxMighty8BT(this));
    _deviceInstances.add(NuxMighty2040BT(this));
    _deviceInstances.add(NuxMighty20Mk2(this));
    _deviceInstances.add(NuxMighty40Mk2(this));
    _deviceInstances.add(NuxMighty60Mk2(this));
    _deviceInstances.add(NuxMightyLite(this));
    _deviceInstances.add(NuxMightyLiteMk2(this));

    //make it read from config
    String dev = SharedPrefs().getValue(
      SettingsKeys.device,
      _deviceInstances[0].productStringId,
    );

    _device = getDeviceFromId(dev) ?? _deviceInstances[0];

    int ver = SharedPrefs().getValue(
      SettingsKeys.deviceVersion,
      _device.getAvailableVersions() - 1,
    );
    _device.setFirmwareVersionByIndex(ver);

    updateDiagnosticsData(connected: false);

    if (device.fakeMasterVolume) {
      masterVolume = SharedPrefs().getValue(SettingsKeys.masterVolume, 100.0);
    }

    for (int i = 0; i < _deviceInstances.length; i++) {
      var dev = _deviceInstances[i];
      dev.parameterChanged.stream.listen(parameterChangedListener);
      _deviceInstances[i].effectChanged.stream.listen(effectChangedListener);
      _deviceInstances[i].effectSwitched.stream.listen(effectSwitchedListener);
      _deviceInstances[i].slotSwapped.stream.listen(slotSwappedListener);
    }
  }

  void _statusListener(statusValue) {
    switch (statusValue) {
      case MidiSetupStatus.deviceFound:
        // check if this is valid nux device
        debugPrint("Devices found ${_midiHandler.nuxDevices}");
        final autoSwitch =
            SharedPrefs().getValue(SettingsKeys.autoSwitchDevice, false);
        // Don't autoconnect on manual scan.
        if (_midiHandler.manualScan) break;

        // Prefer the selected device. When auto-switch is enabled, fall back to
        // any other supported NUX amp if the selected one was not discovered.
        BLEScanResult? selectedMatch;
        BLEScanResult? otherMatch;
        for (final dev in _midiHandler.nuxDevices) {
          final matchesSelected =
              _device.productBLENames.containsPartial(dev.device.name);
          if (matchesSelected) {
            selectedMatch ??= dev;
          } else {
            otherMatch ??= dev;
          }
        }

        if (selectedMatch != null) {
          _connectAmpDevice(selectedMatch.device);
        } else if (autoSwitch && otherMatch != null) {
          debugPrint(
            'NuxDeviceControl: selected ${_device.productNameShort} not found; '
            'auto-switching to ${otherMatch.device.name}',
          );
          _connectAmpDevice(otherMatch.device);
        } else if (otherMatch != null) {
          debugPrint(
            'NuxDeviceControl: skipping auto-connect to ${otherMatch.device.name} '
            '(selected=${_device.productNameShort}, autoSwitchDevice=off)',
          );
        }
        break;
      case MidiSetupStatus.deviceConnected:
        _pendingConnectionId = null;
        _clearDeviceStack();

        //find which device connected
        if (isConnected) {
          debugPrint("${_midiHandler.connectedDevice!.name} connected");
          _device = deviceFromBLEId(_midiHandler.connectedDevice!.name);

          updateDiagnosticsData(connected: true);
          SharedPrefs().setValue(SettingsKeys.device, _device.productStringId);
          //can't set version yet, firmware is unknown
          notifyListeners();
          _onConnect();
        }
        break;
      case MidiSetupStatus.deviceDisconnected:
        _pendingConnectionId = null;
        _clearDeviceStack();
        updateDiagnosticsData(connected: false);
        notifyListeners();
        _onDisconnect();
        break;
      default:
        break;
    }
  }

  /// Starts one connection per discovered amp.
  ///
  /// BLE advertisements repeat continuously, so the same remote id can be
  /// reported many times while a connection is still being established. The
  /// pending id guard keeps the caller in step with the controller's guard.
  Future<void> _connectAmpDevice(BLEDevice device) async {
    final id = device.id;
    if (_pendingConnectionId == id) return;
    if (_midiHandler.connectedDevice != null) return;

    _pendingConnectionId = id;
    try {
      await connectAmpDevice(device);
    } catch (e) {
      debugPrint('NuxDeviceControl: connection attempt failed: $e');
    } finally {
      // Only release a guard that still belongs to this attempt and only when
      // it did not end in a usable connection. A newer attempt keeps its guard.
      if (_pendingConnectionId == id && _midiHandler.connectedDevice == null) {
        _pendingConnectionId = null;
      }
    }
  }

  /// Public BLE connect entry point used by UI and auto-connect.
  ///
  /// On Windows, when the workaround setting is enabled, this temporarily
  /// disconnects the selected amp's Bluetooth audio endpoint before BLE connect
  /// and restores it after connect success/failure only when it was connected
  /// before this operation.
  Future<void> connectAmpDevice(BLEDevice device) async {
    final targetDevice = deviceFromBLEId(device.name);
    final manager = WindowsBluetoothAudioManager.instance;
    debugPrint(
      '${WindowsBluetoothAudioManager.logPrefix} BLE connect requested '
      'for ${device.name} (${device.id}); workaroundEnabled=${manager.isEnabled}',
    );

    if (!manager.isEnabled) {
      await _midiHandler.connectToDevice(device);
      return;
    }

    await manager.runWithTemporaryDisconnect<void>(
      device: targetDevice,
      connectedBleName: device.name,
      reason: 'ble-connect:${device.name}',
      restoreOnError: true,
      operation: () async {
        debugPrint(
          '${WindowsBluetoothAudioManager.logPrefix} starting BLE connection to ${device.name}',
        );
        final connection = await _midiHandler.connectToDevice(device);
        if (connection == null) {
          throw StateError(
            'BLE connection did not complete for ${device.name}',
          );
        }
        debugPrint(
          '${WindowsBluetoothAudioManager.logPrefix} BLE connection established for ${device.name}',
        );
      },
    );
  }

  void _onConnect() {
    clearPresetData();
    device.onConnect();
    _connectStatus.add(DeviceConnectionState.connectionBegin);
    rxSubscription = _midiHandler.registerDataListener(_onDataReceive);

    requestFirmwareVersion();
  }

  void _onDisconnect() {
    batteryTimer?.cancel();
    rxSubscription?.cancel();
    clearPresetData();
    device.onDisconnect();
    debugPrint("Device disconnected");
    _connectStatus.add(DeviceConnectionState.disconnected);
  }

  void _onDataReceive(List<int> data) {
    if (developer) onDataReceiveDebug?.call(data);
    _device.communication.onDataReceive(data);
  }

  void _onBatteryTimer(Timer? t) {
    device.communication.requestBatteryStatus();
  }

  void requestFirmwareVersion() async {
    await Future.delayed(const Duration(seconds: 1));
    var data = device.communication.createFirmwareMessage();
    if (data.isNotEmpty) {
      sendBLEData(data);
    } else {
      onFirmwareVersionReady();
    }
  }

  void onFirmwareVersionReady() {
    device.communication.performNextConnectionStep();
  }

  void onConnectionStepReady() {
    if (device.communication.isConnectionReady()) {
      if (device.batterySupport) {
        batteryTimer = Timer.periodic(
          const Duration(seconds: 15),
          _onBatteryTimer,
        );
        _onBatteryTimer(null);
      }
      device.sendAmpLevel();
      _connectStatus.add(DeviceConnectionState.connectionComplete);
      debugPrint("Device connection complete");
      notifyListeners();
    } else {
      device.communication.performNextConnectionStep();
    }
  }

  bool isConnectionComplete() {
    return device.communication.isConnectionReady();
  }

  void onPresetsReady() {
    _connectStatus.add(DeviceConnectionState.presetsLoaded);
  }

  //for some reason we should not ask for presets immediately
  void requestPresetDelayed(int? delay) async {
    await Future.delayed(Duration(milliseconds: delay ?? 400));
    requestPreset(0);
  }

  void requestPreset(int index) {
    sendBLEData(_device.communication.requestPresetByIndex(index));
  }

  void onBatteryPercentage(int val) {
    _batteryPercentage.add(val);
  }

  //preset editing listeners
  void parameterChangedListener(Parameter param) {
    if (!isConnected) return;
    sendParameter(param, false);
  }

  void changeDeviceChannel(int programNumber) {
    if (!isConnected) return;
    sendBLEData(device.communication.setChannel(programNumber));
  }

  void effectChangedListener(int slot) {
    sendFullEffectSettings(slot, true);
  }

  void effectSwitchedListener(int slot) {
    device.communication.sendSlotEnabledState(slot);
  }

  void slotSwappedListener(int slot) {
    device.communication.sendSlotOrder();
  }

  void sendFullEffectSettings(int slot, bool force) {
    if (!isConnected) return;
    var preset = device.selectedPatch;
    var fxid = preset.getFXIDFromSlot(slot);
    if (!device.cabinetSupport &&
        fxid.value == PresetDataIndexPlugPro.Head_iCAB) {
      return;
    }
    Processor effect;
    int index;

    effect = preset.getEffectsForSlot(
      slot,
    )[preset.getSelectedEffectForSlot(slot)];
    index = effect.nuxIndex;

    //check if preset switchable
    bool switchable = preset.slotSwitchable(slot);
    bool enabled = preset.slotEnabled(slot);
    bool distinctCCodes =
        effect.midiCCSelectionValue != effect.midiCCEnableValue;
    //send parameters only if the effect is on OR is not switchable off
    bool send = !switchable || (switchable && enabled) || force;
    send = true; //still buggy, fix it first

    //send effect type
    if (effect.midiCCSelectionValue >= 0) {
      if (distinctCCodes) {
        if (device.presets[0].getEffectsForSlot(slot).length > 1) {
          device.communication.sendSlotEffect(slot, index);
        }
      } else {
        device.communication.sendSlotEnabledState(slot);
      }
    }

    //send parameters
    if (send) {
      for (int i = 0; i < effect.parameters.length; i++) {
        sendParameter(effect.parameters[i], false);
      }
    }

    //send switched
    if (switchable && distinctCCodes) {
      device.communication.sendSlotEnabledState(slot);
    }
  }

  void sendFullPresetSettings() {
    if (!isConnected) return;

    BLEMidiHandler.instance().clearDataQueue();
    if (!device.fakeMasterVolume) {
      device.selectedPatch.sendVolume();
    }

    for (var i = 0; i < device.processorList.length; i++) {
      sendFullEffectSettings(i, false);
    }

    if (device.reorderableFXChain) {
      device.communication.sendSlotOrder();
    }
  }

  void resetToChannelDefaults() {
    changeDeviceChannel(device.selectedProgramNumber);
    sendFullPresetSettings();
  }

  List<int> sendParameter(Parameter param, bool returnOnly) {
    int outVal;

    //implement master volume
    if (device.fakeMasterVolume && param.masterVolume) {
      outVal = param.masterVolMidiValue;
    } else {
      outVal = param.midiValue;
    }
    var data = createCCMessage(param.midiCC, outVal);
    if (!returnOnly) sendBLEData(data);
    return data;
  }

  void saveNuxPreset() async {
    if (!isConnected) return;
    double vol = 0;
    if (device.fakeMasterVolume) {
      vol = masterVolume;
      if (vol < 100) {
        _masterVolume = 100;
        device.sendAmpLevel();
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }

    device.communication.saveCurrentPreset(device.selectedNuxIndex);

    if (device.fakeMasterVolume) {
      _masterVolume = vol;
    }
    requestPreset(device.selectedNuxIndex);
  }

  void resetNuxPresets() async {
    if (!isConnected) return;
    device.communication.sendReset();

    //show loading popup
    if (device.presetSaveSupport) {
      await Future.delayed(const Duration(seconds: 3));
      _connectStatus.add(DeviceConnectionState.connectionBegin);
      requestPresetDelayed(3000);
    }
  }

  void sendBLEData(List<int> data) {
    _midiHandler.sendData(data);
  }

  List<int> createCCMessage(int controlNumber, int value) {
    var msg = List<int>.filled(5, 0);
    msg[0] = 0x80;
    msg[1] = 0x80;
    msg[2] = MidiMessageValues.controlChange;
    msg[3] = controlNumber;
    msg[4] = value;
    return msg;
  }

  void updateDiagnosticsData({
    bool? connected,
    String? nuxPreset,
    bool includeJsonPreset = false,
  }) {
    if (nuxPreset != null) diagData.lastNuxPreset = nuxPreset;

    diagData.device = "${_device.productName} ${_device.productVersion}";
    if (connected != null) diagData.connected = connected;

    /*
    Sentry.configureScope((scope) {
      scope.setTag(
          "nuxDevice", "${_device.productName} ${_device.productVersion}");
      scope.setContexts('NUX', diagData.toMap(includeJsonPreset));
    });*/
  }

  NuxDevice get device => _device;
}
