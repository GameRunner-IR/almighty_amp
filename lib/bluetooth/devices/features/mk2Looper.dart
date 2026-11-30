import 'dart:async';

import '../../NuxDeviceControl.dart';
import '../NuxDevice.dart';
import 'looper.dart';

/// Mighty MKII Looper controls.
///
/// The MKII uses a small set of CC commands instead of the Mighty Space
/// Looper SysEx protocol. Only these writes are known; messages reported by
/// the amplifier have no established Looper-state meaning, so this controller
/// keeps its own NR/AR and level values and does not interpret feedback.
class Mk2LooperController {
  /// `B0 51`: record-mode and record/clear commands.
  static const int modeCC = 0x51;

  /// `B0 6B`: stop/undo commands.
  static const int transportCC = 0x6b;

  /// `B0 50`: Looper level, encoded directly as decimal 0-100.
  static const int levelCC = 80;

  static const int autoRecordValue = 0x01;
  static const int normalRecordValue = 0x02;
  static const int recordValue = 0x04;
  static const int clearValue = 0x08;
  static const int stopValue = 0x01;
  static const int undoValue = 0x00;

  /// Matches the existing ThickSlider convention of skipping intermediate
  /// drag updates. The final drag position is always emitted by `onDragEnd`.
  static const int levelSkipEmitting = 3;

  final NuxDeviceControl deviceControl;

  final StreamController<LooperData> _stateController =
      StreamController<LooperData>.broadcast();

  int _recordMode = 0;
  int _level = 50;
  int? _lastSentLevel;

  Mk2LooperController(this.deviceControl);

  Stream<LooperData> get stateStream => _stateController.stream;

  int get recordMode => _recordMode;

  /// Integer Looper level in the range 0-100.
  int get level => _level;

  bool get isConnected => deviceControl.isConnected;

  void selectNormal() => _setRecordMode(0, normalRecordValue);

  void selectAuto() => _setRecordMode(1, autoRecordValue);

  void setRecordMode(bool auto) => auto ? selectAuto() : selectNormal();

  void record() => _send(modeCC, recordValue);

  void clear() => _send(modeCC, clearValue);

  void stop() => _send(transportCC, stopValue);

  void undo() => _send(transportCC, undoValue);

  /// Updates the local level and sends CC #80 when the integer value changed.
  ///
  /// Repeating the same value must not put another command on the BLE queue.
  void setLevel(int value) {
    final newLevel = value.clamp(0, 100);
    if (newLevel == _lastSentLevel && isConnected) {
      _level = newLevel;
      return;
    }

    _level = newLevel;
    _notifyListeners();
    if (!isConnected) return;

    _lastSentLevel = newLevel;
    _send(levelCC, newLevel);
  }

  LooperData get snapshot => LooperData()
    ..loopRecordMode = _recordMode
    ..loopLevel = _level.toDouble();

  void notifyListeners() => _notifyListeners();

  /// Returns the controller to its local defaults without sending MIDI.
  ///
  /// Used when the dedicated page is rebound to a different MKII model so
  /// stale local values are not shown as the new model's state.
  void resetLocalState() {
    _recordMode = 0;
    _level = 50;
    _lastSentLevel = null;
    _notifyListeners();
  }

  void _setRecordMode(int mode, int midiValue) {
    _recordMode = mode;
    _send(modeCC, midiValue);
    _notifyListeners();
  }

  void _send(int controlNumber, int value) {
    if (!isConnected) return;
    deviceControl.sendBLEData(
        deviceControl.createCCMessage(controlNumber, value));
  }

  void _notifyListeners() {
    if (!_stateController.isClosed) _stateController.add(snapshot);
  }
}

/// Shared Looper controller for the Mighty MKII family.
///
/// Mixed into NuxMighty20Mk2 so the 40 and 60 MKII subclasses inherit the
/// same commands and capability without duplicating device classes.
///
/// This mixin deliberately does not implement [Looper]. That interface drives
/// the legacy Drums editor and MIDI-controller hotkeys, which must remain
/// unchanged for MKII devices. The dedicated Looper tab uses [mk2Looper]
/// directly.
mixin Mk2Looper on NuxDevice {
  late final Mk2LooperController mk2Looper =
      Mk2LooperController(deviceControl);
}
