// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)

import 'NuxMightyPlugPro.dart';
import 'communication/plugProCommunication.dart';
import '../../platform/simpleSharedPrefs.dart';
import 'device_data/drumstyles.dart';
import 'effects/plug_pro/EQ.dart';

import 'features/looper.dart';
import 'features/mk2Looper.dart';
import 'presets/Mighty20Mk2Preset.dart';

/// A Mighty 20 MKII patch: one physical preset and one Pro Scene inside it.
///
/// The amplifier exposes 21 patch slots, addressed over MIDI by a single
/// Program Change number: `preset * 3 + scene`.
class Mk2Patch {
  /// Number of Pro Scenes stored inside every physical preset.
  static const scenesPerPreset = 3;

  /// Zero based preset index (0-6).
  final int preset;

  /// Zero based scene index (0-2).
  final int scene;

  const Mk2Patch(this.preset, this.scene);

  /// Decodes a Program Change number into a patch.
  factory Mk2Patch.fromProgramNumber(int programNumber) {
    return Mk2Patch(
        programNumber ~/ scenesPerPreset, programNumber % scenesPerPreset);
  }

  /// Program Change number that recalls this patch.
  int get programNumber => preset * scenesPerPreset + scene;

  /// Recalling a physical preset always returns to Pro Scene 1.
  Mk2Patch withPreset(int newPreset) => Mk2Patch(newPreset, 0);

  /// Changing the scene keeps the physical preset selected.
  Mk2Patch withScene(int newScene) => Mk2Patch(preset, newScene);

  @override
  bool operator ==(Object other) =>
      other is Mk2Patch && other.preset == preset && other.scene == scene;

  @override
  int get hashCode => Object.hash(preset, scene);

  @override
  String toString() => 'Mk2Patch(preset: $preset, scene: $scene)';
}

/// Experimental alias for NUX Mighty 20 MKII (BLE name: NUX NGA-20).
///
/// The MKII is currently treated as a Mighty Plug Pro at the application level:
/// same communication implementation, preset model, effect definitions and UI.
/// The MKII family also adds the dedicated Looper page. Only the BLE identity
/// and display name differ. Hardware
/// limitations (if any) are to be discovered through testing on the device.
///
/// On top of the Plug Pro model, the MKII exposes 21 patches: 7 physical
/// presets, each with 3 Pro Scenes. A patch is recalled with a single MIDI
/// Program Change whose number is `preset * 3 + scene`.
class NuxMighty20Mk2 extends NuxMightyPlugPro implements Looper {
  /// Number of Pro Scenes stored inside every physical preset.
  static const proScenesPerPreset = Mk2Patch.scenesPerPreset;

  /// Shared preset identity for the whole Mighty MKII family. Keeping this
  /// stable makes saved presets interchangeable between all MKII models.
  static const String familyPresetClass = "mighty_20_mk2";

  Mk2Patch _patch = const Mk2Patch(0, 0);

  /// Factory hook so family subclasses can supply their own preset class.
  Mighty20Mk2Preset createPatchPreset(int channel, String channelName) {
    return Mighty20Mk2Preset(
        device: this, channel: channel, channelName: channelName);
  }

  late final Mk2Looper _mk2Looper = Mk2Looper(deviceControl);

  @override
  int get loopState => _mk2Looper.loopState;
  @override
  int get loopUndoState => _mk2Looper.loopUndoState;
  @override
  int get loopRecordMode => _mk2Looper.loopRecordMode;
  @override
  double get loopLevel => _mk2Looper.loopLevel;
  @override
  void looperRecordPlay() => _mk2Looper.looperRecordPlay();
  @override
  void looperStop() => _mk2Looper.looperStop();
  @override
  void looperClear() => _mk2Looper.looperClear();
  @override
  void looperUndoRedo() => _mk2Looper.looperUndoRedo();
  @override
  void looperLevel(int vol) => _mk2Looper.looperLevel(vol);
  @override
  void looperNrAr(bool auto) => _mk2Looper.looperNrAr(auto);
  @override
  void requestLooperSettings() => _mk2Looper.requestLooperSettings();
  @override
  Stream<LooperData> getLooperDataStream() => _mk2Looper.getLooperDataStream();

  NuxMighty20Mk2(super.devControl) {
    // MKII has 21 patch slots (7 presets * 3 Pro Scenes).
    presets.clear();
    channelNames.clear();
    for (int i = 0; i < channelsCount; i++) {
      channelNames.add("${i + 1}");
    }
    for (int i = 0; i < patchesCount; i++) {
      final patch = Mk2Patch.fromProgramNumber(i);
      presets.add(createPatchPreset(i, "${patch.preset + 1}"));
    }
    // The MKII Bluetooth EQ is a Volume/Bass/Mid/Treble tone stack. Its
    // kSYX_BTSET reply is always raw 15, so the values are restored locally.
    config.bluetoothEQ = EQFourBandBTMk2();
    _restoreBluetoothEQ();
    _restoreUsbAudio();
  }

  void _restoreBluetoothEQ() {
    final stored = SharedPrefs().getValue(SettingsKeys.mk2BluetoothEQ, null);
    if (stored is! List) return;
    final eq = config.bluetoothEQ;
    for (int i = 0; i < eq.parameters.length && i < stored.length; i++) {
      final raw = stored[i];
      if (raw is int && raw >= 0 && raw <= 100) {
        eq.parameters[i].midiValue = raw;
      }
    }
    // Newer saves append the AUX phase/mute flags. Old four-value saves leave
    // the defaults in place.
    if (stored.length > eq.parameters.length) {
      final invert = stored[eq.parameters.length];
      if (invert is int) config.bluetoothInvertChannel = invert > 0;
    }
    if (stored.length > eq.parameters.length + 1) {
      final mute = stored[eq.parameters.length + 1];
      if (mute is int) config.bluetoothEQMute = mute > 0;
    }
  }

  @override
  bool get supportsBTEQGroupSave => false;

  @override
  bool get supportsBTEQReadback => false;

  @override
  bool get supportsUSBSettingsReadback => false;

  void _restoreUsbAudio() {
    final stored = SharedPrefs().getValue(SettingsKeys.mk2UsbAudio, null);
    if (stored is! Map) return;
    if (stored['routingMode'] is int) {
      config.routingMode = stored['routingMode'] as int;
    }
    if (stored['recLevel'] is int) {
      config.recLevel = stored['recLevel'] as int;
    }
    if (stored['playbackLevel'] is int) {
      config.playbackLevel = stored['playbackLevel'] as int;
    }
    if (stored['usbDryWet'] is int) {
      config.usbDryWet = stored['usbDryWet'] as int;
    }
    if (stored['cabSim'] is bool) {
      config.mk2CabSim = stored['cabSim'] as bool;
    }
  }

  /// Global USB setting from SYSTEMSET payload byte 5 (1 = on, 0 = off).
  /// This is unrelated to the Plug Pro CAB effect block, which stays disabled
  /// on the MKII.
  @override
  void setUsbCabSim(bool enabled) {
    config.mk2CabSim = enabled;
    persistMK2UsbAudio();
    (communication as PlugProCommunication).setMK2CabSim(enabled);
    deviceControl.forceNotifyListeners();
  }

  @override
  String get productName => "NUX Mighty 20 MKII";
  @override
  String get productNameShort => "Mighty 20 MKII";
  @override
  String get productStringId => "mighty_20_mk2";
  @override
  String get presetClass => familyPresetClass;
  @override
  String get productIconLabel => "20 MKII";
  @override
  String get productNameForQR => "Mighty 20 MKII";
  @override
  List<String> get productBLENames => ["NUX NGA-20"];

  @override
  bool get cabinetSupport => false;

  @override
  bool get showMatchingCabinetsSetting => false;

  @override
  bool get showMicrophoneSettings => false;

  @override
  bool get showUsbCabSimSetting => true;

  @override
  bool get hackableIRs => false;

  @override
  bool get supportsIRNames => false;

  @override
  Map<String, Map<dynamic, dynamic>> getDrumStyles() =>
      DrumStyles.drumCategoriesPro;



  @override
  int get deviceQRId => 21;

  @override
  int get deviceQRVersion => 1;

  @override
  bool checkQRValid(int deviceId, int ver) {
    return deviceId == deviceQRId && ver == deviceQRVersion;
  }

  @override
  int get cabinetSlotIndex => 0;

  @override
  int get proScenesCount => proScenesPerPreset;

  @override
  int get patchesCount => channelsCount * proScenesPerPreset;

  @override
  int get selectedProScene => _patch.scene;

  /// MKII patch addressing: preset 0-6 and scene 0-2 are sent as a single
  /// Program Change number 0-20. This is also the index into [presets].
  @override
  int get selectedProgramNumber => _patch.programNumber;

  @override
  int get selectedNuxIndex => selectedProgramNumber;

  @override
  void setSelectedChannel(int chan,
      {required bool notifyBT,
      required bool sendFullPreset,
      required bool notifyUI}) {
    var patch = _patch;

    // The amplifier may report its current patch as a program number
    // (preset * 3 + scene) where a preset index is expected.
    if (chan >= channelsCount && chan < channelsCount * proScenesPerPreset) {
      patch = Mk2Patch.fromProgramNumber(chan);
    } else if (chan < channelsCount && chan != selectedChannelP) {
      // Recalling a physical preset always returns to Pro Scene 1.
      patch = patch.withPreset(chan);
    }

    _patch = patch;
    super.setSelectedChannel(patch.preset,
        notifyBT: notifyBT, sendFullPreset: sendFullPreset, notifyUI: notifyUI);
  }

  @override
  void setSelectedProScene(int scene,
      {bool notifyBT = true, bool notifyUI = true}) {
    if (scene < 0 || scene >= proScenesPerPreset) return;
    if (_patch.scene == scene) return;

    // Changing the Pro Scene keeps the selected physical preset.
    _patch = _patch.withScene(scene);
    deviceControl.clearPresetData();
    if (notifyBT) {
      deviceControl.changeDeviceChannel(selectedProgramNumber);
    }
    // Apply the cached Nux data for this patch slot (preset*3 + scene),
    // unless it was just replaced by a local file/QR load.
    if (!isPresetLocallyLoaded(selectedNuxIndex)) {
      getPreset(selectedNuxIndex).setupPresetFromNuxData();
    }
    if (deviceControl.isConnected) sendAmpLevel();
    if (notifyUI) deviceControl.forceNotifyListeners();
  }

  @override
  void handleProgramChange(int programNumber) {
    if (programNumber < 0 ||
        programNumber >= channelsCount * proScenesPerPreset) return;

    final patch = Mk2Patch.fromProgramNumber(programNumber);
    handleChannelChange(patch.preset);
    // handleChannelChange selects scene 1 when the physical preset changes;
    // restore the actual patch carried by the program change and load its data.
    _patch = patch;
    if (!isPresetLocallyLoaded(selectedNuxIndex)) {
      selectedPatch.setupPresetFromNuxData();
    }
    if (deviceControl.isConnected) sendAmpLevel();
    deviceControl.forceNotifyListeners();
  }

  @override
  Mighty20Mk2Preset getCustomPreset(int channel) =>
      createPatchPreset(channel, "");
}
