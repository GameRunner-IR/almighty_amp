import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../platform/simpleSharedPrefs.dart';
import '../../platform/windows_bluetooth_audio_manager.dart';
import '../../bluetooth/NuxDeviceControl.dart';
import '../../bluetooth/bleMidiHandler.dart';
import '../automationController.dart';
import '../models/setlist.dart';

enum PlayerState { idle, play, pause }

class SetlistPlayerState extends ChangeNotifier {
  static final SetlistPlayerState _setlistPlayerState = SetlistPlayerState._();

  SetlistPlayerState._() {
    gain = SharedPrefs().getValue(SettingsKeys.trackGain, 0.0);
  }

  factory SetlistPlayerState.instance() {
    return _setlistPlayerState;
  }

  PlayerState state = PlayerState.idle;
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  Stream<Duration> get positionStream => _positionController.stream;
  Setlist? setlist;
  int currentTrack = 0;
  Duration currentPosition = const Duration(seconds: 0);
  bool _autoAdvance = true;
  bool _inPositionUpdateMode = false;

  // Windows Bluetooth audio workaround bookkeeping.
  DateTime? _pausedAt;
  bool _hasEverPlayedCurrentTrack = false;
  bool _workaroundInFlight = false;
  bool _playPauseInFlight = false;

  bool _expanded = false;
  bool get expanded => _expanded;

  int _pitch = 1;
  double _speed = 1;
  double _gain = 0;

  ABRepeatState get abRepeat => automation?.abRepeatState ?? ABRepeatState.off;

  int get pitch => _pitch;
  set pitch(val) {
    _pitch = val;
    notifyListeners();
  }

  double get speed => _speed;
  set speed(val) {
    _speed = val;
    notifyListeners();
  }

  double get gain => _gain;
  set gain(double val) {
    _gain = val;
    automation?.setGain(_gain);
  }

  AutomationController? get automation => _automation;

  bool get autoAdvance => _autoAdvance;
  set autoAdvance(bool val) {
    _autoAdvance = val;
    notifyListeners();
  }

  AutomationController? _automation;

  void openTrack(int setlistIndex) async {
    currentTrack = setlistIndex;
    await closeTrack();

    await _openTrack(setlistIndex);

    await play(applyWorkaround: true);
    notifyListeners();
  }

  void openSetlist(Setlist newSetlist) {
    setlist = newSetlist;
  }

  Future _openTrack(int index) async {
    if (setlist == null) return;
    currentPosition = const Duration(milliseconds: 0);
    currentTrack = index;
    _pausedAt = null;
    _hasEverPlayedCurrentTrack = false;
    var track = setlist!.items[index].trackReference;
    if (track != null) {
      print("Opening track ${track.name}");
      print("Track path: ${track.path}");
      _automation = AutomationController(track, track.automation);
      await _automation?.setAudioFile(track.path, 70);
      _automation?.setTrackCompleteEvent(_onTrackComplete);
      _automation?.positionStream.listen(_onPosition);
      automation?.setGain(_gain);
      pitch = _automation?.pitch ?? 1;
      speed = _automation?.speed ?? 1;
    }
  }

  Future<void> _applyWindowsPlaybackWorkaroundIfNeeded({
    required String reason,
  }) async {
    final manager = WindowsBluetoothAudioManager.instance;
    if (!manager.isEnabled) return;
    if (_workaroundInFlight) {
      debugPrint(
        '${WindowsBluetoothAudioManager.logPrefix} [$reason] workaround '
        'already in flight; skipping',
      );
      return;
    }

    final isFirstPlay = !_hasEverPlayedCurrentTrack;
    final pausedAt = _pausedAt;
    int pauseMs = 0;
    if (!isFirstPlay && pausedAt != null) {
      pauseMs = DateTime.now().difference(pausedAt).inMilliseconds;
      debugPrint(
        '${WindowsBluetoothAudioManager.logPrefix} [$reason] pause '
        'duration ${pauseMs}ms',
      );
    }
    final isLongPauseResume =
        !isFirstPlay && pausedAt != null && pauseMs > 8000;

    if (!isFirstPlay && !isLongPauseResume) {
      debugPrint(
        '${WindowsBluetoothAudioManager.logPrefix} [$reason] no workaround '
        'needed (firstPlay=$isFirstPlay longPauseResume=$isLongPauseResume '
        'pauseMs=$pauseMs)',
      );
      return;
    }

    _workaroundInFlight = true;
    try {
      final device = NuxDeviceControl.instance().device;
      final bleName = BLEMidiHandler.instance().connectedDevice?.name;
      await manager.runBeforePlaybackStart<void>(
        device: device,
        connectedBleName: bleName,
        reason: reason,
        operation: () async {},
      );
    } catch (e) {
      debugPrint(
        '${WindowsBluetoothAudioManager.logPrefix} [$reason] workaround '
        'failed but playback will continue: $e',
      );
    } finally {
      _workaroundInFlight = false;
    }
  }

  Future play({bool applyWorkaround = false}) async {
    if (applyWorkaround) {
      await _applyWindowsPlaybackWorkaroundIfNeeded(
        reason: _hasEverPlayedCurrentTrack
            ? 'jam-track-resume'
            : 'jam-track-first-play',
      );
    }
    await _automation?.play();
    if (_automation?.player.playerState.playing != true) {
      debugPrint(
        '${WindowsBluetoothAudioManager.logPrefix} [jam-track-first-play] '
        'play did not start; retrying once',
      );
      await Future.delayed(const Duration(milliseconds: 150));
      await _automation?.play();
    }
    _hasEverPlayedCurrentTrack = true;
    _pausedAt = null;
    state = PlayerState.play;
    notifyListeners();
  }

  Future playPause() async {
    if (setlist == null) return;
    if (_playPauseInFlight) return;
    _playPauseInFlight = true;
    try {
      if (_automation == null) await _openTrack(currentTrack);

      final isPlaying = _automation!.player.playerState.playing == true;
      if (!isPlaying) {
        // Starting or resuming playback.
        await _applyWindowsPlaybackWorkaroundIfNeeded(
          reason: _hasEverPlayedCurrentTrack
              ? 'jam-track-resume'
              : 'jam-track-first-play',
        );
        await _automation!.play();
        _hasEverPlayedCurrentTrack = true;
        _pausedAt = null;
        state = PlayerState.play;
      } else {
        await _automation!.player.pause();
        _pausedAt = DateTime.now();
        debugPrint(
          '${WindowsBluetoothAudioManager.logPrefix} [jam-track-pause] '
          'pausedAt=$_pausedAt',
        );
        state = PlayerState.pause;
      }
      debugPrint(state.toString());
      notifyListeners();
    } finally {
      _playPauseInFlight = false;
    }
  }

  Future stop() async {
    await _automation?.stop();
    _pausedAt = DateTime.now();
    state = PlayerState.idle;
    notifyListeners();
  }

  Future clear() async {
    setlist = null;
    currentTrack = 0;
    await stop();
  }

  void previous() async {
    if (_automation == null) return;
    if (currentTrack == 0 || _automation!.player.position.inSeconds > 3) {
      _automation!.rewind();
      currentPosition = const Duration(milliseconds: 0);
    } else if (currentTrack > 0) {
      await closeTrack();
      currentTrack--;
      await _openTrack(currentTrack);
      if (state == PlayerState.play) await play();
    }

    notifyListeners();
  }

  void next() async {
    if (setlist == null) return;
    if (currentTrack < setlist!.items.length - 1) {
      await closeTrack();
      currentTrack++;
      await _openTrack(currentTrack);
      if (state == PlayerState.play) await play();
      notifyListeners();
    }
  }

  Future? closeTrack() {
    _pausedAt = null;
    _hasEverPlayedCurrentTrack = false;
    return _automation?.dispose();
  }

  void onTrackRemoved(String trackUuld) {
    if (setlist == null) return;
    bool hasItem = setlist!.items.any(
      (element) => element.trackUuid == trackUuld,
    );
    if (hasItem) {
      clear();
      notifyListeners();
    }
  }

  void _onPosition(Duration pos) {
    if (!_inPositionUpdateMode) currentPosition = pos;
    _positionController.add(pos);
  }

  String getMMSS(Duration d) {
    var m = d.inMinutes.toString().padLeft(2, "0");
    var s = d.inSeconds.remainder(60).toString().padLeft(2, "0");
    return "$m:$s";
  }

  Duration getDuration() {
    return _automation?.duration ?? const Duration(seconds: 0);
  }

  void setPosition(int positionMS) {
    if (positionMS < 0) positionMS = 0;

    var duration = getDuration().inMilliseconds;
    if (positionMS > duration) positionMS = duration;

    currentPosition = Duration(milliseconds: positionMS);
    if (!_inPositionUpdateMode) {
      _automation?.seek(currentPosition);
      notifyListeners();
      _positionController.add(currentPosition);
    }
  }

  void setPositionUpdateMode(bool enabled) {
    _inPositionUpdateMode = enabled;
    if (!enabled) _automation?.seek(currentPosition);
  }

  void _onTrackComplete() async {
    await closeTrack();

    if (setlist == null) return;
    currentPosition = const Duration(milliseconds: 0);
    if (currentTrack < setlist!.items.length - 1) {
      currentTrack++;
      await _openTrack(currentTrack);
      if (_autoAdvance) {
        await play();
        state = PlayerState.play;
      } else {
        state = PlayerState.pause;
      }
    } else {
      currentTrack = 0;
      await _openTrack(currentTrack);
      state = PlayerState.pause;
    }
    notifyListeners();
  }

  void toggleExpanded() {
    _expanded = !_expanded;
    notifyListeners();
  }

  void toggleABRepeat() {
    if (state != PlayerState.play) return;
    automation?.toggleABRepeat();
    notifyListeners();
  }
}
