// Verifies the dedicated Mighty MKII Looper tab and its exact CC commands.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:almighty_amp/UI/app_tabs.dart';
import 'package:almighty_amp/UI/mainTabs.dart';
import 'package:almighty_amp/UI/pages/drumsPage.dart';
import 'package:almighty_amp/UI/pages/drum_editor/looperPage.dart';
import 'package:almighty_amp/UI/pages/mk2LooperPage.dart';
import 'package:almighty_amp/UI/widgets/bottomBar.dart';
import 'package:almighty_amp/UI/widgets/thickSlider.dart';
import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/bleMidiHandler.dart';
import 'package:almighty_amp/bluetooth/ble_controllers/BLEController.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty20Mk2.dart';
import 'package:almighty_amp/bluetooth/devices/communication/plugProCommunication.dart';
import 'package:almighty_amp/bluetooth/devices/features/looper.dart';
import 'package:almighty_amp/bluetooth/devices/features/mk2Looper.dart';
import 'package:almighty_amp/midi/ControllerConstants.dart';
import 'package:almighty_amp/midi/controllers/ControllerHotkey.dart';

const modeCc = 0x51;
const transportCc = 0x6b;
const levelCc = 0x50;

List<int> cc(int controlNumber, int value) =>
    [0x80, 0x80, 0xb0, controlNumber, value];

ControllerHotkey _looperRecordHotkey() => ControllerHotkey(
      onHotkeyReceived: (_) {},
      control: HotkeyControl.LooperRecord,
      index: 0,
      subIndex: 0,
      hotkeyCode: 0,
      hotkeyName: 'Looper Record',
      invertSlider: false,
    );

class _FakeDevice extends BLEDevice {
  @override
  String get id => 'mk2-looper-test-device';

  @override
  String get name => 'NUX NGA-20';

  @override
  Stream<BleDeviceState> get state => const Stream.empty();
}

class _FakeController extends BLEController {
  _FakeController() : super(const []);

  final List<List<int>> written = <List<int>>[];
  BLEDevice? _device;

  BLEDevice? get connectedDevice => _device;

  set connectedDevice(BLEDevice? value) => _device = value;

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
  void disconnectDevice() {}

  @override
  void dispose() {}

  @override
  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener) {
    return const Stream<List<int>>.empty().listen(listener);
  }

  @override
  Future writeToCharacteristic(List<int> data, bool noResponse) async {
    written.add(List<int>.from(data));
  }
}

Future<void> _waitForWrites(_FakeController controller, int count) async {
  for (var i = 0; i < 100 && controller.written.length < count; i++) {
    await Future.delayed(const Duration(milliseconds: 5));
  }
}

Future<void> _pumpForWrites(
    WidgetTester tester, _FakeController controller, int count) async {
  for (var i = 0; i < 100 && controller.written.length < count; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory prefsDir;
  late BLEController originalController;
  late _FakeController bleController;
  late NuxDeviceControl control;

  int indexOfDevice(String id) => control.deviceList
      .indexWhere((device) => device.productStringId == id);

  setUpAll(() {
    prefsDir = Directory.systemTemp.createTempSync('mk2_looper_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      if (call.method == 'getApplicationSupportDirectory' ||
          call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getExternalStorageDirectory') {
        return prefsDir.path;
      }
      return null;
    });
    for (final channel in [
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.isEnabled',
    ]) {
      messenger.setMockMessageHandler(channel, (message) async {
        return const StandardMessageCodec().encodeMessage(<Object?>[]);
      });
    }
    originalController = BLEMidiHandler.instance().bleController;
  });

  setUp(() async {
    bleController = _FakeController();
    BLEMidiHandler.instance().bleController = bleController;
    await BLEMidiHandler.instance().initBle((_, __) {});

    // The singleton constructor checks isConnected; connect only after it has
    // finished initializing, otherwise sendAmpLevel() re-enters construction.
    control = NuxDeviceControl.instance();
    control.deviceIndex = indexOfDevice('mighty_20_mk2');
    bleController.connectedDevice = _FakeDevice();
  });

  tearDown(() {
    bleController.connectedDevice = null;
    control.deviceIndex = 0;
    BLEMidiHandler.instance().bleController = originalController;
  });

  group('availability', () {
    test('Looper capability is inherited by all MKII models only', () {
      for (final id in [
        'mighty_20_mk2',
        'mighty_40_mk2',
        'mighty_60_mk2',
      ]) {
        final device = control.getDeviceFromId(id)!;
        expect(device.supportsLooperTab, isTrue, reason: id);
        // The dedicated tab must not opt MKII devices into the legacy Looper
        // consumers (drum editor, hotkeys setup and MIDI-controller hotkeys).
        expect(device, isNot(isA<Looper>()), reason: id);
        expect(device, isA<NuxMighty20Mk2>(), reason: id);
      }

      // Mighty Space has a Looper inside the drum editor, but no dedicated tab.
      final plugPro = control.getDeviceFromId('mighty_plug_pro')!;
      final space = control.getDeviceFromId('mighty_space')!;
      expect(plugPro.supportsLooperTab, isFalse);
      expect(space.supportsLooperTab, isFalse);
      expect(space, isA<Looper>());
    });

    test('tab order inserts Looper before Settings only when supported', () {
      final mk2 = control.getDeviceFromId('mighty_20_mk2')!;
      final space = control.getDeviceFromId('mighty_space')!;

      expect(appTabsForDevice(mk2).map((tab) => tab.label),
          ['Editor', 'Presets', 'Drums', 'Jam Tracks', 'Looper', 'Settings']);
      expect(appTabsForDevice(space).map((tab) => tab.label),
          ['Editor', 'Presets', 'Drums', 'Jam Tracks', 'Settings']);

      expect(clampTabIndex(5, 5), 4);
      expect(clampTabIndex(4, 6), 4);
      expect(clampTabIndex(5, 6), 5);
    });
  });

  group('navigation', () {
    testWidgets('bottom bar exposes Looper at index 4 on MKII', (tester) async {
      final tabs = appTabsForDevice(control.getDeviceFromId('mighty_20_mk2')!);
      final tapped = <int>[];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomBar(
            index: 0,
            tabs: tabs,
            onTap: tapped.add,
          ),
        ),
      ));

      await tester.tap(find.text('Looper'));
      expect(tapped, [4]);
    });

    testWidgets(
        'bottom bar has no Looper and keeps Settings at index 4 otherwise',
        (tester) async {
      final tabs = appTabsForDevice(control.getDeviceFromId('mighty_space')!);
      final tapped = <int>[];

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomBar(
            index: 0,
            tabs: tabs,
            onTap: tapped.add,
          ),
        ),
      ));

      expect(find.text('Looper'), findsNothing);
      await tester.tap(find.text('Settings'));
      expect(tapped, [4]);
    });
  });

  group('legacy Looper consumers', () {
    Future<void> pumpDrumEditor(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: const Scaffold(body: DrumsPage()),
        ),
      ));
    }

    testWidgets('MKII has no legacy Drums Looper control', (tester) async {
      control.deviceIndex = indexOfDevice('mighty_20_mk2');
      await pumpDrumEditor(tester);

      expect(find.byType(LooperControl), findsNothing);
      expect(find.text('Looper'), findsNothing);
      expect(find.text('Recording'), findsNothing);
    });

    testWidgets('Mighty Space keeps the legacy Drums Looper control',
        (tester) async {
      control.deviceIndex = indexOfDevice('mighty_space');
      await pumpDrumEditor(tester);

      expect(find.text('Looper'), findsOneWidget);
      await tester.tap(find.text('Looper'));
      await tester.pump();
      expect(find.byType(LooperControl), findsOneWidget);
      expect(find.text('Recording'), findsOneWidget);
    });

    test('Looper hotkeys stay off for MKII and work for Mighty Space', () async {
      final hotkey = _looperRecordHotkey();

      control.deviceIndex = indexOfDevice('mighty_20_mk2');
      bleController.written.clear();
      hotkey.execute(null);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(bleController.written, isEmpty);

      control.deviceIndex = indexOfDevice('mighty_space');
      bleController.written.clear();
      hotkey.execute(null);
      await _waitForWrites(bleController, 1);
      expect(bleController.written, [cc(modeCc, 0x01)]);
    });
  });

  group('exact MIDI commands', () {
    Future<void> expectCommand(void Function() action, List<int> expected) async {
      bleController.written.clear();
      action();
      await _waitForWrites(bleController, 1);
      expect(bleController.written, [expected]);
    }

    test('buttons use the documented CC numbers and values', () async {
      final looper = Mk2LooperController(control);

      await expectCommand(looper.selectAuto, cc(modeCc, 0x01));
      await expectCommand(looper.selectNormal, cc(modeCc, 0x02));
      await expectCommand(looper.record, cc(modeCc, 0x04));
      await expectCommand(looper.clear, cc(modeCc, 0x08));
      await expectCommand(looper.stop, cc(transportCc, 0x01));
      await expectCommand(looper.undo, cc(transportCc, 0x00));
    });

    test('level is decimal 0-100 directly encoded in CC #80', () async {
      final looper = Mk2LooperController(control);

      await expectCommand(() => looper.setLevel(0), cc(levelCc, 0x00));
      await expectCommand(() => looper.setLevel(50), cc(levelCc, 0x32));
      await expectCommand(() => looper.setLevel(100), cc(levelCc, 0x64));
      await expectCommand(() => looper.setLevel(37), cc(levelCc, 37));
      await expectCommand(() => looper.setLevel(73), cc(levelCc, 73));
    });

    test('level is clamped to the integer 0-100 range', () async {
      final looper = Mk2LooperController(control);

      await expectCommand(() => looper.setLevel(-5), cc(levelCc, 0x00));
      await expectCommand(() => looper.setLevel(120), cc(levelCc, 0x64));
      expect(looper.level, 100);
    });

    test('repeating a level does not send another command', () async {
      final looper = Mk2LooperController(control);
      looper.setLevel(50);
      await _waitForWrites(bleController, 1);

      bleController.written.clear();
      looper.setLevel(50);
      looper.setLevel(50);
      await Future.delayed(const Duration(milliseconds: 30));

      expect(bleController.written, isEmpty);

      looper.setLevel(51);
      await _waitForWrites(bleController, 1);
      expect(bleController.written, [cc(levelCc, 51)]);
    });

    test('no read-back request is invented for the MKII', () async {
      // MKII devices are not Looper implementations, so the legacy
      // requestLooperSettings() path cannot be invoked for them.
      final mk2 = control.getDeviceFromId('mighty_20_mk2')!;
      expect(mk2, isNot(isA<Looper>()));
      await Future.delayed(const Duration(milliseconds: 30));
      expect(bleController.written, isEmpty);
    });

    test('unknown MKII Looper feedback does not change local state', () async {
      final mk2 =
          control.getDeviceFromId('mighty_20_mk2')! as NuxMighty20Mk2;
      final looper = mk2.mk2Looper;

      looper.setLevel(50);
      await _waitForWrites(bleController, 1);
      bleController.written.clear();

      // Plug Pro/Space feedback for level and record state must not be
      // interpreted as MKII Looper state.
      mk2.communication.onDataReceive(cc(levelCc, 100));
      mk2.communication.onDataReceive(cc(modeCc, 0x02));
      await Future.delayed(const Duration(milliseconds: 30));

      expect(looper.level, 50);
      final communication = mk2.communication as PlugProCommunication;
      expect(communication.config.looperData.loopState, 0);
      expect(bleController.written, isEmpty);
    });
  });

  group('Looper page', () {
    testWidgets('shows the required controls and sends button commands',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MightyMk2LooperPage(),
        ),
      ));

      expect(find.text('REC'), findsOneWidget);
      expect(find.text('STOP'), findsOneWidget);
      expect(find.text('CLEAR'), findsOneWidget);
      expect(find.text('UNDO'), findsOneWidget);
      expect(find.text('NR'), findsOneWidget);
      expect(find.text('AR'), findsOneWidget);
      expect(find.text('Looper Level'), findsOneWidget);

      bleController.written.clear();
      await tester.tap(find.text('REC'));
      await _pumpForWrites(tester, bleController, 1);
      expect(bleController.written, [cc(modeCc, 0x04)]);

      bleController.written.clear();
      await tester.tap(find.text('AR'));
      await _pumpForWrites(tester, bleController, 1);
      expect(bleController.written, [cc(modeCc, 0x01)]);
    });

    testWidgets(
        'switching MKII models rebinds the controller and resets local state',
        (tester) async {
      final mk20 = control.getDeviceFromId('mighty_20_mk2')! as NuxMighty20Mk2;
      final mk60 = control.getDeviceFromId('mighty_60_mk2')! as NuxMighty20Mk2;
      final oldEvents = <LooperData>[];
      final newEvents = <LooperData>[];
      final oldSubscription = mk20.mk2Looper.stateStream.listen(oldEvents.add);
      final newSubscription = mk60.mk2Looper.stateStream.listen(newEvents.add);
      addTearDown(() async {
        await oldSubscription.cancel();
        await newSubscription.cancel();
      });

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: MightyMk2LooperPage(),
        ),
      ));

      mk20.mk2Looper.setRecordMode(true);
      mk20.mk2Looper.setLevel(70);
      // Give the incoming model stale local state too; rebinding must reset it.
      mk60.mk2Looper.setRecordMode(true);
      mk60.mk2Looper.setLevel(90);
      await tester.pump();
      await _pumpForWrites(tester, bleController, 2);

      expect(oldEvents, isNotEmpty);
      expect(
          tester.widget<ToggleButtons>(find.byType(ToggleButtons)).isSelected,
          [false, true]);
      expect(tester.widget<ThickSlider>(find.byType(ThickSlider)).value, 70);

      oldEvents.clear();
      newEvents.clear();
      bleController.written.clear();
      control.deviceIndex = indexOfDevice('mighty_60_mk2');
      await tester.pump();

      expect(
          tester.widget<ToggleButtons>(find.byType(ToggleButtons)).isSelected,
          [true, false]);
      expect(tester.widget<ThickSlider>(find.byType(ThickSlider)).value, 50);

      // Feedback from the previously bound model must not update the page.
      mk20.mk2Looper.notifyListeners();
      await tester.pump();
      expect(oldEvents, hasLength(1));
      expect(
          tester.widget<ToggleButtons>(find.byType(ToggleButtons)).isSelected,
          [true, false]);
      expect(tester.widget<ThickSlider>(find.byType(ThickSlider)).value, 50);

      oldEvents.clear();
      newEvents.clear();
      bleController.written.clear();
      await tester.tap(find.text('AR'));
      await _pumpForWrites(tester, bleController, 1);
      await tester.pump();

      expect(bleController.written, [cc(modeCc, 0x01)]);
      expect(newEvents, hasLength(1));
      expect(oldEvents, isEmpty);
      expect(
          tester.widget<ToggleButtons>(find.byType(ToggleButtons)).isSelected,
          [false, true]);
    });
  });

  group('lifecycle', () {
    testWidgets('MainTabsState disposes its active TabController', (tester) async {
      final key = GlobalKey<MainTabsState>();
      await tester.pumpWidget(MaterialApp(home: MainTabs(key: key)));

      final controller = key.currentState!.controller;
      await tester.pumpWidget(const SizedBox.shrink());

      expect(() => controller.addListener(() {}), throwsAssertionError);
    });
  });
}
