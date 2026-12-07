// Shared BLE transport for every platform, backed by open_blue_plus.
//
// The NUX protocol lives in NuxDeviceControl and devices/communication; this
// file only maps BLE discovery, connection, GATT and notification events to
// the BLEController contract used by the application.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:open_blue_plus/open_blue_plus.dart' as obp;

import '../../utilities/list_extenstions.dart';
import 'BLEController.dart';

class OpenBluePlusScanResult extends BLEScanResult {
  @override
  String get id => (device as OpenBluePlusBleDevice).id;

  @override
  String get name => (device as OpenBluePlusBleDevice).name;

  OpenBluePlusScanResult(obp.ScanResult result)
      : super() {
    device = OpenBluePlusBleDevice(
      result.device,
      OpenBluePlusController.nameFor(result),
    );
  }
}

class OpenBluePlusBleDevice extends BLEDevice {
  final obp.BleDevice device;
  final String _name;

  OpenBluePlusBleDevice(this.device, this._name);

  @override
  String get name => _name;

  @override
  String get id => device.id.toLowerCase();

  @override
  Stream<BleDeviceState> get state => device.connectionState.map((state) {
        switch (state) {
          case obp.DeviceConnectionState.disconnected:
            return BleDeviceState.disconnected;
          case obp.DeviceConnectionState.connecting:
            return BleDeviceState.connecting;
          case obp.DeviceConnectionState.connected:
            return BleDeviceState.connected;
          case obp.DeviceConnectionState.disconnecting:
            return BleDeviceState.disconnecting;
        }
      });
}

class OpenBluePlusController extends BLEController {
  static final obp.BleUuid _midiServiceUuid =
      obp.BleUuid(BLEController.midiServiceGuid);
  static final obp.BleUuid _midiCharacteristicUuid =
      obp.BleUuid(BLEController.midiCharacteristicGuid);

  StreamSubscription<obp.AdapterState>? _adapterStateSubscription;
  StreamSubscription<bool>? _scanningStatusSubscription;
  StreamSubscription<obp.ScanResult>? _scanSubscription;
  StreamSubscription<obp.DeviceConnectionState>? _connectionSubscription;

  OpenBluePlusBleDevice? _connectedDevice;
  obp.BleCharacteristic? _midiCharacteristic;

  bool _connectInProgress = false;
  bool _disconnectInProgress = false;

  /// True while a failed attempt's teardown is still running. New attempts are
  /// rejected until it finishes so repeated advertisements cannot race cleanup.
  bool _cleanupInProgress = false;

  bool _linkUp = false;
  bool _dataReady = false;

  /// Incremented for every attempt and every cleanup. Events carrying an older
  /// generation belong to an attempt that is no longer active.
  int _connectionAttempt = 0;

  /// Id reserved by the in-flight attempt.
  String? _pendingDeviceId;

  /// Ids already announced to the caller. They stay reserved through a teardown
  /// so replayed advertisements cannot start another connection.
  final Set<String> _announcedNuxIds = <String>{};
  final Set<String> _announcedControllerIds = <String>{};

  /// Tracks the scan started when Bluetooth becomes available. Manual scans
  /// from Settings are stopped by the caller and must not be stopped here.
  bool _autoScanActive = false;

  OpenBluePlusController(List<String> forcedDevices) : super(forcedDevices);

  static String nameFor(obp.ScanResult result) {
    final candidates = <String?>[
      result.advertisement.localName,
      result.device.advName,
      result.device.name,
    ];
    for (final candidate in candidates) {
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return result.device.id;
  }

  @override
  BLEDevice? get connectedDevice => _connectedDevice;

  @override
  Future init(ScanResultsCallback callback) async {
    await super.init(callback);

    final ble = obp.BleManager.instance;
    _adapterStateSubscription = ble.adapterState.listen(_onAdapterStateChanged);
    _scanningStatusSubscription =
        ble.isScanning.listen((scanning) => setScanningStatus(scanning));
    _scanSubscription = ble.onScanResult.listen(_onScanResult);

    bleState = ble.adapterStateNow == obp.AdapterState.on
        ? BleState.on
        : BleState.off;
    setMidiSetupStatus(MidiSetupStatus.deviceIdle);

    // Start auto-connect scan on app launch when Bluetooth is already on.
    // The adapter-state listener only catches later transitions.
    if (bleState == BleState.on) {
      _startAutoScan();
    }
  }

  @override
  Future<bool> isAvailable() async {
    final ble = obp.BleManager.instance;
    if (!await ble.isSupported) return false;
    try {
      await ble.waitUntilOn(timeout: const Duration(seconds: 5));
      return true;
    } catch (e) {
      debugPrint('OpenBluePlus: adapter not ready: $e');
      return false;
    }
  }

  void _onAdapterStateChanged(obp.AdapterState state) {
    debugPrint('OpenBluePlus: adapter state changed: ${state.name}');
    switch (state) {
      case obp.AdapterState.on:
        bleState = BleState.on;
        _startAutoScan();
        break;
      case obp.AdapterState.turningOn:
        bleState = BleState.off;
        break;
      case obp.AdapterState.turningOff:
      case obp.AdapterState.unknown:
        bleState = BleState.off;
        _stopAutoScan();
        break;
      case obp.AdapterState.off:
      case obp.AdapterState.unavailable:
      case obp.AdapterState.unauthorized:
        bleState = BleState.off;
        _announcedNuxIds.clear();
        _announcedControllerIds.clear();
        _stopAutoScan();
        setMidiSetupStatus(MidiSetupStatus.bluetoothOff);
        break;
    }
  }

  void _startAutoScan() {
    if (_autoScanActive) return;
    if (_cleanupInProgress || _connectInProgress || _connectedDevice != null) {
      return;
    }
    _autoScanActive = true;
    _beginScan();
  }

  void _stopAutoScan() {
    if (!_autoScanActive) return;
    _autoScanActive = false;
    stopScanning();
  }

  void _onScanResult(obp.ScanResult result) {
    final name = nameFor(result);
    final id = result.device.id.toLowerCase();
    final devNames = deviceListProvider.call();

    final nux = <BLEScanResult>[];
    final controllers = <BLEScanResult>[];
    final scanResult = OpenBluePlusScanResult(result);

    if (devNames.containsPartial(name)) {
      nux.add(scanResult);
    } else {
      final advertisedMidi = result.advertisement.serviceUuids.any(
        (uuid) => uuid.value == BLEController.midiServiceGuid,
      );
      final forced = forcedDevices.contains(
            result.advertisement.localName ?? '',
          ) ||
          forcedDevices.contains(name);
      if (advertisedMidi || forced) controllers.add(scanResult);
    }

    if (nux.isEmpty && controllers.isEmpty) return;
    onScanResults(nux, controllers);

    if (_cleanupInProgress) return;
    final isNux = nux.isNotEmpty;
    final announced = isNux ? _announcedNuxIds : _announcedControllerIds;
    final alreadyAnnounced = announced.contains(id);
    announced.add(id);
    if (!alreadyAnnounced) setMidiSetupStatus(MidiSetupStatus.deviceFound);
  }

  @override
  void startScanning() {
    // Manual scans replace an automatic scan; the caller owns their lifetime.
    _autoScanActive = false;
    _beginScan();
  }

  void _beginScan() {
    if (bleState == BleState.off) return;
    setMidiSetupStatus(MidiSetupStatus.deviceSearching);

    // Scan unfiltered and classify the results in _onScanResult, like the old
    // controller did. A platform-side keyword filter can drop a device whose
    // name is not resolved until its scan response, including MIDI controllers
    // that advertise the MIDI service under an unknown name.
    obp.BleManager.instance
        .startScan(
      webOptionalServices: [_midiServiceUuid],
      timeout: const Duration(seconds: 8),
      allowDuplicates: true,
    )
        .then((_) {
      if (_connectedDevice == null && !_connectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceIdle);
      }
    }).catchError((Object e, StackTrace stackTrace) {
      debugPrint('OpenBluePlus: scan failed: $e\n$stackTrace');
      if (_connectedDevice == null && !_connectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceIdle);
      }
    });
  }

  @override
  void stopScanning() {
    obp.BleManager.instance.stopScan().catchError((Object e) {
      debugPrint('OpenBluePlus: stopScan failed: $e');
    });
  }

  @override
  Future<BLEConnection?> connectToDevice(BLEDevice device) async {
    final ownDevice = device as OpenBluePlusBleDevice;
    final bleDevice = ownDevice.device;
    final deviceId = ownDevice.id;

    if (bleState != BleState.on) return null;
    if (_disconnectInProgress || _cleanupInProgress) {
      debugPrint('OpenBluePlus: denying connect during teardown');
      return null;
    }

    final ampDevice = deviceListProvider.call().containsPartial(ownDevice.name);
    if (ampDevice &&
        (_connectInProgress ||
            _connectedDevice != null ||
            _pendingDeviceId == deviceId)) {
      debugPrint('OpenBluePlus: denying secondary connection');
      return null;
    }

    final generation = ++_connectionAttempt;
    _pendingDeviceId = deviceId;
    _connectInProgress = true;
    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;

    stopScanning();
    setMidiSetupStatus(MidiSetupStatus.deviceConnecting);

    await _connectionSubscription?.cancel();
    if (generation != _connectionAttempt) return null;
    _connectionSubscription = bleDevice.connectionState.listen(
      (state) => _onConnectionStateChanged(state, generation),
      onError: (Object error) =>
          debugPrint('OpenBluePlus: connection state error: $error'),
    );

    try {
      await bleDevice.connect(
        timeout: const Duration(seconds: 5),
        autoConnect: false,
        transport: obp.BleTransport.le,
      );
      if (generation != _connectionAttempt) return null;

      if (!await _waitForLinkUp(generation, bleDevice)) {
        debugPrint('OpenBluePlus: no confirmed link before GATT discovery');
        if (generation == _connectionAttempt) {
          await _abortConnection(generation, bleDevice);
        }
        return null;
      }
      if (generation != _connectionAttempt) return null;

      final services = await bleDevice.discoverServices();
      if (generation != _connectionAttempt) return null;

      obp.BleCharacteristic? midiCharacteristic;
      for (final service in services) {
        if (service.uuid != _midiServiceUuid) continue;
        midiCharacteristic = service.characteristic(_midiCharacteristicUuid);
        if (midiCharacteristic != null) break;
      }

      if (midiCharacteristic == null) {
        debugPrint('OpenBluePlus: MIDI service/characteristic not found');
        await _abortConnection(generation, bleDevice);
        return null;
      }
      if (!_linkUp || !bleDevice.isConnected) {
        debugPrint('OpenBluePlus: link lost during GATT discovery');
        await _abortConnection(generation, bleDevice);
        return null;
      }

      // Create the value stream before enabling notifications so values that
      // arrive immediately after the CCCD write are retained by lastValueStream.
      final dataStream = midiCharacteristic.lastValueStream
          .map<List<int>>((value) => List<int>.from(value));
      _midiCharacteristic = midiCharacteristic;

      if (!await _enableNotifications(midiCharacteristic, generation)) {
        if (generation != _connectionAttempt) return null;
        await _abortConnection(generation, bleDevice);
        return null;
      }
      if (generation != _connectionAttempt) return null;
      if (!_linkUp || !bleDevice.isConnected) {
        debugPrint('OpenBluePlus: link lost while enabling notifications');
        await _abortConnection(generation, bleDevice);
        return null;
      }

      if (ampDevice) _connectedDevice = device;
      _pendingDeviceId = null;
      _connectInProgress = false;
      _stopAutoScan();

      if (ampDevice) {
        debugPrint('OpenBluePlus: amp connected ${ownDevice.name}');
        setMidiSetupStatus(MidiSetupStatus.deviceConnected);
      }
      return BLEConnection(dataStream);
    } catch (e) {
      debugPrint('OpenBluePlus: connection initialization failed: $e');
      if (generation == _connectionAttempt) {
        await _abortConnection(generation, bleDevice);
      }
      return null;
    }
  }

  void _onConnectionStateChanged(
    obp.DeviceConnectionState state,
    int generation,
  ) {
    if (generation != _connectionAttempt) return;
    debugPrint('OpenBluePlus: connection state changed: ${state.name}');
    if (state == obp.DeviceConnectionState.connected) {
      _linkUp = true;
      return;
    }
    if (state != obp.DeviceConnectionState.disconnected) return;

    // The connectionState stream emits an initial disconnected value when it
    // is listened to. Only a link that was actually established is a teardown.
    final wasEstablished = _linkUp || _connectedDevice != null;
    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    if (!wasEstablished) return;

    if (_connectedDevice != null) {
      _connectedDevice = null;
      _announcedNuxIds.clear();
        _announcedControllerIds.clear();
      if (!_disconnectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
      }
    }
  }

  Future<bool> _waitForLinkUp(
    int generation,
    obp.BleDevice bleDevice,
  ) async {
    if (generation != _connectionAttempt) return false;
    if (_linkUp && bleDevice.isConnected) return true;

    final linkEvent = Completer<obp.DeviceConnectionState>();
    final subscription = bleDevice.connectionState.listen(
      (state) {
        if (state == obp.DeviceConnectionState.connected &&
            !linkEvent.isCompleted) {
          linkEvent.complete(state);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!linkEvent.isCompleted) linkEvent.completeError(error, stackTrace);
      },
      cancelOnError: true,
    );

    try {
      final state = await linkEvent.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => obp.DeviceConnectionState.disconnected,
      );
      if (generation != _connectionAttempt) return false;
      if (state != obp.DeviceConnectionState.connected) return false;
      if (!_linkUp && bleDevice.isConnected) _linkUp = true;
      return _linkUp && bleDevice.isConnected;
    } catch (e) {
      debugPrint('OpenBluePlus: waiting for link-up failed: $e');
      return false;
    } finally {
      await subscription.cancel();
    }
  }

  static bool _isAdapterOffError(Object error) =>
      error is obp.BleException && error.code == 'adapter_off';

  Future<void> _waitForAdapterOn(int generation) async {
    final ble = obp.BleManager.instance;
    await ble.waitUntilOn(timeout: const Duration(seconds: 3));
    if (generation != _connectionAttempt) {
      throw const obp.BleException('connect_failed', 'superseded attempt');
    }
  }

  Future<bool> _enableNotifications(
    obp.BleCharacteristic characteristic,
    int generation,
  ) async {
    if (!await obp.BleManager.instance.isSupported) return false;
    if (obp.BleManager.instance.adapterStateNow != obp.AdapterState.on) {
      try {
        await _waitForAdapterOn(generation);
      } catch (e) {
        debugPrint('OpenBluePlus: adapter wait before notify failed: $e');
        return false;
      }
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      if (generation != _connectionAttempt) return false;
      try {
        await characteristic.setNotify(true);
        _dataReady = true;
        return true;
      } catch (e) {
        debugPrint('OpenBluePlus: enabling notifications failed: $e');
        if (generation != _connectionAttempt) return false;
        if (attempt == 1 || !_isAdapterOffError(e)) return false;
        try {
          await _waitForAdapterOn(generation);
        } catch (waitError) {
          debugPrint(
            'OpenBluePlus: adapter wait for notify retry failed: $waitError',
          );
          return false;
        }
      }
    }
    return false;
  }

  Future<void> _abortConnection(
    int generation,
    obp.BleDevice bleDevice,
  ) async {
    if (generation != _connectionAttempt || _cleanupInProgress) return;

    _connectionAttempt++;
    _cleanupInProgress = true;

    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    _connectedDevice = null;

    await _connectionSubscription?.cancel();
    _connectionSubscription = null;

    try {
      await bleDevice.disconnect();
    } catch (e) {
      debugPrint('OpenBluePlus: cleanup disconnect failed: $e');
    } finally {
      final ownsFinalState = generation + 1 == _connectionAttempt;
      _cleanupInProgress = false;
      if (ownsFinalState) {
        _connectInProgress = false;
        _pendingDeviceId = null;
        _announcedNuxIds.clear();
        _announcedControllerIds.clear();
        setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
      }
    }
  }

  @override
  StreamSubscription<List<int>> registerDataListener(
    Function(List<int>) listener,
  ) {
    final characteristic = _midiCharacteristic;
    if (characteristic == null || !_dataReady) {
      return const Stream<List<int>>.empty().listen(listener);
    }
    return characteristic.lastValueStream
        .map<List<int>>((value) => List<int>.from(value))
        .listen(listener);
  }

  @override
  Future<void> disconnectDevice() async {
    final ownDevice = _connectedDevice;
    if (ownDevice == null) return;
    if (_disconnectInProgress || _cleanupInProgress) return;

    _disconnectInProgress = true;
    try {
      await ownDevice.device.disconnect();
    } catch (e) {
      debugPrint('OpenBluePlus: disconnect failed: $e');
    } finally {
      _connectionAttempt++;
      await _connectionSubscription?.cancel();
      _connectionSubscription = null;
      _midiCharacteristic = null;
      _connectInProgress = false;
      _linkUp = false;
      _dataReady = false;
      _connectedDevice = null;
      _pendingDeviceId = null;
      _announcedNuxIds.clear();
        _announcedControllerIds.clear();
      _disconnectInProgress = false;
      setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
    }
  }

  @override
  void dispose() {
    _connectionAttempt++;
    _adapterStateSubscription?.cancel();
    _scanningStatusSubscription?.cancel();
    _scanSubscription?.cancel();
    _connectionSubscription?.cancel();
    if (_connectedDevice != null) disconnectDevice();
  }

  @override
  bool get isWriteReady =>
      _midiCharacteristic != null && _dataReady && _linkUp;

  @override
  Future writeToCharacteristic(List<int> data, bool noResponse) async {
    final characteristic = _midiCharacteristic;
    if (characteristic == null) return;
    await characteristic.write(data, withoutResponse: noResponse);
  }
}
