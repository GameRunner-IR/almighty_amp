// Regression coverage for the BLE connection lifecycle using open_blue_plus.
// Covers repeated advertisements, the initial disconnected event emitted by
// open_blue_plus device.connectionState listeners, confirmed link-up before
// GATT discovery, synchronized failed-connection cleanup, and stale async
// failures.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_blue_plus/open_blue_plus.dart' as obp;
import 'package:open_blue_plus/platform_interface.dart';

import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/OpenBluePlusController.dart';

const _serviceUuid = '03b80e5a-ede8-4b33-a751-6ce34ec4c700';
const _characteristicUuid = '7772e5db-3868-4112-a1a9-f2669d106bf3';

class _FakeBackend implements BleBackend {
  final _events = StreamController<Map<String, dynamic>>.broadcast();

  String adapterState = 'on';
  bool supported = true;

  int startScanCalls = 0;
  int stopScanCalls = 0;
  int connectCalls = 0;
  int disconnectCalls = 0;
  int discoverCalls = 0;
  int notifyCalls = 0;
  int notifyFailuresBeforeSuccess = 0;

  /// When true the platform rejects the connection attempt.
  bool connectThrows = false;

  /// When false the discovered peripheral has no BLE-MIDI service.
  bool discoverMidiService = true;
  Completer<void>? firstNotifyGate;
  Completer<void>? firstDisconnectGate;

  final Set<String> _connected = <String>{};

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  void emit(Map<String, dynamic> event) => _events.add(event);

  void resetCounters() {
    startScanCalls = 0;
    stopScanCalls = 0;
    connectCalls = 0;
    disconnectCalls = 0;
    discoverCalls = 0;
    notifyCalls = 0;
    notifyFailuresBeforeSuccess = 0;
    connectThrows = false;
    discoverMidiService = true;
    firstNotifyGate = null;
    firstDisconnectGate = null;
    _connected.clear();
  }

  void emitScan(String id, String name) {
    emit({
      'type': 'scanResult',
      'id': id,
      'name': name,
      'localName': name,
      'rssi': -50,
      'connectable': true,
      'serviceUuids': const <String>[],
      'manufacturerData': const <int, Object>{},
      'serviceData': const <String, Object>{},
    });
  }

  void emitConnected(String id) {
    _connected.add(id);
    emit({'type': 'connectionState', 'id': id, 'connected': true});
  }

  void emitDisconnected(String id) {
    _connected.remove(id);
    emit({'type': 'connectionState', 'id': id, 'connected': false});
  }

  @override
  Future<Object?> invoke(String method, Map<String, dynamic>? args) async {
    final id = args?['id'] as String?;
    switch (method) {
      case 'isSupported':
        return supported;
      case 'getAdapterState':
        return adapterState;
      case 'setLogLevel':
      case 'requestPermissions':
      case 'stopScan':
        if (method == 'stopScan') stopScanCalls++;
        return null;
      case 'startScan':
        startScanCalls++;
        return null;
      case 'getConnectedDevices':
        return [
          for (final deviceId in _connected) {'id': deviceId, 'name': ''}
        ];
      case 'connect':
        connectCalls++;
        if (connectThrows) {
          throw const obp.BleException(
            'connect_failed',
            'simulated connection failure',
          );
        }
        Future<void>.microtask(() => emitConnected(id!));
        return 'le';
      case 'discoverServices':
        discoverCalls++;
        if (!discoverMidiService) {
          return [
            {
              'uuid': '0000180a-0000-1000-8000-00805f9b34fb',
              'primary': true,
              'included': const <int>[],
              'characteristics': [
                {
                  'uuid': '00002a29-0000-1000-8000-00805f9b34fb',
                  'properties': 0x02,
                  'descriptors': const <String>[],
                }
              ],
            }
          ];
        }
        return [
          {
            'uuid': _serviceUuid,
            'primary': true,
            'included': const <int>[],
            'characteristics': [
              {
                'uuid': _characteristicUuid,
                'properties': 0x14, // writeWithoutResponse + notify
                'descriptors': const <String>[],
              }
            ],
          }
        ];
      case 'setNotify':
        final call = ++notifyCalls;
        final gate = firstNotifyGate;
        if (call == 1 && gate != null) await gate.future;
        final success = call > notifyFailuresBeforeSuccess;
        if (!success) {
          throw const obp.BleException(
            'adapter_off',
            'Bluetooth adapter is off',
            9,
          );
        }
        return null;
      case 'disconnect':
        final call = ++disconnectCalls;
        final gate = firstDisconnectGate;
        if (call == 1 && gate != null) await gate.future;
        if (id != null) emitDisconnected(id);
        return null;
      case 'write':
        return null;
      default:
        return null;
    }
  }
}

OpenBluePlusBleDevice _device(String id, String name) {
  final result = obp.ScanResult(
    device: obp.BleDevice.fromId(id),
    rssi: -50,
    advertisement: obp.AdvertisementData(
      localName: name,
      connectable: true,
    ),
    timestamp: DateTime.now(),
  );
  return OpenBluePlusBleDevice(result.device, name);
}

Future<void> _waitFor(
  bool Function() condition, {
  int attempts = 300,
}) async {
  for (var i = 0; i < attempts && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late _FakeBackend backend;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    backend = _FakeBackend();
    BleChannel.backend = backend;
  });

  setUp(() async {
    backend.resetCounters();
    backend.adapterState = 'on';
    backend.supported = true;
    backend.emit({'type': 'adapterState', 'state': 'on'});
    await obp.BleManager.instance.stopScan();
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() async {
    await obp.BleManager.instance.stopScan();
  });

  OpenBluePlusController createController(
    List<String> names,
    void Function(MidiSetupStatus) onStatus,
  ) {
    final controller = OpenBluePlusController();
    controller.setAmpDeviceIdProvider(() => names);
    controller.status.listen(onStatus);
    return controller;
  }

  test('repeated advertisements for one remote id start one connection',
      () async {
    const id = 'CB:4E:FD:EC:14:01';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);

    late OpenBluePlusController controller;
    controller = createController([name], (status) {
      statuses.add(status);
      if (status == MidiSetupStatus.deviceFound) {
        controller.connectToDevice(device);
      }
    });
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    controller.startScanning();
    await _waitFor(() => backend.startScanCalls > 0);
    backend.emitScan(id, name);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(id);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));

    backend.emitScan(id, name);
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(backend.connectCalls, 1);
    expect(
      statuses.where((s) => s == MidiSetupStatus.deviceFound),
      hasLength(1),
    );
    expect(controller.connectedDevice, isNotNull);
  });

  test('initial disconnected event does not clear the in-progress guard',
      () async {
    const id = 'CB:4E:FD:EC:14:02';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    final first = controller.connectToDevice(device);
    await _waitFor(() => backend.connectCalls == 1);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final duplicate = await controller.connectToDevice(device);
    expect(duplicate, isNull);
    expect(backend.connectCalls, 1);

    backend.emitConnected(id);
    expect(await first, isNotNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, isNotNull);
  });

  test('notification failure cleans up the incomplete connection', () async {
    const id = 'CB:4E:FD:EC:14:03';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    backend.notifyFailuresBeforeSuccess = 2;

    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    final pending = controller.connectToDevice(device);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(id);

    expect(await pending, isNull);
    expect(controller.connectedDevice, isNull);
    expect(controller.isWriteReady, isFalse);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));
    expect(statuses, isNot(contains(MidiSetupStatus.deviceConnected)));
    expect(backend.notifyCalls, 2);
    expect(backend.disconnectCalls, greaterThanOrEqualTo(1));
  });

  test('a later connection is possible after failed cleanup', () async {
    const id = 'CB:4E:FD:EC:14:04';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    backend.notifyFailuresBeforeSuccess = 2;

    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    final failed = controller.connectToDevice(device);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(id);
    await failed;

    backend.notifyFailuresBeforeSuccess = 0;
    final retried = controller.connectToDevice(device);
    await _waitFor(() => backend.connectCalls == 2);
    backend.emitConnected(id);

    expect(await retried, isNotNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, isNotNull);
    expect(controller.isWriteReady, isTrue);
  });

  test('stale asynchronous cleanup cannot tear down a newer connection',
      () async {
    const firstId = 'CB:4E:FD:EC:14:05';
    const secondId = 'CB:4E:FD:EC:14:06';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final firstDevice = _device(firstId, name);
    final secondDevice = _device(secondId, name);

    final gate = Completer<void>();
    backend.firstDisconnectGate = gate;
    backend.notifyFailuresBeforeSuccess = 2;

    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    final stale = controller.connectToDevice(firstDevice);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(firstId);
    await _waitFor(() => backend.disconnectCalls == 1);

    final blocked = await controller.connectToDevice(secondDevice);
    expect(blocked, isNull);
    expect(backend.connectCalls, 1);

    gate.complete();
    expect(await stale, isNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));

    final newer = controller.connectToDevice(secondDevice);
    await _waitFor(() => backend.connectCalls == 2);
    backend.emitConnected(secondId);
    expect(await newer, isNotNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, same(secondDevice));

    final disconnectsBefore = statuses
        .where((s) => s == MidiSetupStatus.deviceDisconnected)
        .length;
    backend.emitDisconnected(firstId);
    await Future<void>.delayed(Duration.zero);

    expect(controller.connectedDevice, same(secondDevice));
    expect(controller.isWriteReady, isTrue);
    expect(
      statuses.where((s) => s == MidiSetupStatus.deviceDisconnected),
      hasLength(disconnectsBefore),
    );
  });

  test('failed connect never starts GATT discovery and cleans up', () async {
    const id = 'CB:4E:FD:EC:14:07';
    const name = 'NUX NGA-20';
    backend.connectThrows = true;
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    expect(await controller.connectToDevice(device), isNull);
    expect(backend.connectCalls, 1);
    expect(backend.discoverCalls, 0);
    expect(backend.disconnectCalls, 1);
    expect(controller.connectedDevice, isNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));
    expect(statuses, isNot(contains(MidiSetupStatus.deviceConnected)));
  });

  test('a failed connect can be retried after cleanup', () async {
    const id = 'CB:4E:FD:EC:14:08';
    const name = 'NUX NGA-20';
    backend.connectThrows = true;
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    expect(await controller.connectToDevice(device), isNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));

    backend.connectThrows = false;
    final retried = controller.connectToDevice(device);
    await _waitFor(() => backend.connectCalls == 2);
    expect(await retried, isNotNull);
    expect(backend.discoverCalls, 1);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, isNotNull);
  });

  test('new connection attempts are rejected while cleanup is in flight',
      () async {
    const firstId = 'CB:4E:FD:EC:14:09';
    const secondId = 'CB:4E:FD:EC:14:0A';
    const name = 'NUX NGA-20';
    final gate = Completer<void>();
    backend.firstDisconnectGate = gate;
    backend.notifyFailuresBeforeSuccess = 2;

    final statuses = <MidiSetupStatus>[];
    final firstDevice = _device(firstId, name);
    final secondDevice = _device(secondId, name);
    final controller = createController([name], statuses.add);
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    final failing = controller.connectToDevice(firstDevice);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(firstId);
    await _waitFor(() => backend.disconnectCalls == 1);

    expect(await controller.connectToDevice(secondDevice), isNull);
    expect(backend.connectCalls, 1);

    gate.complete();
    expect(await failing, isNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));

    final retry = controller.connectToDevice(secondDevice);
    await _waitFor(() => backend.connectCalls == 2);
    backend.emitConnected(secondId);
    expect(await retry, isNotNull);
    expect(controller.connectedDevice, same(secondDevice));
  });

  test('repeated advertisements during cleanup do not start a connection',
      () async {
    const id = 'CB:4E:FD:EC:14:0B';
    const name = 'NUX NGA-20';
    final gate = Completer<void>();
    backend.firstDisconnectGate = gate;
    backend.notifyFailuresBeforeSuccess = 2;

    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    late OpenBluePlusController controller;
    controller = createController([name], (status) {
      statuses.add(status);
      if (status == MidiSetupStatus.deviceFound) {
        controller.connectToDevice(device);
      }
    });
    await controller.init((_, _) {});
    addTearDown(controller.dispose);

    controller.startScanning();
    await _waitFor(() => backend.startScanCalls > 0);
    backend.emitScan(id, name);
    await _waitFor(() => backend.connectCalls == 1);
    backend.emitConnected(id);
    await _waitFor(() => backend.disconnectCalls == 1);

    final connectsBefore = backend.connectCalls;
    backend.emitScan(id, name);
    backend.emitScan(id, name);
    await Future<void>.delayed(Duration.zero);

    expect(backend.connectCalls, connectsBefore);
    expect(statuses, isNot(contains(MidiSetupStatus.deviceDisconnected)));

    gate.complete();
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));
    expect(backend.connectCalls, connectsBefore);
  });

  test('candidate without advertised MIDI service is registered after GATT',
      () async {
    const id = 'CB:4E:FD:EC:14:10';
    const name = 'Generic Controller';
    final statuses = <MidiSetupStatus>[];
    var controllers = <BLEScanResult>[];

    final controller = createController([], statuses.add);
    await controller.init((_, ctrls) {
      if (ctrls.isNotEmpty) controllers = ctrls;
    });
    addTearDown(controller.dispose);

    await _waitFor(() => controller.bleState == BleState.on);
    controller.startScanning();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    // emitScan advertises no service UUIDs: discovery depends on the GATT check.
    backend.emitScan(id, name);
    await _waitFor(() => backend.discoverCalls == 1, attempts: 700);
    await _waitFor(
      () => controllers.any((c) => c.id == id.toLowerCase()),
    );

    expect(backend.connectCalls, 1);
    expect(backend.discoverCalls, 1);
    expect(backend.disconnectCalls, greaterThanOrEqualTo(1));
    expect(controllers.map((c) => c.id), contains(id.toLowerCase()));
    expect(statuses, contains(MidiSetupStatus.deviceFound));
  });

  test('candidate without BLE-MIDI service is not registered', () async {
    const id = 'CB:4E:FD:EC:14:11';
    const name = 'BLE Headphones';
    backend.discoverMidiService = false;
    final statuses = <MidiSetupStatus>[];
    var controllers = <BLEScanResult>[];

    final controller = createController([], statuses.add);
    await controller.init((_, ctrls) {
      if (ctrls.isNotEmpty) controllers = ctrls;
    });
    addTearDown(controller.dispose);

    await _waitFor(() => controller.bleState == BleState.on);
    controller.startScanning();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    backend.emitScan(id, name);
    await _waitFor(() => backend.discoverCalls == 1, attempts: 700);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(backend.connectCalls, 1);
    expect(backend.discoverCalls, 1);
    expect(backend.disconnectCalls, greaterThanOrEqualTo(1));
    expect(controllers, isEmpty);
    expect(statuses, isNot(contains(MidiSetupStatus.deviceFound)));
  });

  test('NUX amp is not probed as a generic MIDI controller', () async {
    const id = 'CB:4E:FD:EC:14:12';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    var controllers = <BLEScanResult>[];

    final controller = createController([name], statuses.add);
    await controller.init((_, ctrls) {
      if (ctrls.isNotEmpty) controllers = ctrls;
    });
    addTearDown(controller.dispose);

    await _waitFor(() => controller.bleState == BleState.on);
    controller.startScanning();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    backend.emitScan(id, name);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(backend.discoverCalls, 0);
    expect(backend.connectCalls, 0);
    expect(controllers, isEmpty);
    expect(statuses, contains(MidiSetupStatus.deviceFound));
  });
}
