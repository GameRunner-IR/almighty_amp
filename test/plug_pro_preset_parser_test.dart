// Regression tests for Plug Pro preset SysEx parsing.
// Covers boundary splitting, payload 0x70 bytes, validation, and recovery.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';
import 'package:almighty_amp/bluetooth/devices/NuxConstants.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMightyLiteMk2.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMightyPlugPro.dart';
import 'package:almighty_amp/bluetooth/devices/communication/plugProCommunication.dart';
import 'package:almighty_amp/platform/simpleSharedPrefs.dart';

class _FakeBleController extends BLEController {
  _FakeBleController() : super(<String>[]);
  final List<List<int>> written = [];

  // Keep this null so NuxDeviceControl's constructor does not treat the fake
  // controller as an active connection during initialization.
  @override
  BLEDevice? get connectedDevice => null;
  @override
  Future<bool> isAvailable() async => true;
  @override
  bool get isWriteReady => true;
  @override
  Future init(ScanResultsCallback callback) async {}
  @override
  void startScanning() {}
  @override
  void stopScanning() {}
  @override
  Future<BLEConnection?> connectToDevice(BLEDevice device) async => null;
  @override
  void disconnectDevice() {}

  @override
  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener) {
    return const Stream<List<int>>.empty().listen(listener);
  }

  @override
  Future<void> writeToCharacteristic(List<int> data, bool noResponse) async {
    written.add(List<int>.from(data));
  }

  @override
  void dispose() {}
}

List<int> buildPresetPieceMessage({
  required int patchIndex,
  required int current,
  required int total,
  required List<int> payload,
  int dir = SyxDir.kSYXDIR_REQ,
}) {
  final pieceInfo = ((total & 0x0f) << 4) | (current & 0x0f);
  return <int>[
    0x80,
    0x80,
    MidiMessageValues.sysExStart,
    0x43,
    0x58,
    SysexPrivacy.kSYSEX_PRIVATE,
    SyxMsg.kSYX_PRESET,
    dir,
    patchIndex,
    pieceInfo,
    ...payload,
    0x80,
    MidiMessageValues.sysExEnd,
  ];
}

List<int> buildCoalescedPresetMessages(List<List<int>> messages) {
  final out = <int>[];
  for (final msg in messages) {
    out.addAll(msg);
  }
  return out;
}

List<List<int>> splitIntoThreePieces(List<int> data) {
  final third = (data.length / 3).ceil();
  return [
    data.sublist(0, third),
    data.sublist(third, (third * 2).clamp(0, data.length)),
    data.sublist((third * 2).clamp(0, data.length)),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final prefsDir =
        Directory.systemTemp.createTempSync('plug_pro_preset_parser_');
    final defaultMessenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    defaultMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      if (call.method == 'getApplicationSupportDirectory' ||
          call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getExternalStorageDirectory') {
        return prefsDir.path;
      }
      return null;
    });

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.isEnabled',
    ]) {
      messenger.setMockMessageHandler(channel, (message) async {
        return const StandardMessageCodec().encodeMessage(<Object?>[]);
      });
    }

    SharedPrefs().remove(SettingsKeys.mk2BluetoothEQ);
    SharedPrefs().remove(SettingsKeys.mk2UsbAudio);
  });

  late _FakeBleController bleController;

  setUp(() async {
    bleController = _FakeBleController();
    BLEMidiHandler.instance().bleController = bleController;
    BLEMidiHandler.instance().permissionGrantedForTesting = true;
    NuxDeviceControl.instance().clearPresetData();
  });

  group('PlugPro preset parser', () {
    test('valid 3-piece preset assembles successfully', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;
      final preset = device.getPreset(1);
      final fullData = preset.createNuxDataFromPreset().sublist(2);
      final pieces = splitIntoThreePieces(fullData);
      expect(pieces.length, 3);

      for (var i = 0; i < pieces.length; i++) {
        communication.handlePresetDataPieceForTest(buildPresetPieceMessage(
          patchIndex: 1,
          current: i,
          total: 3,
          payload: pieces[i],
        ).sublist(6));
      }

      expect(preset.payloadPiecesReady(), isTrue);
      final assembled = preset.nuxDataPieces.expand((p) => p).toList();
      expect(assembled, fullData);
    });

    test('payload byte 0x70 is not treated as message boundary', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;
      final preset = device.getPreset(2);
      final fullData = preset.createNuxDataFromPreset().sublist(2);
      // Force a valid 7-bit payload byte that used to trigger false split.
      fullData[0] = 0x70;
      fullData[5] = 0x70;

      final pieces = splitIntoThreePieces(fullData);
      for (var i = 0; i < pieces.length; i++) {
        expect(
          () => communication.handlePresetDataPieceForTest(
              buildPresetPieceMessage(
            patchIndex: 2,
            current: i,
            total: 3,
            payload: pieces[i],
          ).sublist(6)),
          returnsNormally,
        );
      }

      expect(preset.payloadPiecesReady(), isTrue);
      final assembled = preset.nuxDataPieces.expand((p) => p).toList();
      expect(assembled, fullData);
    });

    test('multiple coalesced preset messages are parsed', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;
      final preset0 = device.getPreset(0);
      final preset1 = device.getPreset(1);
      final full0 = preset0.createNuxDataFromPreset().sublist(2);
      final full1 = preset1.createNuxDataFromPreset().sublist(2);
      full0[1] = 0x70; // payload byte should not break splitting

      final msg0 = buildPresetPieceMessage(
          patchIndex: 0, current: 0, total: 1, payload: full0);
      final msg1 = buildPresetPieceMessage(
          patchIndex: 1, current: 0, total: 1, payload: full1);
      final coalesced = buildCoalescedPresetMessages([msg0, msg1]);

      expect(() => communication.onDataReceive(coalesced), returnsNormally);

      expect(preset0.payloadPiecesReady(), isTrue);
      expect(preset1.payloadPiecesReady(), isTrue);
      expect(preset0.nuxDataPieces.expand((p) => p).toList(), full0);
      expect(preset1.nuxDataPieces.expand((p) => p).toList(), full1);
    });

    test('truncated/malformed fragments do not crash receive path', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;

      final malformed = <List<int>>[
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 0], // too short, old crash
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ], // shorter
        [SyxMsg.kSYX_PRESET], // minimal
        [], // empty
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 0, 0x00, 1], // total==0
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 0, 0x31, 1], // current>=total
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 255, 0x11, 1], // bad patch
        [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 0, 0x21], // header only, no payload
        [0x99, SyxDir.kSYXDIR_REQ, 0, 0x11, 1], // unexpected message type
      ];

      for (final piece in malformed) {
        expect(() => communication.handlePresetDataPieceForTest(piece),
            returnsNormally,
            reason: 'piece=$piece');
      }
    });

    test('invalid piece metadata/indices are rejected by Preset', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final preset = device.getPreset(0);
      preset.resetNuxData();

      expect(preset.addNuxPayloadPiece([1, 2, 3], 0, 0), isFalse);
      expect(preset.addNuxPayloadPiece([1, 2, 3], -1, 3), isFalse);
      expect(preset.addNuxPayloadPiece([1, 2, 3], 3, 3), isFalse);
      expect(preset.addNuxPayloadPiece([1, 2, 3], 1, 3), isTrue);
      expect(preset.payloadPiecesReady(), isFalse);
    });

    test('valid preset assembles after malformed fragment', () {
      final device = NuxMightyPlugPro(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;
      final preset = device.getPreset(3);
      final fullData = preset.createNuxDataFromPreset().sublist(2);
      final pieces = splitIntoThreePieces(fullData);

      // Malformed fragment first (old crash shape).
      expect(
          () => communication.handlePresetDataPieceForTest(
              [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 3]),
          returnsNormally);

      for (var i = 0; i < pieces.length; i++) {
        communication.handlePresetDataPieceForTest(buildPresetPieceMessage(
          patchIndex: 3,
          current: i,
          total: 3,
          payload: pieces[i],
        ).sublist(6));
      }

      expect(preset.payloadPiecesReady(), isTrue);
      expect(preset.nuxDataPieces.expand((p) => p).toList(), fullData);
    });

    test('LiteMk2 inherits safe preset parsing behavior', () {
      final device = NuxMightyLiteMk2(NuxDeviceControl.instance());
      final communication = device.communication as PlugProCommunication;
      final preset = device.getPreset(0);
      final fullData = preset.createNuxDataFromPreset().sublist(2);
      fullData[2] = 0x70; // payload byte that previously caused bad split

      expect(
          () => communication.handlePresetDataPieceForTest(
              [SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, 0]),
          returnsNormally);

      final pieces = splitIntoThreePieces(fullData);
      for (var i = 0; i < pieces.length; i++) {
        communication.handlePresetDataPieceForTest(buildPresetPieceMessage(
          patchIndex: 0,
          current: i,
          total: 3,
          payload: pieces[i],
        ).sublist(6));
      }

      expect(preset.payloadPiecesReady(), isTrue);
      expect(preset.nuxDataPieces.expand((p) => p).toList(), fullData);
    });
  });
}