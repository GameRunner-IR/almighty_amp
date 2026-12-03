// Verifies that the shared BLE write queue retries transient GATT failures
// with bounded attempts and never spins forever on a permanently failing
// write.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';

class _FakeDevice extends BLEDevice {
  @override
  String get id => 'fake-device';

  @override
  String get name => 'Fake Device';

  @override
  Stream<BleDeviceState> get state => const Stream.empty();
}

class _FakeController extends BLEController {
  _FakeController({this.failuresBeforeSuccess = 0, this.alwaysFail = false})
      : super(const []);

  final int failuresBeforeSuccess;
  final bool alwaysFail;
  final List<List<int>> written = [];
  int attempts = 0;
  int queueEmptyCallbacks = 0;
  BLEDevice? _device;

  @override
  BLEDevice? get connectedDevice => _device;

  set device(BLEDevice? value) => _device = value;

  @override
  bool get isWriteReady => true;

  @override
  Future<bool> isAvailable() async => true;

  @override
  void startScanning() {}

  @override
  void stopScanning() {}

  @override
  Future<BLEConnection?> connectToDevice(BLEDevice device) async => null;

  @override
  Future<void> disconnectDevice() async {}

  @override
  void dispose() {}

  @override
  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener) {
    return const Stream<List<int>>.empty().listen(listener);
  }

  @override
  Future writeToCharacteristic(List<int> data, bool noResponse) async {
    attempts++;
    if (alwaysFail || attempts <= failuresBeforeSuccess) {
      throw StateError('simulated GATT write failure');
    }
    written.add(List<int>.from(data));
  }
}

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 200 && !condition(); i++) {
    await Future.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const packet = <int>[0x0b, 0xf0, 0x00, 0xb0, 0x7f];

  test('permanent write failure is dropped after bounded retries', () async {
    final controller = _FakeController(alwaysFail: true)..device = _FakeDevice();
    controller.sendData(packet);

    await _waitFor(() => controller.droppedPackets.isNotEmpty);

    expect(controller.attempts, BLEController.maxWriteAttempts);
    expect(controller.dataQueue, isEmpty);
    expect(controller.droppedPackets, hasLength(1));
    expect(controller.droppedPackets.first, packet);
  });

  test('transient write failure is retried and then succeeds', () async {
    final controller = _FakeController(failuresBeforeSuccess: 2)
      ..device = _FakeDevice();
    controller.sendData(packet);

    await _waitFor(() => controller.written.isNotEmpty);

    expect(controller.attempts, 3);
    expect(controller.droppedPackets, isEmpty);
    expect(controller.dataQueue, isEmpty);
    expect(controller.written.first, packet);
  });

  test('successful write resets retry state for later packets', () async {
    final controller = _FakeController(failuresBeforeSuccess: 2)
      ..device = _FakeDevice();
    final secondPacket = List<int>.from(packet)..[4] = 0x7e;
    controller.sendData(packet);
    await _waitFor(() => controller.written.isNotEmpty);
    controller.sendData(secondPacket);
    await _waitFor(() => controller.written.length == 2);

    expect(controller.attempts, 4);
    expect(controller.droppedPackets, isEmpty);
    expect(controller.written.last, secondPacket);
  });

  test('queue is cleared when no device is connected', () async {
    final controller = _FakeController(alwaysFail: true);
    controller.sendData(packet);
    await _waitFor(() => controller.dataQueue.isEmpty);

    expect(controller.attempts, 0);
    expect(controller.droppedPackets, isEmpty);
  });

  test('queue empty callback fires after writes complete', () async {
    final controller = _FakeController()..device = _FakeDevice();
    controller.onDataQueueEmpty(() => controller.queueEmptyCallbacks++);
    controller.sendData(packet);
    await _waitFor(() => controller.queueEmptyCallbacks == 1);

    expect(controller.queueEmptyCallbacks, 1);
  });
}
