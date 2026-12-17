// A preset loaded from a file or QR code must not be replaced by stale
// cached device data when the amp echoes the Program Change we just sent.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/bluetooth/NuxDeviceControl.dart';
import 'package:almighty_amp/bluetooth/devices/NuxMighty20Mk2.dart';
import 'package:almighty_amp/platform/presetsStorage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final prefsDir = Directory.systemTemp.createTempSync('preset_load_guard_');
    const MethodChannel('plugins.flutter.io/path_provider')
        .setMockMethodCallHandler((call) async {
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
  });

  test('local load guard blocks the first stale device payload only', () {
    final device = NuxMighty20Mk2(NuxDeviceControl.instance());

    device.markPresetLocallyLoaded(19);
    expect(device.isPresetLocallyLoaded(19), isTrue);
    expect(device.shouldApplyDevicePresetData(19), isFalse);
    expect(device.shouldApplyDevicePresetData(19), isTrue);
  });

  test('presetFromJson marks the selected patch as locally loaded', () {
    final preset = <String, dynamic>{
      'channel': 19,
      'product_id': 'mighty_20_mk2',
      'version': 0,
      'name': 'Load guard preset',
      'uuid': 'load-guard-uuid',
      'category': 'Test',
      'delay': {
        'fx_type': 2,
        'enabled': true,
        'level': 21.0,
        'time': 33.0,
        'feedback': 49.0,
      },
      'reverb': {
        'fx_type': 3,
        'enabled': true,
        'level': 28.0,
        'decay': 38.0,
      },
    };

    PresetsStorage().presetsData.add({
      'name': 'Test',
      'uuid': 'load-guard-category',
      'presets': [preset],
    });

    final device = NuxMighty20Mk2(NuxDeviceControl.instance());
    device.presetFromJson(preset, null);

    expect(device.selectedNuxIndex, 19);
    expect(device.isPresetLocallyLoaded(19), isTrue);
    expect(device.shouldApplyDevicePresetData(19), isFalse);

    var loadedLevel = 0.0;
    for (int slot = 0; slot < device.effectsChainLength; slot++) {
      final patch = device.selectedPatch;
      final effect = patch.getEffectsForSlot(slot)[patch.getSelectedEffectForSlot(slot)];
      if (effect.name == 'Digital Delay') {
        loadedLevel = effect.parameters
            .firstWhere((p) => p.handle == 'level')
            .value;
      }
    }
    expect(loadedLevel, closeTo(21.0, 0.001));
  });

  test('stale amp CCs after a local load do not replace loaded values', () {
    final preset = <String, dynamic>{
      'channel': 19,
      'product_id': 'mighty_20_mk2',
      'version': 0,
      'name': 'CC guard preset',
      'uuid': 'cc-guard-uuid',
      'category': 'Test',
      'delay': {
        'fx_type': 2,
        'enabled': true,
        'level': 21.0,
        'time': 33.0,
        'feedback': 49.0,
      },
      'reverb': {
        'fx_type': 3,
        'enabled': true,
        'level': 28.0,
        'decay': 38.0,
      },
    };

    PresetsStorage().presetsData.add({
      'name': 'Test',
      'uuid': 'cc-guard-category',
      'presets': [preset],
    });

    final device = NuxMighty20Mk2(NuxDeviceControl.instance());
    device.presetFromJson(preset, null);

    // These are the stale values the amp reports for the recalled channel.
    device.onDataReceived([0xb0, 55, 68]); // Digital Delay level
    device.onDataReceived([0xb0, 54, 36]); // Digital Delay feedback

    var level = 0.0;
    var feedback = 0.0;
    for (int slot = 0; slot < device.effectsChainLength; slot++) {
      final patch = device.selectedPatch;
      final effect =
          patch.getEffectsForSlot(slot)[patch.getSelectedEffectForSlot(slot)];
      if (effect.name == 'Digital Delay') {
        level = effect.parameters
            .firstWhere((p) => p.handle == 'level')
            .value;
        feedback = effect.parameters
            .firstWhere((p) => p.handle == 'feedback')
            .value;
      }
    }

    expect(level, closeTo(21.0, 0.001));
    expect(feedback, closeTo(49.0, 0.001));
  });

  test('reloading a preset after another scene restores its effect values', () {
    final first = <String, dynamic>{
      'channel': 19,
      'product_id': 'mighty_20_mk2',
      'version': 0,
      'name': 'First preset',
      'uuid': 'reload-first-uuid',
      'category': 'Reload',
      'delay': {
        'fx_type': 2,
        'enabled': true,
        'level': 21.0,
        'time': 33.0,
        'feedback': 49.0,
      },
      'reverb': {
        'fx_type': 3,
        'enabled': true,
        'level': 28.0,
        'decay': 38.0,
      },
    };
    final second = <String, dynamic>{
      'channel': 20,
      'product_id': 'mighty_20_mk2',
      'version': 0,
      'name': 'Second preset',
      'uuid': 'reload-second-uuid',
      'category': 'Reload',
      'delay': {
        'fx_type': 3,
        'enabled': true,
        'level': 68.0,
        'time': 49.0,
        'repeat': 48.0,
        'mod': 68.0,
      },
      'reverb': {
        'fx_type': 2,
        'enabled': true,
        'level': 70.0,
        'decay': 60.0,
        'predelay': 50.0,
        'liveliness': 50.0,
      },
    };

    PresetsStorage().presetsData.add({
      'name': 'Reload',
      'uuid': 'reload-category',
      'presets': [first, second],
    });

    final device = NuxMighty20Mk2(NuxDeviceControl.instance());
    device.presetFromJson(first, null);
    device.presetFromJson(second, null);
    device.presetFromJson(first, null);

    expect(device.selectedNuxIndex, 19);
    final patch = device.selectedPatch;
    final delay = patch.getEffectsForSlot(0)[patch.getSelectedEffectForSlot(0)];
    final reverb = patch.getEffectsForSlot(1)[patch.getSelectedEffectForSlot(1)];

    expect(delay.name, 'Digital Delay');
    expect(delay.parameters.firstWhere((p) => p.handle == 'level').value,
        closeTo(21.0, 0.001));
    expect(delay.parameters.firstWhere((p) => p.handle == 'feedback').value,
        closeTo(49.0, 0.001));
    expect(reverb.name, 'Plate');
    expect(reverb.parameters.firstWhere((p) => p.handle == 'level').value,
        closeTo(28.0, 0.001));
    expect(reverb.parameters.firstWhere((p) => p.handle == 'decay').value,
        closeTo(38.0, 0.001));
  });
}
