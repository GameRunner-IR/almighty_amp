import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:almighty_amp/utilities/list_extenstions.dart';

import 'BLEController.dart';

/// BLE controller for Windows, backed by flutter_blue_plus' WinRT plugin.
///
/// Mirrors the behavior of the mobile controllers:
/// - scan results are filtered against the NUX amp BLE name list,
/// - connection to an amp is exclusive,
/// - the standard MIDI over BLE service/characteristic is used,
/// - outgoing data is queued and written in order.
///
/// The WinRT plugin used here carries the deterministic GATT teardown patch:
/// [disconnectDevice] does not complete until notification handlers are
/// revoked, CCCD unsubscribes have been awaited, and GATT sessions/services
/// and device references have been closed.
class WindowsBleController extends BLEController {
  WindowsBleController(List<String> forcedDevices) : super(forcedDevices);

  StreamSubscription<BluetoothAdapterState>? _adapterStateSubscription;
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  BLEDevice? _connectedDevice;
  BluetoothCharacteristic? _midiCharacteristic;
  bool _connectInProgress = false;
  bool _disconnectInProgress = false;
  bool _linkUp = false;
  bool _dataReady = false;

  /// Whether the automatic scan (started when Bluetooth reaches `on`) is
  /// currently active. Manual scans from Settings are not tracked here.
  bool _autoScanActive = false;

  static String _nameFor(ScanResult result) {
    final advertised = result.advertisementData.advName;
    if (advertised.isNotEmpty) return advertised;
    final platformName = result.device.platformName;
    if (platformName.isNotEmpty) return platformName;
    return result.device.remoteId.str;
  }

  @override
  Future init(ScanResultsCallback callback) async {
    await super.init(callback);

    _adapterStateSubscription = FlutterBluePlus.adapterState.listen(_onAdapterStateChanged);
    _scanSubscription = FlutterBluePlus.scanResults.listen(_onScanResults);

    bleState = BleState.on;
    setMidiSetupStatus(MidiSetupStatus.deviceIdle);
  }

  void _onAdapterStateChanged(BluetoothAdapterState state) {
    debugPrint('WindowsBle: Bluetooth state changed: $state');
    switch (state) {
      case BluetoothAdapterState.turningOn:
      case BluetoothAdapterState.on:
        _startAutoScan();
        break;
      case BluetoothAdapterState.turningOff:
      case BluetoothAdapterState.off:
      case BluetoothAdapterState.unavailable:
      case BluetoothAdapterState.unauthorized:
      case BluetoothAdapterState.unknown:
        _stopAutoScan();
        break;
    }
  }

  /// Starts the automatic scan when Bluetooth becomes available.
  ///
  /// Mirrors the mobile controllers, which start scanning when the BLE state
  /// reports `on`. Guarded by [_autoScanActive] so repeated state changes do
  /// not start duplicate scans, and by [_connectInProgress]/[_connectedDevice]
  /// so no scan runs while a connection attempt or an active connection exists.
  void _startAutoScan() {
    if (_autoScanActive) return;
    if (_connectInProgress || _connectedDevice != null) return;
    _autoScanActive = true;
    debugPrint('WindowsBle: starting automatic scan (adapter on)');
    startScanning();
  }

  /// Stops the automatic scan, e.g. when Bluetooth is turned off.
  void _stopAutoScan() {
    if (!_autoScanActive) return;
    _autoScanActive = false;
    debugPrint('WindowsBle: stopping automatic scan');
    stopScanning();
  }

  @override
  Future<bool> isAvailable() async {
    // WinRT reports the adapter as unsupported briefly while native BLE
    // initialization is still running. Wait briefly for the adapter state to
    // become `on`, matching the previous controller's poweredOn polling.
    const maxWait = Duration(seconds: 5);
    try {
      final state = await FlutterBluePlus.adapterState
          .where((state) => state == BluetoothAdapterState.on)
          .first
          .timeout(maxWait, onTimeout: () => BluetoothAdapterState.off);
      debugPrint('WindowsBle: Bluetooth ready (${state.name})');
      return state == BluetoothAdapterState.on;
    } catch (e) {
      debugPrint('WindowsBle: Bluetooth availability check failed: $e');
      return false;
    }
  }

  void _onScanResults(List<ScanResult> results) {
    final devNames = deviceListProvider.call();
    final found = <BLEScanResult>[];

    for (final result in results) {
      final name = _nameFor(result);
      if (!devNames.containsPartial(name)) continue;
      debugPrint('WindowsBle: found $name (address ${result.device.remoteId.str})');
      found.add(WindowsBleScanResult(result));
    }

    if (found.isEmpty) return;
    onScanResults(found, []);
    setMidiSetupStatus(MidiSetupStatus.deviceFound);
  }

  void _onConnectionStateChanged(BluetoothConnectionState state) {
    debugPrint('WindowsBle: connection state changed: $state');
    if (state == BluetoothConnectionState.connected) {
      // WinRT raises this as soon as the link is up, before GATT discovery and
      // notifications are usable. Delay `deviceConnected` until then.
      _linkUp = true;
      return;
    }

    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    _connectInProgress = false;
    if (_connectedDevice != null) {
      _connectedDevice = null;
      if (!_disconnectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
      }
    }
  }

  @override
  BLEDevice? get connectedDevice => _connectedDevice;

  @override
  Future<BLEConnection?> connectToDevice(BLEDevice device) async {
    final ownDevice = device as WindowsBleDevice;
    final bluetoothDevice = ownDevice.device;

    if (_disconnectInProgress) {
      debugPrint("WindowsBle: Denying connect during native disconnect");
      return null;
    }

    bool ampDevice = false;
    if (deviceListProvider.call().containsPartial(device.name)) {
      ampDevice = true;
      if (_connectInProgress || _connectedDevice != null) {
        debugPrint("WindowsBle: Denying secondary connection!");
        return null;
      }
    }

    _connectInProgress = true;
    stopScanning();
    setMidiSetupStatus(MidiSetupStatus.deviceConnecting);

    await _connectionSubscription?.cancel();
    _connectionSubscription = bluetoothDevice.connectionState.listen(
      _onConnectionStateChanged,
      onError: (error) => debugPrint('WindowsBle: connection state error: $error'),
    );

    try {
      await bluetoothDevice.connect(
        license: License.nonprofit,
        autoConnect: false,
        timeout: const Duration(seconds: 5),
      );
    } catch (e) {
      debugPrint("WindowsBle: connect error $e");
      _connectInProgress = false;
      _linkUp = false;
      return null;
    }

    if (ampDevice) {
      if (_connectedDevice != null) {
        await _abortConnection(bluetoothDevice, ampDevice);
        return null;
      }
      _connectedDevice = device;
    }

    final services = await bluetoothDevice.discoverServices();
    BluetoothCharacteristic? midiCharacteristic;
    for (final service in services) {
      if (service.uuid.toString().toLowerCase() != BLEController.midiServiceGuid) {
        continue;
      }
      for (final characteristic in service.characteristics) {
        if (characteristic.uuid.toString().toLowerCase() ==
            BLEController.midiCharacteristicGuid) {
          midiCharacteristic = characteristic;
          break;
        }
      }
      if (midiCharacteristic != null) break;
    }

    if (midiCharacteristic == null) {
      debugPrint("WindowsBle: MIDI service/characteristic not found");
      await _abortConnection(bluetoothDevice, ampDevice);
      return null;
    }

    if (!_linkUp) {
      debugPrint("WindowsBle: link lost during GATT discovery");
      await _abortConnection(bluetoothDevice, ampDevice);
      return null;
    }

    // Subscribe to lastValueStream before enabling notifications so values
    // arriving immediately after the CCCD write are not lost.
    final dataStream = midiCharacteristic.lastValueStream;
    _midiCharacteristic = midiCharacteristic;

    try {
      await midiCharacteristic.setNotifyValue(true);
      _dataReady = true;
    } catch (e) {
      debugPrint("WindowsBle: enabling notifications failed $e");
    }

    _connectInProgress = false;
    _stopAutoScan();

    if (ampDevice && _dataReady) {
      debugPrint("WindowsBle: amp device connected ${device.name}");
      // The MIDI characteristic can now write and receive, so the connection
      // is usable. This status starts the NuxDeviceControl handshake.
      setMidiSetupStatus(MidiSetupStatus.deviceConnected);
    }
    return BLEConnection(dataStream);
  }

  /// Cleans up a failed connection attempt so a new one can be started.
  Future<void> _abortConnection(BluetoothDevice bluetoothDevice, bool ampDevice) async {
    _connectInProgress = false;
    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    if (ampDevice) _connectedDevice = null;
    try {
      await bluetoothDevice.disconnect();
    } catch (e) {
      debugPrint("WindowsBle: cleanup disconnect error $e");
    }
  }

  @override
  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener) {
    final characteristic = _midiCharacteristic;
    if (characteristic == null) {
      return const Stream<List<int>>.empty().listen(listener);
    }
    return characteristic.lastValueStream.listen(listener);
  }

  @override
  void startScanning() {
    // A manual scan (Settings page) replaces the automatic one; it is stopped
    // by the caller's own Stop Scanning button, so the auto flag must not
    // keep stopping it later.
    _autoScanActive = false;
    setMidiSetupStatus(MidiSetupStatus.deviceSearching);
    FlutterBluePlus.startScan().catchError((e) {
      debugPrint("WindowsBle: startScan error $e");
    });
    setScanningStatus(true);
  }

  @override
  void stopScanning() {
    FlutterBluePlus.stopScan().catchError((e) {
      debugPrint("WindowsBle: stopScan error $e");
    });
    setScanningStatus(false);
  }

  @override
  Future<void> disconnectDevice() async {
    final device = _connectedDevice;
    if (device == null) return;
    if (_disconnectInProgress) return;
    final bluetoothDevice = (device as WindowsBleDevice).device;

    _disconnectInProgress = true;
    try {
      // FlutterBluePlus waits for the WinRT plugin's disconnected event, which
      // is emitted only after CCCD unsubscribe writes, GATT session/service
      // closure, and device-reference release have completed.
      await bluetoothDevice.disconnect();
    } catch (e) {
      debugPrint("WindowsBle: disconnect error $e");
    } finally {
      await _connectionSubscription?.cancel();
      _connectionSubscription = null;
      _midiCharacteristic = null;
      _connectInProgress = false;
      _linkUp = false;
      _dataReady = false;
      _connectedDevice = null;
      _disconnectInProgress = false;
      setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
    }
  }

  @override
  Future<void> dispose() async {
    await _adapterStateSubscription?.cancel();
    await _scanSubscription?.cancel();
    await _connectionSubscription?.cancel();
  }

  @override
  bool get isWriteReady => _midiCharacteristic != null && _dataReady;

  @override
  Future writeToCharacteristic(List<int> data, bool noResponse) async {
    final characteristic = _midiCharacteristic;
    if (characteristic == null) return;
    await characteristic.write(data, withoutResponse: noResponse);
  }
}

class WindowsBleScanResult extends BLEScanResult {
  @override
  String get id => (device as WindowsBleDevice).id;

  @override
  String get name => (device as WindowsBleDevice).name;

  WindowsBleScanResult(ScanResult result) {
    device = WindowsBleDevice(result);
  }
}

class WindowsBleDevice extends BLEDevice {
  final BluetoothDevice device;
  final String _name;

  WindowsBleDevice(ScanResult result)
      : device = result.device,
        _name = WindowsBleController._nameFor(result);

  @override
  String get name => _name;

  @override
  String get id => device.remoteId.str;

  @override
  Stream<BleDeviceState> get state => throw UnimplementedError();
}
