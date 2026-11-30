// Verifies the shared Mighty MKII family behaviour after adding the
// Mighty 40 MKII and Mighty 60 MKII thin device/preset subclasses.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_utils/qr_utils.dart';

import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/devices/NuxFXID.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty20Mk2.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty40Mk2.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty60Mk2.dart';
import 'package:almighty_amp/bluetooth/devices/presets/Mighty20Mk2Preset.dart';
import 'package:almighty_amp/bluetooth/devices/presets/Mighty40Mk2Preset.dart';
import 'package:almighty_amp/bluetooth/devices/presets/Mighty60Mk2Preset.dart';

const officialMk2Qr =
    'nux://MightyAmp:FQEAQUFBQUFBQQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAyMjIyMjIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMgBkAAAAAAAAAAAAAAAAAAAAAAUBAgMEBgcIAAAAAAAAAAAAAAAAAAAAAA==';

List<int> _qrBytes(String qr) =>
    base64Decode(qr.substring(QrUtils.nuxQRPrefix.length));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final prefsDir = Directory.systemTemp.createTempSync('mk2_family_');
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
  });

  late NuxDeviceControl control;
  late NuxMighty20Mk2 mk20;
  late NuxMighty40Mk2 mk40;
  late NuxMighty60Mk2 mk60;

  setUp(() {
    control = NuxDeviceControl.instance();
    mk20 = control.getDeviceFromId('mighty_20_mk2') as NuxMighty20Mk2;
    mk40 = control.getDeviceFromId('mighty_40_mk2') as NuxMighty40Mk2;
    mk60 = control.getDeviceFromId('mighty_60_mk2') as NuxMighty60Mk2;
  });

  group('registration and identity', () {
    test('all three models are registered with distinct identities', () {
      final ids = control.deviceList.map((d) => d.productStringId).toList();
      expect(ids, contains('mighty_20_mk2'));
      expect(ids, contains('mighty_40_mk2'));
      expect(ids, contains('mighty_60_mk2'));

      expect(mk20.productName, 'NUX Mighty 20 MKII');
      expect(mk40.productName, 'NUX Mighty 40 MKII');
      expect(mk40.productNameShort, 'Mighty 40 MKII');
      expect(mk40.productStringId, 'mighty_40_mk2');
      expect(mk40.productIconLabel, '40 MKII');
      expect(mk40.productNameForQR, 'Mighty 40 MKII');
      expect(mk60.productName, 'NUX Mighty 60 MKII');
      expect(mk60.productNameShort, 'Mighty 60 MKII');
      expect(mk60.productStringId, 'mighty_60_mk2');
      expect(mk60.productIconLabel, '60 MKII');
      expect(mk60.productNameForQR, 'Mighty 60 MKII');

      expect(control.deviceNameList, contains('Mighty 40 MKII'));
      expect(control.deviceNameList, contains('Mighty 60 MKII'));
      expect(control.getDeviceNameFromId('mighty_40_mk2'), 'Mighty 40 MKII');
      expect(control.getDeviceNameFromId('mighty_60_mk2'), 'Mighty 60 MKII');

      // BLE names follow the existing NUX NGA-<model> family pattern and stay
      // distinct so discovery resolves to the correct device instance.
      expect(mk20.productBLENames, equals(['NUX NGA-20']));
      expect(mk40.productBLENames, equals(['NUX NGA-40']));
      expect(mk60.productBLENames, equals(['NUX NGA-60']));
      expect(control.deviceBLEName(),
          containsAll(['NUX NGA-20', 'NUX NGA-40', 'NUX NGA-60']));
      expect(control.deviceFromBLEId('NUX NGA-20'), same(mk20));
      expect(control.deviceFromBLEId('NUX NGA-40'), same(mk40));
      expect(control.deviceFromBLEId('NUX NGA-60'), same(mk60));
    });
  });

  group('inheritance and preset factories', () {
    test('new devices inherit MKII behaviour and create model presets', () {
      expect(mk40, isA<NuxMighty20Mk2>());
      expect(mk60, isA<NuxMighty20Mk2>());

      for (final device in <NuxMighty20Mk2>[mk20, mk40, mk60]) {
        expect(device.presets.length, 21);
        expect(device.presets.first, isA<Mighty20Mk2Preset>());
      }

      expect(mk40.presets, everyElement(isA<Mighty40Mk2Preset>()));
      expect(mk60.presets, everyElement(isA<Mighty60Mk2Preset>()));

      final custom40 = mk40.getCustomPreset(3);
      final custom60 = mk60.getCustomPreset(3);
      expect(custom40.device, same(mk40));
      expect(custom60.device, same(mk60));
      expect(custom40.visibleSlotIndices,
          isNot(contains(PlugProFXID.cab)));
      expect(custom60.visibleSlotIndices,
          isNot(contains(PlugProFXID.cab)));
    });
  });

  group('shared capabilities and patch addressing', () {
    test('all models share MKII capabilities and 7x3 patch addressing', () {
      for (final device in <NuxMighty20Mk2>[mk20, mk40, mk60]) {
        expect(device.presetClass, NuxMighty20Mk2.familyPresetClass);
        expect(device.proScenesCount, 3);
        expect(device.patchesCount, 21);
        expect(device.supportsIRNames, isFalse);
        expect(device.supportsBTEQGroupSave, isFalse);
        expect(device.supportsBTEQReadback, isFalse);
        expect(device.supportsUSBSettingsReadback, isFalse);
        expect(device.showUsbCabSimSetting, isTrue);
        expect(device.cabinetSupport, isFalse);
        expect(device.deviceQRId, 21);
        expect(device.deviceQRVersion, 1);

        device.setSelectedChannel(9,
            notifyBT: false, sendFullPreset: false, notifyUI: false);
        expect(device.selectedChannel, 3);
        expect(device.selectedNuxIndex, 9);
        expect(device.selectedProgramNumber, 9);

        device.setSelectedProScene(2, notifyBT: false, notifyUI: false);
        expect(device.selectedProScene, 2);
        expect(device.selectedNuxIndex, 11);
        expect(device.selectedProgramNumber, 11);
        expect(device.selectedPatch, same(device.presets[11]));
      }
    });
  });

  group('cross-model compatibility', () {
    test('saved presets are interchangeable between all three models', () {
      final devices = <NuxMighty20Mk2>[
        NuxMighty20Mk2(control),
        NuxMighty40Mk2(control),
        NuxMighty60Mk2(control),
      ];

      for (final source in devices) {
        final json = source.presetToJson();
        for (final target in devices) {
          expect(target.isPresetSupported(json), isTrue,
              reason: '${source.productStringId} -> ${target.productStringId}');
        }
      }

      expect(
          control.getDeviceFromPresetClass(NuxMighty20Mk2.familyPresetClass),
          isNotNull);
      expect(control.getDeviceFromPresetClass('mighty_40_mk2'), isNull);
      expect(control.getDeviceFromPresetClass('mighty_60_mk2'), isNull);
    });

    test('official MKII QR imports on new models and keeps family identity', () {
      for (final device in <NuxMighty20Mk2>[
        NuxMighty40Mk2(control),
        NuxMighty60Mk2(control),
      ]) {
        final report = device.presets.first.setupPresetFromQRDataReport(
          officialMk2Qr,
          sendToDevice: false,
        );
        expect(report.isOk, isTrue, reason: device.productStringId);

        final bytes = _qrBytes(device.channelToQR(device.selectedNuxIndex));
        expect(bytes[0], 21);
        expect(bytes[1], 1);
      }
    });
  });
}
