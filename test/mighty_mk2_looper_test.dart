// Verifies MKII devices use the legacy Looper interface (Mighty Space-style)
// while speaking the actual MKII BLE-MIDI protocol.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/UI/app_tabs.dart';
import 'package:almighty_amp/UI/pages/drumsPage.dart';
import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';
import 'package:almighty_amp/bluetooth/devices/features/looper.dart';
import 'package:almighty_amp/midi/ControllerConstants.dart';
import 'package:almighty_amp/midi/MidiControllerManager.dart';
import 'package:almighty_amp/midi/controllers/ControllerHotkey.dart';

class _FakeDevice extends BLEDevice {
  @override
  String get id => 'fake';

  @override
  String get name => 'Fake';

  @override
  Stream<BleDeviceState> get state => const Stream<BleDeviceState>.empty();
}

class _FakeBleController extends BLEController {
  _FakeBleController() : super(<String>[]);
  final List<List<int>> written = [];
  final StreamController<List<int>> _rx = StreamController<List<int>>.broadcast();
  final _FakeDevice _device = _FakeDevice();

  void emitReceived(List<int> data) => _rx.add(data);
  void setStatus(MidiSetupStatus status) => setMidiSetupStatus(status);

  @override
  BLEDevice? get connectedDevice => _device;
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
  Future<void> disconnectDevice() async {
    setMidiSetupStatus(MidiSetupStatus.deviceDisconnected);
  }
  @override
  StreamSubscription<List<int>> registerDataListener(Function(List<int>) listener) {
    return _rx.stream.listen(listener);
  }
  @override
  Future<void> writeToCharacteristic(List<int> data, bool noResponse) async {
    written.add(List<int>.from(data));
  }
  @override
  void dispose() {
    _rx.close();
  }
}



const modeCc = 0x51;
const switchCc = 0x6b;
const levelCc = 0x50;
const recPlayDubValue = 0x01;
const stopValue = 0x02;
const clearValue = 0x04;
const undoRedoValue = 0x08;

List<int> cc(int controlNumber, int value) => [0x80, 0x80, 0xb0, controlNumber, value];
List<int> looperAction(int value) => cc(modeCc, value);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');
  const MethodChannel sharedPrefsChannel =
      MethodChannel('plugins.flutter.io/shared_preferences');
  const String wakelockToggleChannel =
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';

  late NuxDeviceControl control;
  late _FakeBleController bleController;

  void stubPlatformChannels() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async => '.');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sharedPrefsChannel, (call) async {
      if (call.method == 'getAll') return <String, Object>{};
      return null;
    });
    final codec = const StandardMessageCodec();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(wakelockToggleChannel, (message) async {
      return codec.encodeMessage(<Object?>[null]);
    });
  }

  int indexOfDevice(String productStringId) {
    final list = control.deviceList;
    for (var i = 0; i < list.length; i++) {
      if (list[i].productStringId == productStringId) return i;
    }
    throw StateError('Missing device $productStringId');
  }

  setUp(() async {
    stubPlatformChannels();
    control = NuxDeviceControl.instance();
    bleController = _FakeBleController();
    BLEMidiHandler.instance().bleController = bleController;
    BLEMidiHandler.instance().permissionGrantedForTesting = true;
    bleController.setStatus(MidiSetupStatus.deviceConnected);
    control.clearPresetData();
    await MidiControllerManager().loadConfig();
  });

  tearDown(() async {
    bleController.disconnectDevice();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  group('availability', () {
    test('Looper capability is inherited by all MKII models and Space', () {
        final mk20 = control.deviceList[indexOfDevice('mighty_20_mk2')];
        final mk40 = control.deviceList[indexOfDevice('mighty_40_mk2')];
        final mk60 = control.deviceList[indexOfDevice('mighty_60_mk2')];
        final space = control.deviceList[indexOfDevice('mighty_space')];
        final plugPro = control.deviceList[indexOfDevice('mighty_plug_pro')];
        final lite = control.deviceList[indexOfDevice('mighty_lite2')];

        expect(mk20 is Looper, isTrue);
        expect(mk40 is Looper, isTrue);
        expect(mk60 is Looper, isTrue);
        expect(space is Looper, isTrue);
        expect(plugPro is Looper, isFalse);
        expect(lite is Looper, isFalse);
    });

    test('no dedicated MKII looper tab is exposed', () {
      final mk20 = control.deviceList[indexOfDevice('mighty_20_mk2')];
      expect(appTabsForDevice(mk20).length, 5);
      expect(appTabsForDevice(mk20).any((t) => t.label == 'Looper'), isFalse);
    });
  });

  group('legacy Looper consumers', () {
    testWidgets('MKII has legacy Drums Looper control', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      control.deviceIndex = indexOfDevice('mighty_20_mk2');
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DrumsPage())));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Looper'), findsOneWidget);
    });

    testWidgets('Mighty Space keeps the legacy Drums Looper control', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      control.deviceIndex = indexOfDevice('mighty_space');
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DrumsPage())));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Looper'), findsOneWidget);
    });

    test('Looper hotkeys work for MKII and Mighty Space', () async {
      Future<void> expectHotkey(String productStringId, List<int> expected) async {
        control.deviceIndex = indexOfDevice(productStringId);
        expect(control.device.productStringId, productStringId);
        bleController.written.clear();
        final hotkey = ControllerHotkey(
          control: HotkeyControl.LooperRecord,
          index: 0,
          subIndex: 0,
          hotkeyCode: 0,
          hotkeyName: 'rec',
          invertSlider: false,
          onHotkeyReceived: (_) {},
        );
        hotkey.execute(null);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(bleController.written, [expected]);
      }

      await expectHotkey('mighty_20_mk2', looperAction(recPlayDubValue));
      // Mighty Space legacy looper record uses Plug Pro CC LOOPSTATE (81) value 1.
      await expectHotkey('mighty_space', cc(81, 1));
    });
  });

  group('MKII protocol through legacy Looper interface', () {
    test('sends MKII CC commands', () async {
      control.deviceIndex = indexOfDevice('mighty_20_mk2');
      expect(control.device.productStringId, 'mighty_20_mk2');
      expect(control.isConnected, isTrue, reason: 'BLE must be connected for MKII looper send');
      final looper = control.device as Looper;

      bleController.written.clear();
      looper.looperRecordPlay();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bleController.written, isNotEmpty, reason: 'written=${bleController.written}');
      expect(bleController.written.last, looperAction(recPlayDubValue));

      bleController.written.clear();
      looper.looperStop();
      await Future<void>.delayed(Duration.zero);
      expect(bleController.written.last, looperAction(stopValue));

      bleController.written.clear();
      looper.looperClear();
      await Future<void>.delayed(Duration.zero);
      expect(bleController.written.last, looperAction(clearValue));

      bleController.written.clear();
      looper.looperUndoRedo();
      await Future<void>.delayed(Duration.zero);
      expect(bleController.written.last, looperAction(undoRedoValue));

      bleController.written.clear();
      looper.looperLevel(73);
      await Future<void>.delayed(Duration.zero);
      expect(bleController.written.last, cc(levelCc, 73));

      bleController.written.clear();
      looper.looperNrAr(true);
      await Future<void>.delayed(Duration.zero);
      expect(bleController.written.last, cc(switchCc, 0x01));
    });
  });
}
