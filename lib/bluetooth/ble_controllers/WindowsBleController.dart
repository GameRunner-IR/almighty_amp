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

  static final Stopwatch _lifecycleWatch = Stopwatch()..start();

  static void _logLifecycle(
    String event, {
    int? generation,
    String? deviceId,
    String details = '',
  }) {
    final buffer = StringBuffer(
      '[BLE-LIFECYCLE][+${_lifecycleWatch.elapsedMilliseconds}ms] $event',
    );
    if (generation != null) buffer.write(' gen=$generation');
    if (deviceId != null) buffer.write(' dev=$deviceId');
    if (details.isNotEmpty) buffer.write(' $details');
    debugPrint(buffer.toString());
  }

  StreamSubscription<BluetoothAdapterState>? _adapterStateSubscription;
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  BLEDevice? _connectedDevice;
  BluetoothCharacteristic? _midiCharacteristic;
  bool _connectInProgress = false;
  bool _disconnectInProgress = false;

  /// True while a failed attempt's native teardown is still in progress.
  /// Connection attempts are rejected until the teardown finishes so repeated
  /// advertisements cannot race cleanup.
  bool _cleanupInProgress = false;

  bool _linkUp = false;
  bool _dataReady = false;

  /// Incremented for every connection attempt and every cleanup. Callbacks
  /// carrying an older generation belong to an attempt that is no longer
  /// active and must not mutate the current connection's state.
  int _connectionAttempt = 0;

  /// Remote id reserved by the in-flight attempt. It prevents a second amp
  /// advertisement from starting another connection before the first one has
  /// either completed or failed.
  String? _pendingDeviceId;

  /// Ids already announced to the caller. Repeated advertisements of the same
  /// devices are not re-announced until this set is reset by a teardown.
  final Set<String> _announcedDeviceIds = <String>{};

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

    _adapterStateSubscription = FlutterBluePlus.adapterState.listen(
      _onAdapterStateChanged,
    );
    _scanSubscription = FlutterBluePlus.scanResults.listen(_onScanResults);

    // Do not report Bluetooth as ready unless the adapter actually is.
    bleState = FlutterBluePlus.adapterStateNow == BluetoothAdapterState.on
        ? BleState.on
        : BleState.off;
    setMidiSetupStatus(MidiSetupStatus.deviceIdle);
  }

  void _onAdapterStateChanged(BluetoothAdapterState state) {
    debugPrint('WindowsBle: Bluetooth state changed: $state');
    switch (state) {
      case BluetoothAdapterState.on:
        bleState = BleState.on;
        _startAutoScan();
        break;
      case BluetoothAdapterState.turningOn:
        bleState = BleState.off;
        break;
      case BluetoothAdapterState.turningOff:
      case BluetoothAdapterState.off:
      case BluetoothAdapterState.unavailable:
      case BluetoothAdapterState.unauthorized:
      case BluetoothAdapterState.unknown:
        bleState = BleState.off;
        _announcedDeviceIds.clear();
        _stopAutoScan();
        break;
    }
  }

  /// Starts the automatic scan when Bluetooth becomes available.
  ///
  /// Mirrors the mobile controllers, which start scanning when the BLE state
  /// reports `on`. Guarded by [_autoScanActive] so repeated state changes do
  /// not start duplicate scans, and by the connection/cleanup flags so no scan
  /// runs while a connection attempt or an active connection exists.
  void _startAutoScan() {
    if (_autoScanActive) return;
    if (_cleanupInProgress || _connectInProgress || _connectedDevice != null) {
      return;
    }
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
    final seen = <String>{};
    final found = <BLEScanResult>[];

    for (final result in results) {
      final id = result.device.remoteId.str;
      // A single advertisement batch can contain the same remote id twice.
      if (!seen.add(id)) continue;
      final name = _nameFor(result);
      if (!devNames.containsPartial(name)) continue;
      debugPrint('WindowsBle: found $name (address $id)');
      found.add(WindowsBleScanResult(result));
    }

    if (found.isEmpty) return;
    onScanResults(found, []);

    // Do not announce a new candidate while native cleanup is still running.
    // The pending reservation and announced-id set are deliberately retained
    // until cleanup completes.
    if (_cleanupInProgress) return;

    final foundIds = found.map((result) => result.id).toSet();
    // Empty scan batches must not reset the set: flutter_blue_plus re-emits
    // previous results when a scan restarts, and those must not be announced
    // again while a connection is pending or held.
    final alreadyAnnounced = foundIds.every(_announcedDeviceIds.contains);
    _announcedDeviceIds.addAll(foundIds);
    if (alreadyAnnounced) return;
    setMidiSetupStatus(MidiSetupStatus.deviceFound);
  }

  void _onConnectionStateChanged(
    BluetoothConnectionState state,
    int generation,
  ) {
    if (generation != _connectionAttempt) return;
    debugPrint('WindowsBle: connection state changed: $state');
    if (state == BluetoothConnectionState.connected) {
      // WinRT raises this as soon as the link is up, before GATT discovery and
      // notifications are usable. Delay `deviceConnected` until then.
      _linkUp = true;
      return;
    }

    // flutter_blue_plus emits an initial `disconnected` value as soon as the
    // stream is listened to. Treat a disconnect as a real teardown only when
    // a link had actually been established; never clear the connection guard
    // of an attempt that is still in flight.
    final wasEstablished = _linkUp || _connectedDevice != null;
    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    if (!wasEstablished) return;

    if (_connectedDevice != null) {
      _connectedDevice = null;
      _announcedDeviceIds.clear();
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
    final deviceId = ownDevice.id;

    if (_disconnectInProgress || _cleanupInProgress) {
      _logLifecycle(
        'connect_denied',
        generation: _connectionAttempt,
        deviceId: deviceId,
        details: 'reason=native_cleanup',
      );
      debugPrint("WindowsBle: Denying connect during native cleanup");
      return null;
    }

    final ampDevice = deviceListProvider.call().containsPartial(device.name);
    if (ampDevice &&
        (_connectInProgress ||
            _connectedDevice != null ||
            _pendingDeviceId == deviceId)) {
      _logLifecycle(
        'connect_denied',
        generation: _connectionAttempt,
        deviceId: deviceId,
        details: 'reason=secondary_connection',
      );
      debugPrint("WindowsBle: Denying secondary connection!");
      return null;
    }

    final generation = ++_connectionAttempt;
    final attemptWatch = Stopwatch()..start();
    _pendingDeviceId = deviceId;
    _connectInProgress = true;
    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    stopScanning();
    setMidiSetupStatus(MidiSetupStatus.deviceConnecting);

    _logLifecycle(
      'connect_attempt_start',
      generation: generation,
      deviceId: deviceId,
      details: 'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
    );

    await _connectionSubscription?.cancel();
    if (generation != _connectionAttempt) return null;
    _connectionSubscription = bluetoothDevice.connectionState.listen(
      (state) => _onConnectionStateChanged(state, generation),
      onError: (error) =>
          debugPrint('WindowsBle: connection state error: $error'),
    );

    try {
      await bluetoothDevice.connect(
        license: License.nonprofit,
        autoConnect: false,
        timeout: const Duration(seconds: 5),
      );
      _logLifecycle(
        'connect_returned',
        generation: generation,
        deviceId: deviceId,
        details: 'attempt_ms=${attemptWatch.elapsedMilliseconds} '
            'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
      );
      if (generation != _connectionAttempt) {
        _logLifecycle(
          'connect_generation_stale',
          generation: generation,
          deviceId: deviceId,
          details: 'current_gen=$_connectionAttempt',
        );
        return null;
      }

      final linkReady = await _waitForLinkUp(generation, bluetoothDevice);
      _logLifecycle(
        'link_wait_caller_result',
        generation: generation,
        deviceId: deviceId,
        details: 'result=$linkReady link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected} '
            'attempt_ms=${attemptWatch.elapsedMilliseconds}',
      );
      if (!linkReady) {
        _logLifecycle(
          'connect_link_failed',
          generation: generation,
          deviceId: deviceId,
          details: 'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
        );
        debugPrint("WindowsBle: no confirmed link before GATT discovery");
        if (generation == _connectionAttempt) {
          await _abortConnection(generation, bluetoothDevice);
        }
        return null;
      }
      if (generation != _connectionAttempt) return null;

      final services = await bluetoothDevice.discoverServices();
      if (generation != _connectionAttempt) return null;

      BluetoothCharacteristic? midiCharacteristic;
      for (final service in services) {
        if (service.uuid.toString().toLowerCase() !=
            BLEController.midiServiceGuid) {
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
        await _abortConnection(generation, bluetoothDevice);
        return null;
      }

      if (!_linkUp) {
        debugPrint("WindowsBle: link lost during GATT discovery");
        await _abortConnection(generation, bluetoothDevice);
        return null;
      }

      // Subscribe to lastValueStream before enabling notifications so values
      // arriving immediately after the CCCD write are not lost.
      final dataStream = midiCharacteristic.lastValueStream;
      _midiCharacteristic = midiCharacteristic;

      if (!await _enableNotifications(midiCharacteristic, generation)) {
        if (generation != _connectionAttempt) return null;
        await _abortConnection(generation, bluetoothDevice);
        return null;
      }
      if (generation != _connectionAttempt) return null;
      if (!_linkUp) {
        debugPrint("WindowsBle: link lost while enabling notifications");
        await _abortConnection(generation, bluetoothDevice);
        return null;
      }

      if (ampDevice) _connectedDevice = device;
      _pendingDeviceId = null;
      _connectInProgress = false;
      _stopAutoScan();

      if (ampDevice) {
        debugPrint("WindowsBle: amp device connected ${device.name}");
        // The MIDI characteristic can now write and receive, so the connection
        // is usable. This status starts the NuxDeviceControl handshake.
        setMidiSetupStatus(MidiSetupStatus.deviceConnected);
      }
      return BLEConnection(dataStream);
    } catch (e) {
      // discoverServices and any other initialization step can fail while the
      // link is being torn down. Route every failure through the same cleanup
      // instead of leaving the controller blocked in `deviceConnecting`.
      debugPrint("WindowsBle: connection initialization failed $e");
      if (generation == _connectionAttempt) {
        await _abortConnection(generation, bluetoothDevice);
      }
      return null;
    }
  }

  /// Waits for positive connection confirmation after `connect()` returns.
  ///
  /// The WinRT plugin can report "no state change" and return immediately
  /// while it is already connecting or disconnecting the device. GATT discovery
  /// is only safe after our connection listener observed `connected` and FBP's
  /// cached state agrees. The wait is event-driven and bounded.
  Future<bool> _waitForLinkUp(
    int generation,
    BluetoothDevice bluetoothDevice,
  ) async {
    final deviceId = bluetoothDevice.remoteId.str;
    _logLifecycle(
      'link_wait_start',
      generation: generation,
      deviceId: deviceId,
      details: 'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
    );

    if (generation != _connectionAttempt) {
      _logLifecycle(
        'link_wait_result',
        generation: generation,
        deviceId: deviceId,
        details: 'path=stale_generation result=false link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected}',
      );
      return false;
    }
    if (_linkUp && bluetoothDevice.isConnected) {
      _logLifecycle(
        'link_wait_result',
        generation: generation,
        deviceId: deviceId,
        details: 'path=fast result=true link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected}',
      );
      return true;
    }

    final linkEvent = Completer<BluetoothConnectionState>();
    final subscription = bluetoothDevice.connectionState.listen(
      (state) {
        if (state == BluetoothConnectionState.connected &&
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
        onTimeout: () => BluetoothConnectionState.disconnected,
      );
      final stateLabel = state == BluetoothConnectionState.connected
          ? 'connected'
          : 'not_connected';
      if (generation != _connectionAttempt) {
        _logLifecycle(
          'link_wait_result',
          generation: generation,
          deviceId: deviceId,
          details: 'path=event state=$stateLabel result=false link_up=$_linkUp '
              'fbp_connected=${bluetoothDevice.isConnected}',
        );
        return false;
      }
      if (state != BluetoothConnectionState.connected) {
        _logLifecycle(
          'link_wait_result',
          generation: generation,
          deviceId: deviceId,
          details: 'path=event state=$stateLabel result=false link_up=$_linkUp '
              'fbp_connected=${bluetoothDevice.isConnected}',
        );
        return false;
      }

      // FBP updates its connection cache before delivering the event to our
      // main listener. Accept FBP's state as confirmation too, but never let
      // discovery proceed while FBP reports disconnected.
      if (!_linkUp && bluetoothDevice.isConnected) _linkUp = true;
      final result = _linkUp && bluetoothDevice.isConnected;
      _logLifecycle(
        'link_wait_result',
        generation: generation,
        deviceId: deviceId,
        details: 'path=event state=$stateLabel result=$result link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected}',
      );
      return result;
    } catch (e) {
      _logLifecycle(
        'link_wait_error',
        generation: generation,
        deviceId: deviceId,
        details: 'result=false error=$e link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected}',
      );
      debugPrint('WindowsBle: waiting for link-up failed $e');
      return false;
    } finally {
      await subscription.cancel();
    }
  }

  Future<bool> _isAdapterOn() async {
    try {
      final state = await FlutterBluePlus.adapterState.first.timeout(
        const Duration(seconds: 3),
        onTimeout: () => BluetoothAdapterState.off,
      );
      return state == BluetoothAdapterState.on;
    } catch (e) {
      debugPrint('WindowsBle: adapter state check failed $e');
      return false;
    }
  }

  Future<bool> _waitForAdapterOn(int generation) async {
    try {
      final state = await FlutterBluePlus.adapterState
          .where((state) => state == BluetoothAdapterState.on)
          .first
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => BluetoothAdapterState.off,
          );
      if (generation != _connectionAttempt) return false;
      return state == BluetoothAdapterState.on;
    } catch (e) {
      debugPrint('WindowsBle: adapter state wait failed $e');
      return false;
    }
  }

  static bool _isAdapterOffError(Object error) =>
      error is FlutterBluePlusException &&
      error.code == FbpErrorCode.adapterIsOff.index;

  /// Enables MIDI notifications, retrying at most once after the adapter
  /// reports `on` again. A retry is accepted only while the same connection
  /// attempt is still current.
  Future<bool> _enableNotifications(
    BluetoothCharacteristic characteristic,
    int generation,
  ) async {
    if (!await _isAdapterOn() && !await _waitForAdapterOn(generation)) {
      return false;
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      if (generation != _connectionAttempt) return false;
      try {
        await characteristic.setNotifyValue(true);
        _dataReady = true;
        return true;
      } catch (e) {
        debugPrint("WindowsBle: enabling notifications failed $e");
        if (generation != _connectionAttempt) return false;
        // A non-adapter failure must not trigger a blind retry.
        if (attempt == 1 || !_isAdapterOffError(e)) return false;
        // FBP's cached adapter state can lag a transient off/on transition,
        // so wait for `on` before using the single allowed retry.
        if (!await _waitForAdapterOn(generation)) return false;
      }
    }
    return false;
  }

  /// Single cleanup path for every failed initialization step.
  ///
  /// Callbacks from the failed attempt are invalidated immediately, but the
  /// controller reservations stay in place until native teardown completes.
  /// That prevents a replayed advertisement from starting a second connection
  /// while the plugin is still disconnecting the first one. The final state is
  /// published only after cleanup, and only if no newer attempt owns it.
  Future<void> _abortConnection(
    int generation,
    BluetoothDevice bluetoothDevice,
  ) async {
    final deviceId = bluetoothDevice.remoteId.str;
    if (generation != _connectionAttempt || _cleanupInProgress) {
      final reason = generation != _connectionAttempt
          ? 'stale_generation'
          : 'cleanup_in_progress';
      _logLifecycle(
        'abort_skip',
        generation: generation,
        deviceId: deviceId,
        details: 'reason=$reason link_up=$_linkUp '
            'fbp_connected=${bluetoothDevice.isConnected}',
      );
      return;
    }

    final abortWatch = Stopwatch()..start();
    _logLifecycle(
      'abort_start',
      generation: generation,
      deviceId: deviceId,
      details: 'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
    );

    _connectionAttempt++;
    _cleanupInProgress = true;

    _linkUp = false;
    _dataReady = false;
    _midiCharacteristic = null;
    _connectedDevice = null;

    await _connectionSubscription?.cancel();
    _connectionSubscription = null;

    try {
      await bluetoothDevice.disconnect();
    } catch (e) {
      _logLifecycle(
        'abort_error',
        generation: generation,
        deviceId: deviceId,
        details: 'error=$e',
      );
      debugPrint("WindowsBle: cleanup disconnect error $e");
    } finally {
      final ownsFinalState = generation + 1 == _connectionAttempt;
      _cleanupInProgress = false;
      if (ownsFinalState) {
        _connectInProgress = false;
        _pendingDeviceId = null;
        _announcedDeviceIds.clear();
        setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
      }
      _logLifecycle(
        'abort_end',
        generation: generation,
        deviceId: deviceId,
        details: 'duration_ms=${abortWatch.elapsedMilliseconds} '
            'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected} '
            'cleanup_in_progress=$_cleanupInProgress '
            'owns_final_state=$ownsFinalState',
      );
    }
  }

  @override
  StreamSubscription<List<int>> registerDataListener(
    Function(List<int>) listener,
  ) {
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
    if (device == null) {
      _logLifecycle(
        'disconnect_skip',
        generation: _connectionAttempt,
        details: 'reason=no_connected_device',
      );
      return;
    }
    if (_disconnectInProgress || _cleanupInProgress) {
      final reason = _disconnectInProgress
          ? 'disconnect_in_progress'
          : 'cleanup_in_progress';
      _logLifecycle(
        'disconnect_skip',
        generation: _connectionAttempt,
        details: 'reason=$reason',
      );
      return;
    }
    final windowsDevice = device as WindowsBleDevice;
    final bluetoothDevice = windowsDevice.device;
    final deviceId = windowsDevice.id;
    final disconnectWatch = Stopwatch()..start();
    _logLifecycle(
      'disconnect_start',
      generation: _connectionAttempt,
      deviceId: deviceId,
      details: 'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
    );

    _disconnectInProgress = true;
    try {
      // FlutterBluePlus waits for the WinRT plugin's disconnected event, which
      // is emitted only after CCCD unsubscribe writes, GATT session/service
      // closure, and device-reference release have completed.
      await bluetoothDevice.disconnect();
    } catch (e) {
      _logLifecycle(
        'disconnect_error',
        generation: _connectionAttempt,
        deviceId: deviceId,
        details: 'error=$e',
      );
      debugPrint("WindowsBle: disconnect error $e");
    } finally {
      // Invalidate callbacks belonging to this attempt so a late connection
      // state event cannot publish a second disconnect or clear a new link.
      _connectionAttempt++;
      await _connectionSubscription?.cancel();
      _connectionSubscription = null;
      _midiCharacteristic = null;
      _connectInProgress = false;
      _linkUp = false;
      _dataReady = false;
      _connectedDevice = null;
      _pendingDeviceId = null;
      _announcedDeviceIds.clear();
      _disconnectInProgress = false;
      setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
      _logLifecycle(
        'disconnect_end',
        generation: _connectionAttempt,
        deviceId: deviceId,
        details: 'duration_ms=${disconnectWatch.elapsedMilliseconds} '
            'link_up=$_linkUp fbp_connected=${bluetoothDevice.isConnected}',
      );
    }
  }

  @override
  Future<void> dispose() async {
    _connectionAttempt++;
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
