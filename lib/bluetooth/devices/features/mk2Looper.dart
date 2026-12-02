import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../NuxDeviceControl.dart';
import '../../bleMidiHandler.dart';
import '../NuxConstants.dart';
import 'looper.dart';

/// MKII Looper adapter implementing the legacy [Looper] interface used by the
/// Drums editor LooperControl and Remote Control hotkeys.
///
/// It translates the Mighty Space-style Looper API to the actual MKII BLE-MIDI
/// protocol and maps MKII notifications into [LooperData] states expected by the
/// existing LooperControl UI.
class Mk2Looper implements Looper {
  static const int modeCC = 0x51;
  static const int switchCC = 0x6b;
  static const int levelCC = 80;

  static const int recordPlayDubValue = 0x01;
  static const int stopValue = 0x02;
  static const int clearValue = 0x04;
  static const int undoRedoValue = 0x08;

  static const int nrValue = 0x00;
  static const int arValue = 0x01;

  static const int notifyRecordingStarted = 0x01;
  static const int notifyRecordingFinished = 0x02;

  static const List<int> finishRecordSysEx = <int>[
    0x80, 0x80, 0xf0, 0x43, 0x58, 0x70, 0x19, 0x02, 0x80, 0xf7,
  ];

  final NuxDeviceControl deviceControl;
  final LooperData _data = LooperData();
  final StreamController<LooperData> _controller =
      StreamController<LooperData>.broadcast();

  StreamSubscription<List<int>>? _rawSub;
  bool _listening = false;

  // Pending automation for the current request only.
  _Mk2Pending _pending = _Mk2Pending.none;


  Mk2Looper(this.deviceControl);

  // LooperData states are chosen to be compatible with LooperControl:
  // 0 idle/empty, 1 recording(blinking), 2 playing(blinking), 3 dub(blinking),
  // 4 playing steady/stopped, 9 not used.
  bool get _isRecording => _data.loopState == 1;
  bool get _isPlayingBlinking => _data.loopState == 2;
  bool get _isDubBlinking => _data.loopState == 3;
  bool get _isPlayingSteady => _data.loopState == 4;
  bool get _isIdle => _data.loopState == 0;

  bool get _waitingForArRec => _isRecording && _pending == _Mk2Pending.arStartRec;

  @override
  int get loopState => _data.loopState;
  @override
  int get loopUndoState => _data.loopUndoState;
  @override
  int get loopRecordMode => _data.loopRecordMode;
  @override
  double get loopLevel => _data.loopLevel;

  @override
  Stream<LooperData> getLooperDataStream() => _controller.stream;

  @visibleForTesting
  LooperData get snapshot => LooperData()
    ..loopState = _data.loopState
    ..loopUndoState = _data.loopUndoState
    ..loopRecordMode = _data.loopRecordMode
    ..loopHasAudio = _data.loopHasAudio
    ..loopLevel = _data.loopLevel;

  void _ensureListening() {
    if (_listening) return;
    _listening = true;
    _rawSub = BLEMidiHandler.instance().registerDataListener(_onRawData);
  }

  void dispose() {
    _cancelPending();
    _rawSub?.cancel();
    _rawSub = null;
    _listening = false;
    _controller.close();
  }

  void resetLocalState() {
    _cancelPending();
    _data.loopState = 0;
    _data.loopUndoState = 0;
    _data.loopRecordMode = 0;
    _data.loopHasAudio = false;
    _data.loopLevel = 50;
    _notify();
  }

  void _notify() {
    if (!_controller.isClosed) _controller.add(snapshot);
  }

  void _cancelPending() {
    _pending = _Mk2Pending.none;
  }

  bool _isConnected() => deviceControl.isConnected;

  void _sendCC(int cc, int value) {
    if (!_isConnected()) return;
    deviceControl.sendBLEData(deviceControl.createCCMessage(cc, value));
  }

  void _sendSysEx(List<int> data) {
    if (!_isConnected()) return;
    deviceControl.sendBLEData(List<int>.from(data));
  }

  @override
  void looperRecordPlay() {
    _ensureListening();
    if (!_isConnected()) return;

    if (_waitingForArRec) return;

    if (_isIdle) {
      // Initial REC
      _cancelPending();
      _sendCC(modeCC, recordPlayDubValue);
      _data.loopHasAudio = false;
      _data.loopUndoState = 0;
      if (_data.loopRecordMode == 1) {
        _pending = _Mk2Pending.arStartRec;
        _data.loopState = 1; // WAIT_REC shown as blinking REC
      } else {
        _data.loopState = 1;
      }
      _notify();
      return;
    }

    if (_isRecording) {
      // Finish recording request: same command, wait for 01 then send SysEx.
      _cancelPending();
      _pending = _Mk2Pending.finishRec;
      _sendCC(modeCC, recordPlayDubValue);
      return;
    }

    if (_isPlayingSteady) {
      _cancelPending();
      _sendCC(modeCC, recordPlayDubValue);
      _data.loopState = 2;
      _notify();
      return;
    }

    if (_isPlayingBlinking) {
      _cancelPending();
      _sendCC(modeCC, recordPlayDubValue);
      _data.loopState = 3;
      _data.loopUndoState = 0;
      _notify();
      return;
    }

    if (_isDubBlinking) {
      _cancelPending();
      _sendCC(modeCC, recordPlayDubValue);
      _data.loopState = 2;
      _data.loopUndoState = 1;
      _notify();
      return;
    }
  }

  @override
  void looperStop() {
    _ensureListening();
    if (!_isConnected()) return;
    _cancelPending();
    _sendCC(modeCC, stopValue);
    if (!_isIdle && !_waitingForArRec) {
      _data.loopState = 4;
      if (_isDubBlinking) _data.loopUndoState = 1;
      _notify();
    }
  }

  @override
  void looperClear() {
    _ensureListening();
    if (!_isConnected()) return;
    _cancelPending();
    _sendCC(modeCC, clearValue);
    _data.loopState = 0;
    _data.loopUndoState = 0;
    _data.loopHasAudio = false;
    _notify();
  }

  @override
  void looperUndoRedo() {
    _ensureListening();
    if (!_isConnected()) return;
    _cancelPending();
    _sendCC(modeCC, undoRedoValue);
    if (_data.loopUndoState != 0) {
      _data.loopUndoState = _data.loopUndoState == 2 ? 1 : 2;
      _notify();
    }
  }

  @override
  void looperLevel(int vol) {
    _ensureListening();
    final newLevel = vol.clamp(0, 100);
    final changed = newLevel != _data.loopLevel.round();
    _data.loopLevel = newLevel.toDouble();
    if (changed && _isConnected()) {
      _sendCC(levelCC, newLevel);
    }
    _notify();
  }

  @override
  void looperNrAr(bool auto) {
    _ensureListening();
    final mode = auto ? 1 : 0;
    if (_data.loopRecordMode == mode) return;
    _cancelPending();
    _data.loopRecordMode = mode;
    if (_isConnected()) {
      _sendCC(switchCC, auto ? arValue : nrValue);
    }
    _notify();
  }

  @override
  void requestLooperSettings() {
    _ensureListening();
    // MKII has no Space-style looper settings SysEx; emit current snapshot.
    _notify();
  }

  static bool isValidLooperNotification(List<int> data, int value) {
    return data.length == 5 &&
        (data[0] & 0x80) != 0 &&
        (data[1] & 0x80) != 0 &&
        data[2] == (MidiMessageValues.controlChange | 0x00) &&
        data[3] == modeCC &&
        data[4] == value;
  }

  void _onRawData(List<int> data) {
    if (isValidLooperNotification(data, notifyRecordingStarted)) {
      _handleRecordingStarted();
      return;
    }
    if (isValidLooperNotification(data, notifyRecordingFinished)) {
      _handleRecordingFinished();
      return;
    }
  }

  void _handleRecordingStarted() {
    final pending = _pending;
    if (pending == _Mk2Pending.finishRec) {
      if (_isRecording && !_waitingForArRec) {
        _cancelPending();
        _sendSysEx(finishRecordSysEx);
      }
      return;
    }

    if (pending == _Mk2Pending.arStartRec) {
      if (_waitingForArRec) {
        _cancelPending();
        // Recording actually started; keep blinking REC until finished/stop.
        _data.loopState = 1;
        _notify();
      }
      return;
    }

    // NR recording confirmation - no state change required for legacy UI.
    if (_data.loopRecordMode == 0 && _isRecording) {
      _data.loopHasAudio = false;
    }
  }

  void _handleRecordingFinished() {
    if (!_isRecording || _waitingForArRec) return;
    _cancelPending();
    _data.loopState = 2; // blinking play
    _data.loopHasAudio = true;
    _notify();
  }
}

enum _Mk2Pending { none, arStartRec, finishRec }
