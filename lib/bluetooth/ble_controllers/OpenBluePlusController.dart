// Shared BLE transport for every platform, backed by open_blue_plus.
//
// The NUX protocol lives in NuxDeviceControl and devices/communication; this
// file only maps BLE discovery, connection, GATT and notification events to
// the BLEController contract used by the application.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:open_blue_plus/open_blue_plus.dart' as obp;

import '../../midi/midiScanDiagnostics.dart';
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

  /// Generic BLE-MIDI discovery.
  ///
  /// Any connectable peripheral that is not a NUX amp becomes a candidate. A
  /// candidate is only registered after a GATT connection confirms it exposes
  /// the standard BLE-MIDI service, so a device that does not advertise the
  /// service UUID is still discovered, while unrelated BLE/HID devices are
  /// rejected.
  ///
  /// Probes run strictly one at a time. Repeated advertisements of the same
  /// peripheral are de-duplicated by id, and the queue is abandoned when the
  /// adapter turns off, a new scan starts or the controller is disposed.
  final List<obp.ScanResult> _probeQueue = <obp.ScanResult>[];
  final Set<String> _queuedProbeIds = <String>{};
  final Set<String> _probedIds = <String>{};
  final Set<String> _verifiedControllerIds = <String>{};
  final Map<String, obp.ScanResult> _verifiedControllers =
      <String, obp.ScanResult>{};
  bool _probeActive = false;
  int _probeGeneration = 0;
  bool _disposed = false;

  /// True between `_beginScan` and `stopScanning`. New candidates are only
  /// queued while a discovery session is running, so advertisements racing a
  /// scan teardown cannot start probes after the user (or a connection)
  /// stopped scanning.
  bool _discoveryActive = false;

  static const Duration _probeConnectTimeout = Duration(seconds: 6);
  static const Duration _probeDiscoveryTimeout = Duration(seconds: 8);
  static const Duration _probeRetryDelay = Duration(milliseconds: 250);
  static const Duration _probeSettleDelay = Duration(milliseconds: 150);

  /// Wait before the first GATT probe of a scan. Scan responses resolve
  /// peripheral names shortly after the first advertisement; the delay lets a
  /// NUX amp be classified as an amp (and its auto-connect start) instead of
  /// being probed as an anonymous candidate.
  static const Duration _probeStartDelay = Duration(milliseconds: 1200);

  /// Tracks the scan started when Bluetooth becomes available. Manual scans
  /// from Settings are stopped by the caller and must not be stopped here.
  bool _autoScanActive = false;

  OpenBluePlusController();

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
    MidiScanDiagnostics().log('BLE', 'adapter state changed: ${state.name}');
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
        _resetProbeState(forgetVerified: true);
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
    _beginScan(reason: 'auto scan (app start / Bluetooth turned on)');
  }

  void _stopAutoScan() {
    if (!_autoScanActive) return;
    _autoScanActive = false;
    stopScanning();
  }

  void _onScanResult(obp.ScanResult result) {
    try {
      _classifyScanResult(result);
    } catch (e, stackTrace) {
      final name = result.advertisement.localName ?? result.device.name ?? '-';
      MidiScanDiagnostics().error(
        'BLE',
        'classifying "$name" (${result.device.id}) failed: $e\n$stackTrace',
      );
    }
  }

  void _classifyScanResult(obp.ScanResult result) {
    final diag = MidiScanDiagnostics();
    final name = nameFor(result);
    final id = result.device.id.toLowerCase();
    final devNames = deviceListProvider.call();

    final nux = <BLEScanResult>[];
    final controllers = <BLEScanResult>[];
    final scanResult = OpenBluePlusScanResult(result);

    final advertisedMidi = result.advertisement.serviceUuids.any(
      (uuid) => uuid == _midiServiceUuid,
    );
    final matchedAmpNames = devNames.where((n) => name.contains(n)).toList();
    final isAmp = devNames.containsPartial(name);

    var queuedProbe = false;
    var newlyAnnouncedController = false;
    final String decision;

    if (isAmp) {
      // Unchanged NUX amplifier detection: name match wins over everything so
      // an amp is never registered as a generic MIDI controller.
      nux.add(scanResult);
      decision = 'AMP (name contains ${matchedAmpNames.join("|")})';
    } else if (!result.advertisement.connectable) {
      decision = 'CANDIDATE skipped (not connectable)';
    } else if (_verifiedControllerIds.contains(id)) {
      if (_announcedControllerIds.contains(id)) {
        decision = 'CONTROLLER (verified earlier, already announced)';
      } else {
        // Re-announce a device verified in an earlier scan session without
        // probing it again. This keeps the visible list stable across scans.
        _verifiedControllers[id] = result;
        _announcedControllerIds.add(id);
        controllers.addAll(
          _verifiedControllers.values.map((r) => OpenBluePlusScanResult(r)),
        );
        newlyAnnouncedController = true;
        decision = 'CONTROLLER (verified BLE-MIDI service earlier)';
      }
    } else if (_probedIds.contains(id)) {
      decision = 'CANDIDATE (GATT check already failed this scan)';
    } else if (_queuedProbeIds.contains(id)) {
      decision = 'CANDIDATE (GATT check already queued)';
    } else if (!_discoveryActive) {
      decision = 'CANDIDATE skipped (discovery session is not running)';
    } else {
      _probeQueue.add(result);
      _queuedProbeIds.add(id);
      queuedProbe = true;
      decision = 'CANDIDATE (connectable -> queued for GATT BLE-MIDI check)';
    }

    final services =
        result.advertisement.serviceUuids.map((u) => u.value).join(', ');
    final manufacturer = result.advertisement.manufacturerData.keys.join(', ');
    diag.logScanResult(
      id,
      '$name|$advertisedMidi|$decision|$services',
      'BLE "$name" id=$id rssi=${result.rssi} '
      'localName=${result.advertisement.localName ?? "-"} '
      'advName=${result.device.advName ?? "-"} '
      'deviceName=${result.device.name ?? "-"} '
      'connectable=${result.advertisement.connectable} '
      'services=[$services] manufacturer=[$manufacturer] '
      'advertisedMidi=$advertisedMidi -> $decision',
    );

    if (queuedProbe) {
      diag.log(
        'BLE-GATT',
        'candidate "$name" id=$id queued for GATT check '
        '(position ${_probeQueue.length})',
      );
      _drainProbeQueue();
    }

    if (nux.isEmpty && controllers.isEmpty) return;
    onScanResults(nux, controllers);

    if (_cleanupInProgress) return;
    if (nux.isNotEmpty) {
      final alreadyAnnounced = _announcedNuxIds.contains(id);
      _announcedNuxIds.add(id);
      if (!alreadyAnnounced) setMidiSetupStatus(MidiSetupStatus.deviceFound);
    } else if (newlyAnnouncedController) {
      setMidiSetupStatus(MidiSetupStatus.deviceFound);
    }
  }

  /// Starts the sequential GATT verification loop when it is idle.
  void _drainProbeQueue() {
    if (_probeActive || _disposed) return;
    if (_probeQueue.isEmpty) return;
    if (bleState != BleState.on) return;
    _probeActive = true;
    unawaited(_runProbeQueue(_probeGeneration));
  }

  /// Verifies queued candidates one at a time.
  ///
  /// Sequential connections keep the BLE stack stable and make the result
  /// deterministic; one failing device never aborts the rest of the queue.
  Future<void> _runProbeQueue(int generation) async {
    try {
      await Future.delayed(_probeStartDelay);
      while (!_disposed &&
          generation == _probeGeneration &&
          _probeQueue.isNotEmpty) {
        if (bleState != BleState.on) break;
        // Do not compete with a real connection (amp auto-connect or a user
        // initiated controller connect). Wait for it to settle, then continue.
        if (_connectInProgress || _cleanupInProgress || _disconnectInProgress) {
          await Future.delayed(_probeRetryDelay);
          continue;
        }

        final result = _probeQueue.removeAt(0);
        final id = result.device.id.toLowerCase();
        _queuedProbeIds.remove(id);
        if (_verifiedControllerIds.contains(id) || _probedIds.contains(id)) {
          continue;
        }
        _probedIds.add(id);

        try {
          await _probeDevice(result);
        } catch (e, stackTrace) {
          MidiScanDiagnostics().error(
            'BLE-GATT',
            'unexpected failure while probing "$id": $e\n$stackTrace',
          );
        }

        if (!_disposed && generation == _probeGeneration) {
          await Future.delayed(_probeSettleDelay);
        }
      }
    } finally {
      _probeActive = false;
      if (!_disposed && _probeQueue.isNotEmpty && bleState == BleState.on) {
        _drainProbeQueue();
      }
    }
  }

  /// Connects to [result]'s peripheral, discovers GATT services and registers
  /// it only when the standard BLE-MIDI service and characteristic are present.
  Future<void> _probeDevice(obp.ScanResult result) async {
    final diag = MidiScanDiagnostics();
    final bleDevice = result.device;
    final id = bleDevice.id.toLowerCase();
    final name = nameFor(result);
    final advertisedMidi =
        result.advertisement.serviceUuids.any((uuid) => uuid == _midiServiceUuid);

    // A scan response may have resolved the name since the candidate was
    // queued. Never probe a NUX amp: an amp must keep its normal auto-connect
    // path and must not be registered as a generic MIDI controller.
    final latestName = bleDevice.advName ?? bleDevice.name ?? name;
    if (deviceListProvider.call().containsPartial(latestName)) {
      diag.log(
        'BLE-GATT',
        'candidate "$latestName" id=$id identified as NUX amp -> probe skipped',
      );
      return;
    }

    // A real connection started after this candidate was dequeued. Put it back
    // and let the queue loop wait instead of competing with that connection.
    if (_pendingDeviceId == id ||
        _connectInProgress ||
        _cleanupInProgress ||
        _disconnectInProgress) {
      _probedIds.remove(id);
      _probeQueue.insert(0, result);
      _queuedProbeIds.add(id);
      return;
    }

    diag.log(
      'BLE-GATT',
      'connecting "$name" id=$id '
      '(advertised BLE-MIDI service: $advertisedMidi)',
    );

    try {
      await bleDevice.connect(
        timeout: _probeConnectTimeout,
        autoConnect: false,
        transport: obp.BleTransport.le,
      );
    } catch (e) {
      diag.log(
        'BLE-GATT',
        'connection to "$name" id=$id failed: $e -> not a MIDI controller',
      );
      await _safeProbeDisconnect(bleDevice, name);
      return;
    }

    if (_disposed) {
      await _safeProbeDisconnect(bleDevice, name);
      return;
    }

    // A real connection may have started while this probe was connecting.
    // Release the peripheral and retry later so the app never keeps a probe
    // link open next to a controller/amp connection.
    if (_pendingDeviceId == id ||
        _connectInProgress ||
        _cleanupInProgress ||
        _disconnectInProgress) {
      diag.log(
        'BLE-GATT',
        'real connection started during GATT check of "$name" id=$id '
        '-> releasing and retrying later',
      );
      await _safeProbeDisconnect(bleDevice, name);
      _probedIds.remove(id);
      if (!_disposed && _discoveryActive) {
        _probeQueue.insert(0, result);
        _queuedProbeIds.add(id);
      }
      return;
    }

    diag.log('BLE-GATT', 'connected "$name" id=$id, discovering services');

    var services = const <obp.BleService>[];
    Object? discoveryError;
    try {
      services = await bleDevice.discoverServices(
        timeout: _probeDiscoveryTimeout,
      );
    } catch (e) {
      discoveryError = e;
    } finally {
      await _safeProbeDisconnect(bleDevice, name);
    }

    final discovered = services.map((s) => s.uuid.value).join(', ');
    diag.log(
      'BLE-GATT',
      'services on "$name" id=$id (${services.length}): '
      '[${discovered.isEmpty ? "none" : discovered}]',
    );

    if (discoveryError != null) {
      diag.error(
        'BLE-GATT',
        'service discovery failed on "$name" id=$id: '
        '$discoveryError -> not a MIDI controller',
      );
      return;
    }
    if (_disposed) return;

    obp.BleService? midiService;
    for (final service in services) {
      if (service.uuid == _midiServiceUuid) {
        midiService = service;
        break;
      }
    }
    if (midiService == null) {
      diag.log(
        'BLE-GATT',
        'BLE-MIDI service not found on "$name" id=$id -> not registered',
      );
      return;
    }

    final characteristic = midiService.characteristic(_midiCharacteristicUuid);
    if (characteristic == null) {
      diag.log(
        'BLE-GATT',
        'BLE-MIDI service found on "$name" id=$id but characteristic '
        '${_midiCharacteristicUuid.value} is missing -> not registered',
      );
      return;
    }

    diag.log(
      'BLE-GATT',
      'BLE-MIDI service found on "$name" id=$id -> registering as controller',
    );
    _registerVerifiedController(result);
  }

  Future<void> _safeProbeDisconnect(obp.BleDevice device, String name) async {
    try {
      if (device.isDisconnected) return;
      await device.disconnect();
      MidiScanDiagnostics().log(
        'BLE-GATT',
        'released "$name" id=${device.id.toLowerCase()} after GATT check',
      );
    } catch (e) {
      MidiScanDiagnostics().error(
        'BLE-GATT',
        'disconnect after GATT check failed for "$name" '
        'id=${device.id.toLowerCase()}: $e',
      );
    }
  }

  void _registerVerifiedController(obp.ScanResult result) {
    final diag = MidiScanDiagnostics();
    final id = result.device.id.toLowerCase();
    final name = nameFor(result);

    _verifiedControllerIds.add(id);
    _verifiedControllers[id] = result;
    final alreadyAnnounced = _announcedControllerIds.contains(id);
    _announcedControllerIds.add(id);

    onScanResults(
      const <BLEScanResult>[],
      _verifiedControllers.values.map((r) => OpenBluePlusScanResult(r)).toList(),
    );

    if (alreadyAnnounced) {
      diag.log('BLE-GATT', 'refreshed "$name" id=$id (already registered)');
      return;
    }
    diag.log('BLE-GATT', 'registered "$name" id=$id as BLE-MIDI controller');
    setMidiSetupStatus(MidiSetupStatus.deviceFound);
  }

  void _resetProbeState({required bool forgetVerified}) {
    _probeGeneration++;
    _discoveryActive = false;
    _probeQueue.clear();
    _queuedProbeIds.clear();
    _probedIds.clear();
    _verifiedControllers.clear();
    if (forgetVerified) _verifiedControllerIds.clear();
  }

  @override
  void startScanning() {
    // Manual scans replace an automatic scan; the caller owns their lifetime.
    _autoScanActive = false;
    _beginScan(reason: 'manual scan from Settings');
  }

  void _beginScan({required String reason}) {
    if (bleState == BleState.off) {
      MidiScanDiagnostics().log('BLE', 'scan skipped ($reason): adapter is off');
      return;
    }
    // Start a fresh discovery session: retry unverified candidates, re-probe
    // devices that failed last time, and re-announce already verified ones
    // without probing them again.
    _resetProbeState(forgetVerified: false);
    _announcedControllerIds.clear();
    _discoveryActive = true;
    MidiScanDiagnostics()
      ..beginSession(reason)
      ..log(
        'BLE',
        'scan start (unfiltered, allowDuplicates, 8s timeout, '
        'generic GATT BLE-MIDI discovery)',
      );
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
      MidiScanDiagnostics().log('BLE', 'scan finished');
      if (_connectedDevice == null && !_connectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceIdle);
      }
    }).catchError((Object e, StackTrace stackTrace) {
      debugPrint('OpenBluePlus: scan failed: $e\n$stackTrace');
      MidiScanDiagnostics().error('BLE', 'scan failed: $e');
      if (_connectedDevice == null && !_connectInProgress) {
        setMidiSetupStatus(MidiSetupStatus.deviceIdle);
      }
    });
  }

  @override
  void stopScanning() {
    // The user stopped discovery: drop queued candidates. A probe that is
    // already in flight finishes and releases its connection.
    _discoveryActive = false;
    final hadQueued = _probeQueue.length;
    _resetProbeState(forgetVerified: false);
    MidiScanDiagnostics().log(
      'BLE',
      'stop scan requested'
      '${hadQueued == 0 ? "" : " ($hadQueued queued GATT check(s) dropped)"}',
    );
    obp.BleManager.instance.stopScan().catchError((Object e) {
      debugPrint('OpenBluePlus: stopScan failed: $e');
      MidiScanDiagnostics().error('BLE', 'stop scan failed: $e');
    });
  }

  @override
  Future<BLEConnection?> connectToDevice(BLEDevice device) async {
    final ownDevice = device as OpenBluePlusBleDevice;
    final bleDevice = ownDevice.device;
    final deviceId = ownDevice.id;

    if (bleState != BleState.on) {
      MidiScanDiagnostics().log(
          'CONNECT', 'connect "$deviceId" skipped: adapter is off');
      return null;
    }
    if (_disconnectInProgress || _cleanupInProgress) {
      debugPrint('OpenBluePlus: denying connect during teardown');
      MidiScanDiagnostics()
          .log('CONNECT', 'connect "$deviceId" denied: teardown in progress');
      return null;
    }

    final ampDevice = deviceListProvider.call().containsPartial(ownDevice.name);
    MidiScanDiagnostics().log(
      'CONNECT',
      'connecting "${ownDevice.name}" id=$deviceId '
      '(recognized as NUX amp: $ampDevice)',
    );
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
        MidiScanDiagnostics().log(
          'CONNECT',
          'no confirmed BLE link for "$deviceId" before service discovery',
        );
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
        final discovered = services.map((s) => s.uuid.value).join(', ');
        MidiScanDiagnostics().log(
          'CONNECT',
          'MIDI service/characteristic not found on "$deviceId"; '
          'discovered services=[$discovered]',
        );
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
        MidiScanDiagnostics().log(
          'CONNECT',
          'enabling BLE-MIDI notifications failed on "$deviceId"',
        );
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
      MidiScanDiagnostics().log(
        'CONNECT',
        'connected "$deviceId" (${ownDevice.name})',
      );
      return BLEConnection(dataStream);
    } catch (e) {
      debugPrint('OpenBluePlus: connection initialization failed: $e');
      MidiScanDiagnostics()
          .error('CONNECT', 'connection to "$deviceId" failed: $e');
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
    _disposed = true;
    _connectionAttempt++;
    _resetProbeState(forgetVerified: true);
    _announcedControllerIds.clear();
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
