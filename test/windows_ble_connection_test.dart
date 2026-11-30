// Regression coverage for the Windows BLE connection lifecycle:
// repeated advertisements, the initial disconnected event emitted by
// flutter_blue_plus, confirmed link-up before GATT discovery, synchronized
// failed-connection cleanup, and stale async failures.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
// The vendored platform interface is not declared as a direct pubspec dependency.
// ignore: depend_on_referenced_packages
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/WindowsBleController.dart';

const _serviceUuid = '03b80e5a-ede8-4b33-a751-6ce34ec4c700';
const _characteristicUuid = '7772e5db-3868-4112-a1a9-f2669d106bf3';
const _cccdUuid = '00002902-0000-1000-8000-00805f9b34fb';

base class _FakePlatform extends FlutterBluePlusPlatform {
  final adapterStates = StreamController<BmBluetoothAdapterState>.broadcast();
  final connectionStates =
      StreamController<BmConnectionStateResponse>.broadcast();
  final discoveredServices =
      StreamController<BmDiscoverServicesResult>.broadcast();
  final descriptorWrites = StreamController<BmDescriptorData>.broadcast();
  final scanResponses = StreamController<BmScanResponse>.broadcast();

  BmAdapterStateEnum adapterState = BmAdapterStateEnum.on;

  int startScanCalls = 0;
  int connectCalls = 0;
  int disconnectCalls = 0;
  int discoverCalls = 0;
  int notifyCalls = 0;
  int notifyFailuresBeforeSuccess = 0;

  /// False models WinRT returning "no state change" from connect(), which
  /// makes FlutterBluePlus return without waiting for a connection event.
  bool connectReturnsChanged = true;
  Completer<void>? firstNotifyGate;
  Completer<void>? firstDisconnectGate;

  @override
  Stream<BmBluetoothAdapterState> get onAdapterStateChanged =>
      adapterStates.stream;

  @override
  Stream<BmConnectionStateResponse> get onConnectionStateChanged =>
      connectionStates.stream;

  @override
  Stream<BmDiscoverServicesResult> get onDiscoveredServices =>
      discoveredServices.stream;

  @override
  Stream<BmDescriptorData> get onDescriptorWritten => descriptorWrites.stream;

  @override
  Stream<BmScanResponse> get onScanResponse => scanResponses.stream;

  @override
  Future<BmBluetoothAdapterState> getAdapterState(
    BmBluetoothAdapterStateRequest request,
  ) async {
    return BmBluetoothAdapterState(adapterState: adapterState);
  }

  @override
  Future<bool> startScan(BmScanSettings request) async {
    startScanCalls++;
    return true;
  }

  @override
  Future<bool> stopScan(BmStopScanRequest request) async => true;

  @override
  Future<bool> connect(BmConnectRequest request) async {
    connectCalls++;
    return connectReturnsChanged;
  }

  @override
  Future<bool> discoverServices(BmDiscoverServicesRequest request) async {
    discoverCalls++;
    discoveredServices.add(
      BmDiscoverServicesResult(
        remoteId: request.remoteId,
        services: [_serviceProto(request.remoteId)],
        success: true,
        errorCode: 0,
        errorString: '',
      ),
    );
    return true;
  }

  @override
  Future<bool> setNotifyValue(BmSetNotifyValueRequest request) async {
    final call = ++notifyCalls;
    final gate = firstNotifyGate;
    if (call == 1 && gate != null) await gate.future;
    final success = call > notifyFailuresBeforeSuccess;
    descriptorWrites.add(
      BmDescriptorData(
        remoteId: request.remoteId,
        primaryServiceUuid: request.primaryServiceUuid,
        serviceUuid: request.serviceUuid,
        characteristicUuid: request.characteristicUuid,
        instanceId: request.instanceId,
        descriptorUuid: Guid(_cccdUuid),
        value: const <int>[],
        success: success,
        errorCode: success ? 0 : 9,
        errorString: success ? '' : 'Bluetooth adapter is off',
      ),
    );
    return true;
  }

  @override
  Future<bool> disconnect(BmDisconnectRequest request) async {
    final call = ++disconnectCalls;
    final gate = firstDisconnectGate;
    if (call == 1 && gate != null) {
      // Keep the native disconnect genuinely in flight so cleanup guards can
      // be exercised deterministically.
      await gate.future;
    }
    _emitConnectionState(request.remoteId, BmConnectionStateEnum.disconnected);
    return true;
  }

  void completeConnect(String remoteId) {
    _emitConnectionState(
      DeviceIdentifier(remoteId),
      BmConnectionStateEnum.connected,
    );
  }

  void emitDisconnected(String remoteId) {
    _emitConnectionState(
      DeviceIdentifier(remoteId),
      BmConnectionStateEnum.disconnected,
    );
  }

  void _emitConnectionState(
    DeviceIdentifier remoteId,
    BmConnectionStateEnum state,
  ) {
    connectionStates.add(
      BmConnectionStateResponse(
        remoteId: remoteId,
        connectionState: state,
        disconnectReasonCode: null,
        disconnectReasonString: null,
      ),
    );
  }

  void emitScan(String remoteId, String name) {
    scanResponses.add(
      BmScanResponse(
        advertisements: [
          BmScanAdvertisement(
            remoteId: DeviceIdentifier(remoteId),
            platformName: name,
            advName: name,
            connectable: true,
            txPowerLevel: null,
            appearance: null,
            manufacturerData: const <int, List<int>>{},
            serviceData: const <Guid, List<int>>{},
            serviceUuids: const <Guid>[],
            rssi: -50,
          ),
        ],
        success: true,
        errorCode: 0,
        errorString: '',
      ),
    );
  }

  BmBluetoothService _serviceProto(DeviceIdentifier remoteId) {
    return BmBluetoothService(
      remoteId: remoteId,
      primaryServiceUuid: null,
      serviceUuid: Guid(_serviceUuid),
      characteristics: [
        BmBluetoothCharacteristic(
          remoteId: remoteId,
          primaryServiceUuid: null,
          serviceUuid: Guid(_serviceUuid),
          characteristicUuid: Guid(_characteristicUuid),
          instanceId: 0,
          descriptors: const <BmBluetoothDescriptor>[],
          properties: BmCharacteristicProperties(
            broadcast: false,
            read: false,
            writeWithoutResponse: true,
            write: false,
            notify: true,
            indicate: false,
            authenticatedSignedWrites: false,
            extendedProperties: false,
            notifyEncryptionRequired: false,
            indicateEncryptionRequired: false,
          ),
        ),
      ],
    );
  }

  void resetCounters() {
    startScanCalls = 0;
    connectCalls = 0;
    disconnectCalls = 0;
    discoverCalls = 0;
    notifyCalls = 0;
    notifyFailuresBeforeSuccess = 0;
    connectReturnsChanged = true;
    firstNotifyGate = null;
    firstDisconnectGate = null;
  }
}

WindowsBleDevice _device(String id, String name) {
  final result = ScanResult(
    device: BluetoothDevice(remoteId: DeviceIdentifier(id)),
    advertisementData: AdvertisementData(
      advName: name,
      txPowerLevel: null,
      appearance: null,
      connectable: true,
      manufacturerData: const <int, List<int>>{},
      serviceData: const <Guid, List<int>>{},
      serviceUuids: const <Guid>[],
    ),
    rssi: -50,
    timeStamp: DateTime.now(),
  );
  return WindowsBleDevice(result);
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late _FakePlatform platform;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    platform = _FakePlatform();
    FlutterBluePlusPlatform.instance = platform;
    // A deliberately in-flight cleanup for one device must not serialize a
    // connection for another device in the emulator.
    FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice);
  });

  setUp(() async {
    platform.resetCounters();
    platform.adapterState = BmAdapterStateEnum.on;
    platform.adapterStates.add(
      BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.on),
    );
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() async {
    await FlutterBluePlus.stopScan();
  });

  WindowsBleController createController(
    List<String> names,
    void Function(MidiSetupStatus) onStatus,
  ) {
    final controller = WindowsBleController(const []);
    controller.setAmpDeviceIdProvider(() => names);
    controller.status.listen(onStatus);
    return controller;
  }

  test(
    'repeated advertisements for one remote id start one connection',
    () async {
      const id = 'CB:4E:FD:EC:14:01';
      const name = 'NUX NGA-20';
      final statuses = <MidiSetupStatus>[];
      final device = _device(id, name);

      late WindowsBleController controller;
      controller = createController([name], (status) {
        statuses.add(status);
        if (status == MidiSetupStatus.deviceFound) {
          controller.connectToDevice(device);
        }
      });
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      await _waitFor(() => platform.startScanCalls > 0);
      platform.emitScan(id, name);
      await _waitFor(() => platform.connectCalls == 1);
      expect(platform.connectCalls, 1);
      platform.completeConnect(id);
      await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));

      // A second, identical advertisement must not announce deviceFound again.
      platform.emitScan(id, name);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(platform.connectCalls, 1);
      expect(
        statuses.where((s) => s == MidiSetupStatus.deviceFound),
        hasLength(1),
      );
      expect(controller.connectedDevice, isNotNull);
    },
  );

  test(
    'initial disconnected event does not clear the in-progress guard',
    () async {
      const id = 'CB:4E:FD:EC:14:02';
      const name = 'NUX NGA-20';
      final statuses = <MidiSetupStatus>[];
      final device = _device(id, name);
      final controller = createController([name], statuses.add);
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      final first = controller.connectToDevice(device);
      await _waitFor(() => platform.connectCalls == 1);
      // flutter_blue_plus emits its cached `disconnected` value shortly after
      // the connectionState subscription is installed.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final duplicate = await controller.connectToDevice(device);
      expect(duplicate, isNull);
      expect(platform.connectCalls, 1);

      platform.completeConnect(id);
      expect(await first, isNotNull);
      await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
      expect(controller.connectedDevice, isNotNull);
      expect(statuses, contains(MidiSetupStatus.deviceConnected));
    },
  );

  test('notification failure cleans up the incomplete connection', () async {
    const id = 'CB:4E:FD:EC:14:03';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    platform.notifyFailuresBeforeSuccess = 2;

    final controller = createController([name], statuses.add);
    await controller.init((_, controllerDevices) {});
    addTearDown(controller.dispose);

    final pending = controller.connectToDevice(device);
    await _waitFor(() => platform.connectCalls == 1);
    platform.completeConnect(id);

    expect(await pending, isNull);
    expect(controller.connectedDevice, isNull);
    expect(controller.isWriteReady, isFalse);
    expect(statuses, contains(MidiSetupStatus.deviceConnecting));
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceDisconnected));
    expect(statuses, contains(MidiSetupStatus.deviceDisconnected));
    expect(statuses, isNot(contains(MidiSetupStatus.deviceConnected)));
    // One bounded adapter-off retry is allowed; the second failure cleans up.
    expect(platform.notifyCalls, 2);
    expect(platform.disconnectCalls, greaterThanOrEqualTo(1));
  });

  test('a later connection is possible after failed cleanup', () async {
    const id = 'CB:4E:FD:EC:14:04';
    const name = 'NUX NGA-20';
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    platform.notifyFailuresBeforeSuccess = 2;

    final controller = createController([name], statuses.add);
    await controller.init((_, controllerDevices) {});
    addTearDown(controller.dispose);

    final failed = controller.connectToDevice(device);
    await _waitFor(() => platform.connectCalls == 1);
    platform.completeConnect(id);
    await failed;

    platform.notifyFailuresBeforeSuccess = 0;
    final retried = controller.connectToDevice(device);
    await _waitFor(() => platform.connectCalls == 2);
    platform.completeConnect(id);

    expect(await retried, isNotNull);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, isNotNull);
    expect(controller.isWriteReady, isTrue);
    expect(statuses.last, MidiSetupStatus.deviceConnected);
  });

  test(
    'stale asynchronous cleanup cannot tear down a newer connection',
    () async {
      const firstId = 'CB:4E:FD:EC:14:05';
      const secondId = 'CB:4E:FD:EC:14:06';
      const name = 'NUX NGA-20';
      final statuses = <MidiSetupStatus>[];
      final firstDevice = _device(firstId, name);
      final secondDevice = _device(secondId, name);

      // The first attempt fails while native cleanup is deliberately gated.
      // A newer attempt must wait until that cleanup has finished.
      final gate = Completer<void>();
      platform.firstDisconnectGate = gate;
      platform.notifyFailuresBeforeSuccess = 2;

      final controller = createController([name], statuses.add);
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      final stale = controller.connectToDevice(firstDevice);
      await _waitFor(() => platform.connectCalls == 1);
      platform.completeConnect(firstId);
      await _waitFor(() => platform.disconnectCalls == 1);

      final blocked = await controller.connectToDevice(secondDevice);
      expect(blocked, isNull);
      expect(platform.connectCalls, 1);

      gate.complete();
      expect(await stale, isNull);
      await _waitFor(
        () => statuses.contains(MidiSetupStatus.deviceDisconnected),
      );

      final newer = controller.connectToDevice(secondDevice);
      await _waitFor(() => platform.connectCalls == 2);
      platform.completeConnect(secondId);
      expect(await newer, isNotNull);
      await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
      expect(controller.connectedDevice, same(secondDevice));

      final disconnectsBefore = statuses
          .where((s) => s == MidiSetupStatus.deviceDisconnected)
          .length;
      // A late platform event from the old device must not tear down the newer
      // connection.
      platform.emitDisconnected(firstId);
      await Future<void>.delayed(Duration.zero);

      expect(controller.connectedDevice, same(secondDevice));
      expect(controller.isWriteReady, isTrue);
      expect(
        statuses.where((s) => s == MidiSetupStatus.deviceDisconnected),
        hasLength(disconnectsBefore),
      );
    },
  );

  test(
    'connect without a connected event never starts GATT discovery',
    () async {
      const id = 'CB:4E:FD:EC:14:07';
      const name = 'NUX NGA-20';
      // Models WinRT returning false: FBP returns from connect() immediately.
      platform.connectReturnsChanged = false;
      final statuses = <MidiSetupStatus>[];
      final device = _device(id, name);
      final controller = createController([name], statuses.add);
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      expect(await controller.connectToDevice(device), isNull);
      expect(platform.connectCalls, 1);
      expect(platform.discoverCalls, 0);
      expect(platform.disconnectCalls, 1);
      expect(controller.connectedDevice, isNull);
      await _waitFor(
        () => statuses.contains(MidiSetupStatus.deviceDisconnected),
      );
      expect(statuses, contains(MidiSetupStatus.deviceDisconnected));
      expect(statuses, isNot(contains(MidiSetupStatus.deviceConnected)));
    },
  );

  test('deferred connected event gates discovery until link-up', () async {
    const id = 'CB:4E:FD:EC:14:08';
    const name = 'NUX NGA-20';
    platform.connectReturnsChanged = false;
    final statuses = <MidiSetupStatus>[];
    final device = _device(id, name);
    final controller = createController([name], statuses.add);
    await controller.init((_, controllerDevices) {});
    addTearDown(controller.dispose);

    final pending = controller.connectToDevice(device);
    await _waitFor(() => platform.connectCalls == 1);
    expect(platform.discoverCalls, 0);

    platform.completeConnect(id);
    expect(await pending, isNotNull);
    expect(platform.discoverCalls, 1);
    await _waitFor(() => statuses.contains(MidiSetupStatus.deviceConnected));
    expect(statuses, contains(MidiSetupStatus.deviceConnected));
    expect(controller.connectedDevice, isNotNull);
  });

  test(
    'new connection attempts are rejected while cleanup is in flight',
    () async {
      const firstId = 'CB:4E:FD:EC:14:09';
      const secondId = 'CB:4E:FD:EC:14:0A';
      const name = 'NUX NGA-20';
      final gate = Completer<void>();
      platform.firstDisconnectGate = gate;
      platform.notifyFailuresBeforeSuccess = 2;

      final statuses = <MidiSetupStatus>[];
      final firstDevice = _device(firstId, name);
      final secondDevice = _device(secondId, name);
      final controller = createController([name], statuses.add);
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      final failing = controller.connectToDevice(firstDevice);
      await _waitFor(() => platform.connectCalls == 1);
      platform.completeConnect(firstId);
      await _waitFor(() => platform.disconnectCalls == 1);

      // The pending reservation and announced ids are still held, and the
      // explicit cleanup guard rejects a different device as well.
      expect(statuses, isNot(contains(MidiSetupStatus.deviceDisconnected)));
      expect(await controller.connectToDevice(secondDevice), isNull);
      expect(platform.connectCalls, 1);

      gate.complete();
      expect(await failing, isNull);
      await _waitFor(
        () => statuses.contains(MidiSetupStatus.deviceDisconnected),
      );

      final retry = controller.connectToDevice(secondDevice);
      await _waitFor(() => platform.connectCalls == 2);
      platform.completeConnect(secondId);
      expect(await retry, isNotNull);
      expect(controller.connectedDevice, same(secondDevice));
    },
  );

  test(
    'repeated advertisements during cleanup do not start a connection',
    () async {
      const id = 'CB:4E:FD:EC:14:0B';
      const name = 'NUX NGA-20';
      final gate = Completer<void>();
      platform.firstDisconnectGate = gate;
      platform.notifyFailuresBeforeSuccess = 2;

      final statuses = <MidiSetupStatus>[];
      final device = _device(id, name);
      late WindowsBleController controller;
      controller = createController([name], (status) {
        statuses.add(status);
        if (status == MidiSetupStatus.deviceFound) {
          controller.connectToDevice(device);
        }
      });
      await controller.init((_, controllerDevices) {});
      addTearDown(controller.dispose);

      await _waitFor(() => platform.startScanCalls > 0);
      platform.emitScan(id, name);
      await _waitFor(() => platform.connectCalls == 1);
      platform.completeConnect(id);
      await _waitFor(() => platform.disconnectCalls == 1);

      final foundBefore = statuses
          .where((s) => s == MidiSetupStatus.deviceFound)
          .length;
      final connectsBefore = platform.connectCalls;

      platform.emitScan(id, name);
      platform.emitScan(id, name);
      await Future<void>.delayed(Duration.zero);

      expect(platform.connectCalls, connectsBefore);
      expect(
        statuses.where((s) => s == MidiSetupStatus.deviceFound),
        hasLength(foundBefore),
      );
      expect(statuses, isNot(contains(MidiSetupStatus.deviceDisconnected)));

      gate.complete();
      await _waitFor(
        () => statuses.contains(MidiSetupStatus.deviceDisconnected),
      );
      expect(platform.connectCalls, connectsBefore);
    },
  );
}
