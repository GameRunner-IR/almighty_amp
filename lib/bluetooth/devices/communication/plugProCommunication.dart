import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../NuxDevice.dart';
import '../NuxFXID.dart';
import '../NuxMightySpace.dart';
import '../effects/plug_pro/Cabinet.dart';
import '../features/drumsTone.dart';
import '../features/tuner.dart';
import '../presets/PlugProPreset.dart';

import '../../../platform/simpleSharedPrefs.dart';
import '../NuxConstants.dart';
import '../NuxMightyPlugPro.dart';
import 'communication.dart';

class PlugProCommunication extends DeviceCommunication {
  PlugProCommunication(NuxDevice device, NuxDeviceConfiguration config)
      : super(device, config);

  StreamController<List<int>>? _bluetoothEQReceived;
  Stream<List<int>>? get bluetoothEQStream => _bluetoothEQReceived?.stream;

  /// True for Mighty MKII devices, whose USB settings are kept locally
  /// because its `SYSTEMSET` reply does not carry the live Plug Pro values.
  bool get _isMK2Usb =>
      device is NuxMightyPlugPro &&
      !(device as NuxMightyPlugPro).supportsUSBSettingsReadback;

  /// Last complete MKII SYSTEMSET reply, used as a template for writes.
  List<int>? _lastMK2SystemSet;

  /// A toggle request that arrived before the first SYSTEMSET reply.
  bool? _pendingMK2CabSim;

  /// Ask the MKII for a fresh copy of the global state that backs the USB
  /// Audio Settings page. Cab Sim lives in SYSTEMSET payload byte 5; the
  /// other USB values arrive through CC echoes instead.
  void requestMK2UsbSettingsReadback() {
    if (!device.deviceControl.isConnected || !_isMK2Usb) return;
    final systemSet = _requestSystemSettings();
    final currentState = _requestMicSettings();
    device.deviceControl.sendBLEData(systemSet);
    device.deviceControl.sendBLEData(currentState);
  }

  /// Set the MKII-only global Cab Sim flag. The hardware accepts a complete
  /// SYSTEMSET frame, so the last reply is reused as a template and only the
  /// Cab Sim byte is changed. This never touches the Plug Pro CAB effect block.
  void setMK2CabSim(bool enabled) {
    if (!_isMK2Usb || !device.deviceControl.isConnected) return;

    final template = _lastMK2SystemSet;
    if (template == null || template.length < 23) {
      // The USB page requests a readback on open. Keep the user's choice and
      // send it as soon as that reply supplies a valid template.
      _pendingMK2CabSim = enabled;
      requestMK2UsbSettingsReadback();
      return;
    }

    final data = buildMK2CabSimMessage(enabled, template);
    device.deviceControl.sendBLEData(data);
  }

  /// Build the SET frame from a captured SYSTEMSET reply. The reply is
  /// [direction, fields..., checksum, 0xF7]; only reply field 4 (payload index
  /// 5) changes. Exposed so the byte layout can be locked down by tests.
  List<int> buildMK2CabSimMessage(bool enabled, List<int> template) {
    final fields = List<int>.from(template.sublist(1, template.length - 2));
    fields[4] = enabled ? 1 : 0;
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SYSTEMSET, SyxDir.kSYXDIR_SET, fields);
  }

  StreamController<List<int>>? _speakerEQReceived;
  Stream<List<int>>? get speakerEQStream => _speakerEQReceived?.stream;

  @override
  get connectionSteps => 6;

  @protected
  int readyPresetsCount = 0;
  @protected
  int readyIRsCount = 0;

  //use this, because when the app sends the order, the amp answers sends it back,
  //however, it must be ignored in this case, but not in other cases.
  //This DateTime is used for that
  DateTime _lastEffectReorder = DateTime.now();

  @override
  NuxPlugProConfiguration get config => super.config as NuxPlugProConfiguration;

  static const int customIRStart = 34;
  static const int customIRsCount = 20;
  static const int irLength = customIRStart + customIRsCount;

  @override
  List<int> createFirmwareMessage() {
    List<int> msg = [];

    //create header
    msg.addAll([
      0x80,
      0x80,
      MidiMessageValues.sysExStart,
      0x43,
      0x58,
      SysexPrivacy.kSYSEX_PUBLIC.toInt(),
      0x80,
      MidiMessageValues.sysExEnd
    ]);

    return msg;
  }

  @override
  void performNextConnectionStep() {
    switch (currentConnectionStep) {
      case 0: //presets
        readyPresetsCount = 0;
        readyIRsCount = 0;
        device.deviceControl.sendBLEData(requestPresetByIndex(0));
        break;
      case 1:
        device.deviceControl.sendBLEData(requestCurrentChannel());
        break;
      case 2:
        if (!device.supportsIRNames) {
          debugPrint("IR names connection step skipped (unsupported device)");
          connectionStepReady();
        } else {
          device.deviceControl.sendBLEData(requestIRName(customIRStart));
        }
        break;
      case 3:
        device.deviceControl.sendBLEData(_requestSystemSettings());
        break;
      case 4:
        device.deviceControl.sendBLEData(_requestDrumData());
        break;
      case 5:
        device.deviceControl.sendBLEData(_requestMicSettings());
        break;
    }
  }

  @override
  void saveCurrentPreset(int index) {
    // For devices with scenes, save to the selected patch slot (program number)
    // rather than the physical preset number.
    final patchIndex = device.selectedNuxIndex;
    var data = createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SPEC_CMD,
        SyxDir.kSYXDIR_SET,
        [SysCtrlState.syscmd_save, patchIndex]);

    device.deviceControl.sendBLEData(data);
  }

  @override
  List<int> requestPresetByIndex(int index) {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_PRESET, SyxDir.kSYXDIR_REQ, [index]);
  }

  @protected
  List<int> requestCurrentChannel() {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_CURPRESET, SyxDir.kSYXDIR_REQ, []);
  }

  List<int> _requestSystemSettings() {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SYSTEMSET, SyxDir.kSYXDIR_REQ, []);
  }

  @protected
  List<int> requestIRName(int index) {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_CRCNAME, SyxDir.kSYXDIR_REQ, [index]);
  }

  List<int> _requestEffectsOrder() {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_MODULELINK, SyxDir.kSYXDIR_REQ, []);
  }

  List<int> _requestDrumData() {
    return createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE, SyxMsg.kSYX_DRUM, SyxDir.kSYXDIR_REQ, []);
  }

  List<int> _requestMicSettings() {
    return createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_CURSTATE, SyxDir.kSYXDIR_REQ, []);
  }

  void requestBTEQData(int index) {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_BTSET, SyxDir.kSYXDIR_REQ, [index]);
    // Retire any previous controller and create the new one before sending,
    // so a fast reply cannot be missed and a closed controller cannot leak.
    _bluetoothEQReceived?.close();
    _bluetoothEQReceived = StreamController<List<int>>();
    device.deviceControl.sendBLEData(data);
  }

  void requestSpeakerEQData(int index) {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SPKSET, SyxDir.kSYXDIR_GET, [index]);
    device.deviceControl.sendBLEData(data);
    _speakerEQReceived = StreamController<List<int>>();
  }

  @override
  void requestBatteryStatus() {
    if (!device.batterySupport) return;
    //TODO: Wrong!!!

    // var data = createSysExMessagePro(
    //     SysexPrivacy.kSYSEX_PRIVATE,
    //     SyxMsg.kSYX_SPEC_CMD,
    //     SyxDir.kSYXDIR_REQ,
    //     [SysCtrlState.syscmd_dsprun_battery]);

    var data = createSysExMessage(DeviceMessageID.devSysCtrlMsgID,
        [SysCtrlState.syscmd_dsprun_battery, 0, 0, 0, 0]);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void sendReset() {
    var data = createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SPEC_CMD,
        SyxDir.kSYXDIR_SET,
        [SysCtrlState.syscmd_resetall]);

    readyPresetsCount = 0;
    readyIRsCount = 0;
    device.deviceControl.sendBLEData(data);
  }

  void _sendSlotData(int slot, bool enabled, int effectIndex) {
    var preset = device.selectedPatch;
    var swIndex = preset
        .getEffectsForSlot(slot)[preset.getSelectedEffectForSlot(slot)]
        .midiCCEnableValue;
    preset.getSelectedEffectForSlot(slot);

    int midiVal = effectIndex | (enabled ? 0x00 : 0x40);

    var data = createCCMessage(swIndex, midiVal);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void sendSlotEnabledState(int slot) {
    if (!device.deviceControl.isConnected) return;
    var preset = device.selectedPatch;
    var fxid = preset.getFXIDFromSlot(slot);
    if (!device.cabinetSupport &&
        fxid.value == PresetDataIndexPlugPro.Head_iCAB) {
      return;
    }

    var effect =
        preset.getEffectsForSlot(slot)[preset.getSelectedEffectForSlot(slot)];
    var index = effect.nuxIndex;

    _sendSlotData(slot, preset.slotEnabled(slot), index);
  }

  @override
  void sendSlotEffect(int slot, int index) {
    if (!device.deviceControl.isConnected) return;
    var preset = device.selectedPatch;
    var fxid = preset.getFXIDFromSlot(slot);
    if (!device.cabinetSupport &&
        fxid.value == PresetDataIndexPlugPro.Head_iCAB) {
      return;
    }
    _sendSlotData(slot, preset.slotEnabled(slot), index);
  }

  @override
  void sendActiveChannels(List<bool> channels) {
    if (!device.deviceControl.isConnected) return;
    int channelsBitfield = 0;
    for (int i = 0; i < channels.length; i++) {
      channelsBitfield |= (channels[i] ? 1 : 0) << i;
    }

    var data = createCCMessage(MidiCCValuesPro.PRESETRANGE, channelsBitfield);
    device.deviceControl.sendBLEData(data);
  }

  /// Builds the effect-chain order payload.
  ///
  /// Mighty MKII devices have no CAB block. The official app uses id 0 (Wah) in
  /// that slot; sending the Plug Pro CAB id freezes the amp until it is
  /// power-cycled. Unknown ids are passed through so a QR-imported Wah slot is
  /// not silently dropped from the chain.
  List<int> buildSlotOrder() {
    var preset = device.selectedPatch;
    List<NuxFXID> order = (preset as PlugProPreset).processorAtSlot;

    var nuxOrder = [order.length];
    for (var i = 0; i < order.length; i++) {
      if (!device.cabinetSupport &&
          order[i].value == PresetDataIndexPlugPro.Head_iCAB) {
        nuxOrder.add(0);
        continue;
      }
      var p = device.getProcessorInfoByFXID(order[i]);
      if (p != null) {
        nuxOrder.add(p.nuxFXID.toInt());
      } else if (!device.cabinetSupport) {
        nuxOrder.add(order[i].value);
      }
    }
    return nuxOrder;
  }

  @override
  void sendSlotOrder() {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_MODULELINK, SyxDir.kSYXDIR_SET, buildSlotOrder());
    device.deviceControl.sendBLEData(data);
    _lastEffectReorder = DateTime.now();
  }

  void sendChannelVolume(int value) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.MASTER, value);
    device.deviceControl.sendBLEData(data);
  }

  @override
  List<int> setChannel(int channel) {
    return DeviceCommunication.createPCMessage(channel);
  }

  @override
  void sendDrumsEnabled(bool enabled) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.DRUMENABLE, enabled ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void sendDrumsStyle(int style) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.DRUMTYPE, style);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void sendDrumsLevel(double volume) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.DRUMLEVEL, volume.round());
    device.deviceControl.sendBLEData(data);
  }

  setDrumsTone(double value, DrumsToneControl control) {
    if (!device.deviceControl.isConnected) return;
    int cc = 0;
    switch (control) {
      case DrumsToneControl.bass:
        cc = MidiCCValuesPro.DRUM_BASS;
        break;
      case DrumsToneControl.middle:
        cc = MidiCCValuesPro.DRUM_MIDDLE;
        break;
      case DrumsToneControl.treble:
        cc = MidiCCValuesPro.DRUM_TREBLE;
        break;
    }
    var data = createCCMessage(cc, value.round());
    device.deviceControl.sendBLEData(data);
  }

  @override
  void sendDrumsTempo(double tempo) {
    if (!device.deviceControl.isConnected) return;

    //int tempoNux = (((tempo - 40) / 200) * 16384).floor();
    //these must be sent as 2 7bit values
    int tempoL = tempo.round() & 0x7f;
    int tempoH = (tempo.round() >> 7);

    var data = createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE, SyxMsg.kSYX_DRUM, SyxDir.kSYXDIR_SET, [
      config.drumsEnabled ? 1 : 0,
      config.selectedDrumStyle,
      config.drumsVolume.round(),
      config.drumsBass.round(),
      config.drumsMiddle.round(),
      config.drumsTreble.round(),
      tempoH,
      tempoL
    ]);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void setEcoMode(bool enable) {}

  //sets eq group
  @override
  void setBTEq(int eq) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.AUXEQENABLE, eq);
    device.deviceControl.sendBLEData(data);
  }

  void saveBTEQGroup(int group) {
    if (!device.deviceControl.isConnected) return;

    if (device is NuxMightyPlugPro &&
        !(device as NuxMightyPlugPro).supportsBTEQGroupSave) {
      // The MKII applies AUX EQ CCs immediately. Sending the Plug Pro save
      // SysEx to it resets every band to raw 15 (-10.5 dB), so re-send the
      // live values instead of issuing that command.
      for (final param in config.bluetoothEQ.parameters) {
        final ccData = createCCMessage(param.midiCC, param.midiValue);
        device.deviceControl.sendBLEData(ccData);
      }
      // The toggles live on the same AUX CC bus and are reset by the same
      // hardware operation, so re-send them as well.
      device.deviceControl.sendBLEData(createCCMessage(
          MidiCCValuesPro.AUX_PHASE, config.bluetoothInvertChannel ? 1 : 0));
      device.deviceControl.sendBLEData(createCCMessage(
          MidiCCValuesPro.AUX_MUTE, config.bluetoothEQMute ? 1 : 0));
      // No usable hardware read-back exists, so keep the saved values locally.
      (device as NuxMightyPlugPro).persistMK2BluetoothEQ();
      return;
    }

    var data = createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SPEC_CMD,
        SyxDir.kSYXDIR_SET,
        [SysCtrlState.speccmd_auxeqsave, group]);
    device.deviceControl.sendBLEData(data);
  }

  void setSpeakerEq(int eq) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.SPK_EQ_GROUP, eq);
    device.deviceControl.sendBLEData(data);
  }

  void saveSpeakerEQGroup(int group) {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(
        SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_SPEC_CMD,
        SyxDir.kSYXDIR_SET,
        [SysCtrlState.speccmd_speakereqsave, group]);

    device.deviceControl.sendBLEData(data);
  }

  void setBTInvert(bool invert) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.AUX_PHASE, invert ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  void setBTMute(bool mute) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.AUX_MUTE, mute ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  void setMicMute(bool mute) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.MICMUTE, mute ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  void setMicLevel(int level) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.MICVOLUME, level);
    device.deviceControl.sendBLEData(data);
  }

  void setMicNoiseGate(bool enable) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.NR_ENABLE, enable ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  void setMicNoiseGateSens(int level) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.NR_SENS, level);
    device.deviceControl.sendBLEData(data);
  }

  void setMicNoiseGateDecay(int level) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.NR_DECAY, level);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void setUsbAudioMode(int mode) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.USBROUNT_3, mode);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void setUsbInputVolume(int vol) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.USBROUNT_1, vol);
    device.deviceControl.sendBLEData(data);
  }

  @override
  void setUsbOutputVolume(int vol) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.USBROUNT_2, vol);
    device.deviceControl.sendBLEData(data);
  }

  void setUsbDryWet(int vol) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.USBROUNT_4, vol);
    device.deviceControl.sendBLEData(data);
  }

  void enableTuner(bool enable) {
    tunerSetSettings(tunerOn: enable);
  }

  void tunerSetSettings({bool tunerOn = true}) {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_TUNER_SETTINGS, SyxDir.kSYXDIR_SET, [
      tunerOn ? 1 : 0,
      config.tunerData.mode.mode,
      config.tunerData.referencePitch,
      config.tunerData.muted ? 1 : 0,
      0,
      0,
      0
    ]);

    device.deviceControl.sendBLEData(data);
  }

  void requestTunerSettings() {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_TUNER_SETTINGS, SyxDir.kSYXDIR_GET, [0, 0, 0, 0, 0, 0, 0]);

    device.deviceControl.sendBLEData(data);
  }

  void looperRecord() {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOPSTATE, 1);
    device.deviceControl.sendBLEData(data);
  }

  void looperStop() {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOPSTATE, 2);
    device.deviceControl.sendBLEData(data);
  }

  void looperClear() {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOPSTATE, 4);
    device.deviceControl.sendBLEData(data);
  }

  void looperUndoRedo() {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOPSTATE, 8);
    device.deviceControl.sendBLEData(data);
  }

  void looperVolume(int volume) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOPLEVEL, volume);
    device.deviceControl.sendBLEData(data);
  }

  void looperNrAr(bool auto) {
    if (!device.deviceControl.isConnected) return;
    var data = createCCMessage(MidiCCValuesPro.LOOP_ARNR, auto ? 1 : 0);
    device.deviceControl.sendBLEData(data);
  }

  void requestLooperSettings() {
    if (!device.deviceControl.isConnected) return;
    var data = createSysExMessagePro(SysexPrivacy.kSYSEX_PRIVATE,
        SyxMsg.kSYX_LOOP, SyxDir.kSYXDIR_GET, [0, 0, 0, 0, 0, 0, 0, 0]);

    device.deviceControl.sendBLEData(data);
  }

  @visibleForTesting
  static bool isPresetDataBoundary(List<int> data, int pos) {
    if (pos < 3 || pos + 1 >= data.length) return false;
    return data[pos - 3] == MidiMessageValues.sysExStart &&
        data[pos - 2] == 0x43 &&
        data[pos - 1] == 0x58 &&
        data[pos] == SysexPrivacy.kSYSEX_PRIVATE &&
        data[pos + 1] == SyxMsg.kSYX_PRESET;
  }

  List<List<int>> _splitPresetData(List<int> data) {
    List<List<int>> presetData = [];
    int start = 0;

    // Sometimes MPPro sends several preset data pieces in one payload.
    // Boundaries are identified by the full SysEx preset header, never by a
    // raw 0x70 byte alone, because 0x70 is a valid 7-bit SysEx payload byte.
    for (int i = 3; i < data.length - 1; i++) {
      if (!isPresetDataBoundary(data, i)) continue;
      if (i - 3 > start) {
        presetData.add(data.sublist(start, i - 3));
      }
      start = i + 1; // keep message from SyxMsg.kSYX_PRESET onward
      i += 1;
    }

    if (start < data.length) {
      presetData.add(data.sublist(start));
    }

    return presetData;
  }

  @visibleForTesting
  void handlePresetDataPieceForTest(List<int> data) => _handlePresetDataPiece(data);

  void _handlePresetDataPiece(List<int> data) {
    List<List<int>> presetData = _splitPresetData(data);

    for (List<int> piece in presetData) {
      var data = piece;
      // Remove trailing BLE-MIDI/SysEx transport bytes if present. Payload
      // bytes are 7-bit, so 0x80 is never part of a preset payload.
      while (data.isNotEmpty && data.last == 0x80) {
        data = data.sublist(0, data.length - 1);
      }
      if (data.isNotEmpty && data.last == MidiMessageValues.sysExEnd) {
        data = data.sublist(0, data.length - 1);
        while (data.isNotEmpty && data.last == 0x80) {
          data = data.sublist(0, data.length - 1);
        }
      }

      // [msg, dir, patch, pieceInfo, ...payload]
      if (data.length < 5) {
        debugPrint('Ignoring malformed preset piece: too short (${data.length})');
        continue;
      }

      if (data[0] != SyxMsg.kSYX_PRESET) {
        debugPrint(
            'Ignoring malformed preset piece: unexpected message ${data[0]}');
        continue;
      }

      var total = (data[3] & 0xf0) >> 4;
      var current = data[3] & 0x0f;

      if (total <= 0 || current >= total) {
        debugPrint(
            'Ignoring malformed preset piece: total=$total current=$current');
        continue;
      }

      final patchIndex = data[2];
      if (patchIndex < 0 || patchIndex >= device.patchesCount) continue;

      var preset = device.getPreset(patchIndex);
      final payload = data.sublist(4);
      if (payload.isEmpty) {
        debugPrint('Ignoring malformed preset piece: empty payload');
        continue;
      }

      if (current == 0) preset.resetNuxData();

      if (!preset.addNuxPayloadPiece(payload, current, total)) {
        debugPrint(
            'Ignoring malformed preset piece: could not store part $current/$total');
        continue;
      }

      if (preset.payloadPiecesReady()) {
        if (device.shouldApplyDevicePresetData(patchIndex)) {
          preset.setupPresetFromNuxData();
        } else {
          // Drop the stale device payload so later patch switches cannot
          // resurrect it over the locally imported QR settings.
          preset.resetNuxData();
        }
        if (!device.nuxPresetsReceived) {
          readyPresetsCount++;

          if (readyPresetsCount == device.patchesCount) {
            device.onPresetsReady();
            debugPrint("Presets connection step ready");
            connectionStepReady();
          } else {
            device.deviceControl
                .sendBLEData(requestPresetByIndex(patchIndex + 1));
          }
        }
      }
    }
  }

  void _handleIRName(List<int> data) {
    if (data.length > 8) {
      int index = data[1];
      bool hasIR = data[data.length - 3] != 0;
      int stringEnd = 0;

      //find name length
      for (int i = 8; i < data.length - 1; i++) {
        if (data[i] == 0 && data[i + 1] == 0) {
          stringEnd = i;
          break;
        }
      }
      if (stringEnd < 8) stringEnd = data.length - 3;

      if (hasIR) {
        List<int> encodedName = data.sublist(8, stringEnd);
        List<int> decodedName = [];
        for (int i = 0; i < encodedName.length; i++) {
          if (i % 3 == 0) {
            decodedName.add((encodedName[i] & 0x01) << 6);
          } else if (i % 3 == 1) {
            decodedName.last |= encodedName[i] >> 1;
          } else if (i % 3 == 2) {
            decodedName.add(encodedName[i]);
          }
        }
        var decoder = const AsciiDecoder();
        String name = decoder.convert(decodedName);
        debugPrint("IR $index, active: $hasIR, name: $name");

        for (var preset in device.presets) {
          if (preset.cabinetList == null) continue;
          if (index >= preset.cabinetList!.length) break;
          var cab = preset.cabinetList![index];
          if (cab is UserCab) {
            cab.setName(name);
          }
        }
      } else {
        debugPrint("IR $index, active: $hasIR}");
      }
    }
    readyIRsCount++;

    if (readyIRsCount == customIRsCount) {
      debugPrint("IR names connection step ready");
      connectionStepReady();
    } else {
      device.deviceControl
          .sendBLEData(requestIRName(customIRStart + readyIRsCount));
    }
  }

  bool _handleEffectsOrderData(List<int> data) {
    var dt = DateTime.now();
    if (dt.difference(_lastEffectReorder).inMilliseconds < 3000) {
      return true;
    }

    if (data[0] == SyxDir.kSYXDIR_REQ) {
      var len = data[1];
      var preset = device.selectedPatch;

      List<NuxFXID> order = (preset as PlugProPreset).processorAtSlot;
      order.clear();
      data.sublist(2, 2 + len).forEach((element) {
        order.add(NuxFXID.fromInt(element));
      });
      device.deviceControl.forceNotifyListeners();
      return true;
    }
    return false;
  }

  bool _handleFirmwareData(List<int> data) {
    //check for firmware message
    if (data[2] == MidiMessageValues.sysExStart &&
        data[3] == 67 &&
        data[5] == SysexPrivacy.kSYSEX_PUBLICREPLY.toInt()) {
      //the actual version starts at byte 9 and is 8 byte string
      //containing the date of the build
      //for now it's not needed
      device.setFirmwareVersion(0);

      //get FW version date of MPPro
      var versionArray = data.sublist(6, 14);
      String asciiString = String.fromCharCodes(versionArray);
      (device as NuxMightyPlugPro).setVersionDate(asciiString);

      //save device version since we know it already
      SharedPrefs().setValue(SettingsKeys.deviceVersion, device.productVersion);

      device.deviceControl.onFirmwareVersionReady();
      return true;
    }
    return false;
  }

  bool _handleDrumCCData(int control, int value) {
    bool consumed = false;
    switch (control) {
      case MidiCCValuesPro.DRUMENABLE:
        config.drumsEnabled = value != 0;
        consumed = true;
        break;
      case MidiCCValuesPro.DRUMLEVEL:
        config.drumsVolume = value.toDouble();
        consumed = true;
        break;
      case MidiCCValuesPro.DRUMTYPE:
        config.selectedDrumStyle = value;
        consumed = true;
        break;
      case MidiCCValuesPro.DRUM_BASS:
        config.drumsBass = value.toDouble();
        consumed = true;
        break;
      case MidiCCValuesPro.DRUM_MIDDLE:
        config.drumsMiddle = value.toDouble();
        consumed = true;
        break;
      case MidiCCValuesPro.DRUM_TREBLE:
        config.drumsTreble = value.toDouble();
        consumed = true;
        break;
    }
    if (consumed) {
      device.deviceControl.forceNotifyListeners();
      return true;
    }
    return false;
  }

  void _handleActiveChannelsData(int bitfield) {
    for (int i = 0; i < config.activeChannels.length; i++) {
      config.activeChannels[i] = ((bitfield >> i) & 1) != 0;
    }
    device.deviceControl.forceNotifyListeners();
  }

  void _handleVolumeData(int vol) {
    (device.selectedPatch as PlugProPreset).setVolumeRaw(vol);
    device.deviceControl.forceNotifyListeners();
  }

  void _handleLooperState(int state) {
    config.looperData.loopState = state & 0x0f;
    config.looperData.loopUndoState = (state >> 4) & 0x03;
    config.looperData.loopHasAudio = (state >> 6) & 0x01 != 0;
  }

  void _handleLooperCC(int ccNumber, int value) {
    // Only Mighty Space has established feedback for these messages. Mighty
    // MKII devices use their own local Looper state, so incoming CC echoes
    // must not be interpreted here.
    if (device is! NuxMightySpace) return;
    switch (ccNumber) {
      case MidiCCValuesPro.LOOPLEVEL:
        config.looperData.loopLevel = value.toDouble();
        break;
      case MidiCCValuesPro.LOOPSTATE:
        _handleLooperState(value);
        break;
      case MidiCCValuesPro.LOOP_ARNR:
        config.looperData.loopRecordMode = value;
        break;
    }
    (device as NuxMightySpace).notifyLooperListeners();
  }

  void _handleLooperSysEx(List<int> data) {
    // Mighty MKII Looper feedback is not interpreted; see _handleLooperCC.
    if (device is! NuxMightySpace || data[0] != 2) return;
    config.looperData.loopLevel = data[1].toDouble();
    _handleLooperState(data[2]);
    config.looperData.loopRecordMode = data[3];
    (device as NuxMightySpace).notifyLooperListeners();
  }

  void _handleTuner(int ccNumber, int value) {
    var tuner = device as Tuner;

    // Accept both Plug Pro and Lite MK2 tuner CC sets: some devices (e.g. MKII)
    // report using the Lite MK2 numbers while inheriting Plug Pro defaults.
    if (ccNumber == tuner.tunerStateCC ||
        ccNumber == MidiCCValuesPro.TUNER_State ||
        ccNumber == MidiCCValuesPro.TunerLiteMK2_State) {
      config.tunerData.enabled = value == 1;
    } else if (ccNumber == tuner.tunerNoteCC ||
        ccNumber == MidiCCValuesPro.TUNER_Note ||
        ccNumber == MidiCCValuesPro.TunerLiteMK2_Note) {
      config.tunerData.note = value;
    } else if (ccNumber == tuner.tunerPitchCC ||
        ccNumber == MidiCCValuesPro.TUNER_Cent ||
        ccNumber == MidiCCValuesPro.TunerLiteMK2_Cent) {
      config.tunerData.cents = value;
    } else if (ccNumber == tuner.tunerStringCC ||
        ccNumber == MidiCCValuesPro.TUNER_Number ||
        ccNumber == MidiCCValuesPro.TunerLiteMK2_Number) {
      config.tunerData.stringNumber = value;
    }
    tuner.notifyTunerListeners();
  }

  void _handleTunerSysEx(List<int> data) {
    if (data[0] != 2) return;
    config.tunerData.mode = TunerMode.getByMode(data[2]) ?? TunerMode.chromatic;
    config.tunerData.referencePitch = data[3];
    config.tunerData.muted = data[4] == 1;
    (device as Tuner).notifyTunerListeners();
  }

  //Info: in plugProDataObject.js in the beginning there are few const enums
  // O, G, z, etc... they are the indexes of some SysEx data
  //just reduce with 1
  /*
  const G = {
  micmute: 0,
  outmodeeq1: 1,
  outmodeeq2: 2,
  outmodeeq3: 3,
  display1: 4,
  display2: 5,
  display3: 6,
  expset1: 7,
  expset2: 8,
  expset3: 9,
  expset4: 10,
  preeq1: 11,
  preeq2: 12,
  preeq3: 13,
  preeq4: 14,
  usbrount1: 15,
  usbrount2: 16,
  usbrount3: 17,
  usbrount4: 18,
  presetrange: 19,
  micvolume: 20,
  midi_chan: 21,
  length: 22,
};
*/
  void _handleSystemSettings(List<int> data) {
    // A SET can be answered with a short ACK. It is not a full SYSTEMSET
    // payload, so none of the indexed fields below are available.
    if (data.length < 22) {
      return;
    }
    if (_isMK2Usb) {
      // Unlike the other USB values, byte 5 is a real MKII Cab Sim readback
      // (1 = on, 0 = off). Keep the full reply as a template for writes.
      _lastMK2SystemSet = List<int>.from(data);
      if (data.length > 5) {
        final readback = data[5] > 0;
        if (config.mk2CabSim != readback) {
          config.mk2CabSim = readback;
          (device as NuxMightyPlugPro).persistMK2UsbAudio();
          device.deviceControl.forceNotifyListeners();
        }
      }
      final pending = _pendingMK2CabSim;
      if (pending != null) {
        _pendingMK2CabSim = null;
        setMK2CabSim(pending);
      }
    }
    config.micMute = data[1] > 0;
    // MKII SYSTEMSET does not carry the live USB values. Keep the locally
    // restored / CC-echoed values instead of overwriting them.
    if (device is! NuxMightyPlugPro ||
        (device as NuxMightyPlugPro).supportsUSBSettingsReadback) {
      config.routingMode = data[18];
      config.recLevel = data[16];
      config.playbackLevel = data[17];
      config.usbDryWet = data[19];
    }
    config.micVolume = data[21];
    for (int i = 0; i < config.activeChannels.length; i++) {
      config.activeChannels[i] = ((data[20] >> i) & 1) != 0;
    }
  }

/*
const z = {
  drum_command: 0,
  drumtype: 1,
  drum_vol: 2,
  drumeqL: 3,
  drumeqM: 4,
  drumeqH: 5,
  tmpoH: 6,
  tmpoL: 7,
  length: 8,
};
*/
  void _handleDrumData(List<int> data) {
    if (data[0] == SyxDir.kSYXDIR_REQ && data.length >= 9) {
      config.drumsEnabled = data[1] != 0;
      config.selectedDrumStyle = data[2];
      config.drumsVolume = data[3].toDouble();
      config.drumsBass = data[4].toDouble();
      config.drumsMiddle = data[5].toDouble();
      config.drumsTreble = data[6].toDouble();

      config.drumsTempo = (data[8] + (data[7] << 7)).toDouble();
      if (!isConnectionReady()) {
        debugPrint("Drums connection step ready");
        connectionStepReady();
      } else {
        device.deviceControl.forceNotifyListeners();
      }
    }
  }

  void _handleMicSettings(List<int> data) {
    // A short ACK does not carry the mic/Speaker EQ fields below.
    if (data.length < 6) return;
    if (data[0] == SyxDir.kSYXDIR_REQ) {
      config.bluetoothGroup = data[2];
      config.micNoiseGate = data[3] > 0;
      config.micNGSensitivity = data[4];
      config.micNGDecay = data[5];

      if (config is NuxMightySpaceConfiguration) {
        (config as NuxMightySpaceConfiguration).speakerEQGroup = data[6];
      }

      debugPrint("Mic step ready");
      connectionStepReady();
    }
  }

  /// MKII USB audio values arrive as CC echoes, like the effect editor knobs.
  bool _handleUsbAudioCCData(int cc, int value) {
    if (device is! NuxMightyPlugPro) return false;
    if ((device as NuxMightyPlugPro).supportsUSBSettingsReadback) return false;

    switch (cc) {
      case MidiCCValuesPro.USBROUNT_1:
        config.recLevel = value;
        break;
      case MidiCCValuesPro.USBROUNT_2:
        config.playbackLevel = value;
        break;
      case MidiCCValuesPro.USBROUNT_3:
        config.routingMode = value;
        break;
      case MidiCCValuesPro.USBROUNT_4:
        config.usbDryWet = value;
        break;
      default:
        return false;
    }
    (device as NuxMightyPlugPro).persistMK2UsbAudio();
    device.deviceControl.forceNotifyListeners();
    return true;
  }

  /// MKII AUX EQ values arrive as CC echoes (the same path the effect editor
  /// uses for hardware knobs), since its kSYX_BTSET reply is only raw `15`.
  /// The phase and mute toggles use the same bus, so they follow the same path.
  bool _handleBTEQCCData(int cc, int value) {
    if (device is! NuxMightyPlugPro) return false;
    final mk2 = device as NuxMightyPlugPro;
    if (mk2.supportsBTEQReadback) return false;

    if (cc == MidiCCValuesPro.AUX_PHASE) {
      mk2.config.bluetoothInvertChannel = value > 0;
    } else if (cc == MidiCCValuesPro.AUX_MUTE) {
      mk2.config.bluetoothEQMute = value > 0;
    } else {
      final eq = config.bluetoothEQ;
      int? changedIndex;
      for (int i = 0; i < eq.parameters.length; i++) {
        if (eq.parameters[i].midiCC == cc) {
          changedIndex = i;
          break;
        }
      }
      if (changedIndex == null) return false;
      eq.parameters[changedIndex].midiValue = value;
    }

    mk2.persistMK2BluetoothEQ();
    device.deviceControl.forceNotifyListeners();
    return true;
  }

  void _handleBTEqData(List<int> data) {
    if (data.isEmpty) return;
    // Reply direction can be REQ (Plug Pro) or GET (MKII) depending on the
    // request we sent, so accept both.
    if (data[0] == SyxDir.kSYXDIR_REQ || data[0] == SyxDir.kSYXDIR_GET) {
      final payload = data.length > 2 ? data.sublist(2) : <int>[];
      _bluetoothEQReceived?.add(payload);
      _bluetoothEQReceived?.close();
      // Null it so a later unsolicited BTSET message cannot add to a closed
      // controller (mirrors _handleSpeakerEqData).
      _bluetoothEQReceived = null;
    }
  }

  void _handleSpeakerEqData(List<int> data) {
    if (data.isEmpty) return;
    if (data[0] == SyxDir.kSYXDIR_REQ) {
      _speakerEQReceived?.add(data.sublist(2));
      _speakerEQReceived?.close();
      _speakerEQReceived = null;
    }
  }

//Some discovered stuff
//kSYX_SYSTEMSET - for ACTIVE channels, mic stuff and USB stuff

  @override
  void onDataReceive(List<int> data) {
    if (data.length > 2) {
      switch (data[2]) {
        case MidiMessageValues.controlChange:
          switch (data[3]) {
            case MidiCCValuesPro.PRESETRANGE:
              _handleActiveChannelsData(data[4]);
              return;
            case MidiCCValuesPro.MASTER:
              _handleVolumeData(data[4]);
              break;
            case MidiCCValuesPro.TUNER_State:
            case MidiCCValuesPro.TUNER_Note:
            case MidiCCValuesPro.TUNER_Number:
            case MidiCCValuesPro.TUNER_Cent:
            case MidiCCValuesPro.TunerLiteMK2_Cent:
            case MidiCCValuesPro.TunerLiteMK2_Note:
            case MidiCCValuesPro.TunerLiteMK2_Number:
            case MidiCCValuesPro.TunerLiteMK2_State:
              _handleTuner(data[3], data[4]);
              break;
            case MidiCCValuesPro.LOOPLEVEL:
            case MidiCCValuesPro.LOOPSTATE:
            case MidiCCValuesPro.LOOP_ARNR:
              _handleLooperCC(data[3], data[4]);
              break;
            case MidiCCValuesPro.AUX_BAND_1:
            case MidiCCValuesPro.AUX_BAND_2:
            case MidiCCValuesPro.AUX_BAND_3:
            case MidiCCValuesPro.AUX_BAND_4:
            case MidiCCValuesPro.AUX_PHASE:
            case MidiCCValuesPro.AUX_MUTE:
              if (_handleBTEQCCData(data[3], data[4])) return;
              break;
            case MidiCCValuesPro.USBROUNT_1:
            case MidiCCValuesPro.USBROUNT_2:
            case MidiCCValuesPro.USBROUNT_3:
            case MidiCCValuesPro.USBROUNT_4:
              if (_handleUsbAudioCCData(data[3], data[4])) return;
          }
          bool consumed = false;
          consumed = _handleDrumCCData(data[3], data[4]);
          if (consumed) return;
          break;
        case MidiMessageValues.sysExStart:
          switch (data[5]) {
            case SysexPrivacy.kSYSEX_PUBLICREPLY:
              if (_handleFirmwareData(data)) return;
              break;
            case SysexPrivacy.kSYSEX_PRIVATE:
              switch (data[6]) {
                case SyxMsg.kSYX_PRESET:
                  _handlePresetDataPiece(data.sublist(6));
                  return;
                case SyxMsg.kSYX_CRCNAME:
                  _handleIRName(data.sublist(7));
                  return;
                case SyxMsg.kSYX_SYSTEMSET:
                  _handleSystemSettings(data.sublist(7));
                  connectionStepReady();
                  return;
                case SyxMsg.kSYX_CURPRESET:

                  //current preset is sent 3 times, check it's the 3rd time
                  //to proceed with connection
                  if (data[9] == 0x32) {
                    device.setSelectedChannel(data[8],
                        notifyBT: false, notifyUI: true, sendFullPreset: false);
                    debugPrint("Current preset connection step ready");
                    connectionStepReady();
                  }
                  return;
                case SyxMsg.kSYX_MODULELINK:
                  if (_handleEffectsOrderData(data.sublist(7))) return;
                  break;
                case SyxMsg.kSYX_DRUM:
                  _handleDrumData(data.sublist(7));
                  return;
                case SyxMsg.kSYX_CURSTATE:
                  _handleMicSettings(data.sublist(7));
                  return;
                case SyxMsg.kSYX_BTSET:
                  _handleBTEqData(data.sublist(7));
                  return;
                case SyxMsg.kSYX_SPKSET:
                  _handleSpeakerEqData(data.sublist(7));
                  return;
                case SyxMsg.kSYX_TUNER_SETTINGS:
                  _handleTunerSysEx(data.sublist(7));
                  return;
                case SyxMsg.kSYX_LOOP:
                  _handleLooperSysEx(data.sublist(7));
                  return;
                case SyxMsg.kSYX_SENDCMD:
                  if (data[7] == SyxDir.kSYXDIR_REQ) {
                    switch (data[8]) {
                      case SyxMsg.kSYX_MODULELINK:
                        device.deviceControl
                            .sendBLEData(_requestEffectsOrder());
                        break;
                      case SyxMsg.kSYX_DRUM:
                        //request drums data
                        device.deviceControl.sendBLEData(_requestDrumData());
                        break;
                      case SyxMsg.kSYX_SYSTEMSET:
                        // The MKII asks connected controllers to re-read the
                        // global state after a USB settings change (Cab Sim).
                        if (_isMK2Usb) {
                          device.deviceControl
                              .sendBLEData(_requestSystemSettings());
                        }
                        break;
                      case SyxMsg.kSYX_CURSTATE:
                        if (_isMK2Usb) {
                          device.deviceControl
                              .sendBLEData(_requestMicSettings());
                        }
                        break;
                    }
                  }
                  return;
              }
              break;
          }
          break;
      }
      device.onDataReceived(data.sublist(2));
    }
  }

  @override
  void onDisconnect() {
    super.onDisconnect();
    readyPresetsCount = 0;
    readyIRsCount = 0;
  }
}
