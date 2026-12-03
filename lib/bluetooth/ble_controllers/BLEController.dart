import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../devices/NuxConstants.dart';

enum MidiSetupStatus {
  bluetoothOff,
  deviceIdle,
  deviceSearching,
  deviceFound,
  deviceConnecting,
  deviceConnected,
  deviceDisconnected,
  unknown
}

enum BleState { off, on }

enum BleDeviceState { disconnected, connecting, connected, disconnecting }

enum BleError {
  unavailable,
  permissionDenied,
  locationServiceOff,
  scanPermissionDenied
}

typedef ScanResultsCallback = void Function(
    List<BLEScanResult> nuxDevices, List<BLEScanResult> controllerDevices);

abstract class BLEScanResult {
  String get id;
  String get name;

  late BLEDevice _device;

  @protected
  set device(BLEDevice val) => _device = val;
  BLEDevice get device => _device;
}

abstract class BLEDevice {
  String get name;
  String get id;

  ///Returns a stream telling the connection state of a device
  ///Used only for MIDI foot controllers and not for amps
  Stream<BleDeviceState> get state;
}

/// Ble connection class used for MIDI foot controllers only
/// Not needed for amps
class BLEConnection {
  final Stream<List<int>> _dataStream;
  Stream<List<int>> get data => _dataStream;

  BLEConnection(this._dataStream);
}

abstract class BLEController {
  static const String midiServiceGuid = "03b80e5a-ede8-4b33-a751-6ce34ec4c700";
  static const String midiCharacteristicGuid =
      "7772e5db-3868-4112-a1a9-f2669d106bf3";

  MidiSetupStatus _currentStatus = MidiSetupStatus.unknown;
  final StreamController<MidiSetupStatus> _status =
      StreamController.broadcast();
  Stream<MidiSetupStatus> get status => _status.stream;

  BleState _bleState = BleState.off;
  @protected
  set bleState(BleState state) => _bleState = state;
  BleState get bleState => _bleState;

  @protected
  set currentStatus(MidiSetupStatus val) => _currentStatus = val;
  MidiSetupStatus get currentStatus => _currentStatus;

  BLEDevice? get connectedDevice;
  final StreamController<bool> _scanStatus = StreamController.broadcast();
  Stream<bool> get isScanningStream => _scanStatus.stream;

  bool _isScanning = false;
  bool get isScanning => _isScanning;

  /// Bounded retries prevent a single failed GATT write from keeping the
  /// queued sender in a tight loop forever.
  static const int maxWriteAttempts = 3;
  static const int _retryBaseMilliseconds = 50;
  static const int _retryMaxMilliseconds = 500;
  static const int _maxRecordedDrops = 20;

  ListQueue<List<int>> dataQueue = ListQueue<List<int>>();
  bool _isSendingQueue = false;
  int _consecutiveWriteFailures = 0;
  BLEDevice? _queueDevice;
  final List<List<int>> _droppedPackets = [];

  List<List<int>> get droppedPackets => List.unmodifiable(_droppedPackets);

  @protected
  late List<String> Function() deviceListProvider;

  @protected
  late ScanResultsCallback onScanResults;

  @protected
  List<String> forcedDevices;

  BLEController(this.forcedDevices);

  void setAmpDeviceIdProvider(List<String> Function() provider) {
    deviceListProvider = provider;
  }

  Future init(ScanResultsCallback callback) async {
    onScanResults = callback;
  }

  Future<bool> isAvailable();

  void startScanning();
  void stopScanning();

  Future<BLEConnection?> connectToDevice(BLEDevice device);
  Future<void> disconnectDevice();

  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener);

  void sendData(List<int> data) {
    var queueLength = dataQueue.length;

    if (data[2] == MidiMessageValues.controlChange && dataQueue.isNotEmpty) {
      //check if another CC message with the same code is in the queue and remove it
      dataQueue.removeWhere((element) =>
          element[2] == MidiMessageValues.controlChange &&
          element[3] == data[3]);
    }

    dataQueue.addLast(data);
    if (queueLength == 0) _queueSender();
  }

  void clearDataQueue() {
    if (dataQueue.isNotEmpty) {
      debugPrint('BLE queue: cleared ${dataQueue.length} pending packet(s)');
    }
    dataQueue.clear();
    _resetQueueState();
  }

  void _resetQueueState() {
    _consecutiveWriteFailures = 0;
    _queueDevice = connectedDevice;
  }

  Duration _retryDelay() {
    final shift = _consecutiveWriteFailures - 1;
    var milliseconds = _retryBaseMilliseconds * (1 << (shift < 0 ? 0 : shift));
    if (milliseconds > _retryMaxMilliseconds) {
      milliseconds = _retryMaxMilliseconds;
    }
    return Duration(milliseconds: milliseconds);
  }

  String _describePacket(List<int> data) =>
      data.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

  void _recordDroppedPacket(List<int> data) {
    if (_droppedPackets.length >= _maxRecordedDrops) {
      _droppedPackets.removeAt(0);
    }
    _droppedPackets.add(List<int>.from(data));
    debugPrint('BLE queue: exhausted retries, dropped packet: ${_describePacket(data)}');
  }

  VoidCallback? _onQueueEmpty;

  void onDataQueueEmpty(VoidCallback onQueueEmpty) {
    if (dataQueue.isEmpty) {
      onQueueEmpty.call();
    } else {
      _onQueueEmpty = onQueueEmpty;
    }
  }

  void dispose();

  void _queueSender() async {
    if (_isSendingQueue) return;
    _isSendingQueue = true;
    _resetQueueState();
    try {
      bool noResponse = true;
      while (dataQueue.isNotEmpty) {
        final device = connectedDevice;
        if (device == null || !identical(device, _queueDevice)) {
          // A disconnect or a different device must not receive packets that
          // were queued for the previous connection.
          dataQueue.clear();
          _resetQueueState();
          break;
        }
        if (!isWriteReady) {
          dataQueue.clear();
          _resetQueueState();
          break;
        }

        final data = dataQueue.first;
        var written = false;
        var attempt = 0;
        while (!written && attempt < maxWriteAttempts) {
          attempt++;
          try {
            //try to combine CC messages in single running message
            //default MTU 23 bytes per packet (maybe 20???)
            /*int elementsCount = 0;
            if ((data[2] == MidiMessageValues.controlChange ||
                    data[2] == MidiMessageValues.programChange) &&
                dataQueue.length > 1) {
              for (var element in dataQueue) {
                if (element[2] == MidiMessageValues.controlChange ||
                    element[2] == MidiMessageValues.programChange) {
                  elementsCount++;
                  if (elementsCount == 2) break;
                } else {
                  break;
                }
              }
              List<int> dataPacket = [data[0], data[1], data[2]];
              for (int i = 0; i < elementsCount; i++) {
                var dataElement = dataQueue.elementAt(i);
                dataPacket.add(dataElement[3]);
                dataPacket.add(dataElement[4]);
              }
              await writeToCharacteristic(dataPacket);
              print("Combined: ${dataPacket.toString()}");
              for (int i = 0; i < elementsCount; i++) {
                dataQueue.removeFirst();
              }
            } else {*/
            //any other message
            if (Platform.isAndroid &&
                data[2] == MidiMessageValues.sysExStart &&
                data[6] == SyxMsg.kSYX_MODULELINK) {
              noResponse = false;
              await Future.delayed(const Duration(milliseconds: 100));
            }
            await writeToCharacteristic(data, noResponse);
            if (Platform.isAndroid) {
              await Future.delayed(const Duration(milliseconds: 10));
            }
            noResponse = true;
            written = true;
            _consecutiveWriteFailures = 0;
          } catch (e) {
            _consecutiveWriteFailures++;
            debugPrint('BLE queue: write attempt $attempt/$maxWriteAttempts '
                'failed: $e');
            if (attempt < maxWriteAttempts) {
              await Future.delayed(_retryDelay());
            }
          }
        }

        final stillQueued =
            dataQueue.isNotEmpty && identical(dataQueue.first, data);
        if (!written && stillQueued) {
          _recordDroppedPacket(data);
        }
        if (stillQueued) {
          dataQueue.removeFirst();
        }
      }
      _onQueueEmpty?.call();
      _onQueueEmpty = null;
    } finally {
      _isSendingQueue = false;
      _consecutiveWriteFailures = 0;
      _queueDevice = null;
    }
  }

  @protected
  void setMidiSetupStatus(MidiSetupStatus status) {
    _currentStatus = status;
    _status.add(status);
  }

  @protected
  void setScanningStatus(bool scanning) {
    _isScanning = scanning;
    _scanStatus.add(scanning);
  }

  bool get isWriteReady;
  Future writeToCharacteristic(List<int> data, bool noResponse);
}
