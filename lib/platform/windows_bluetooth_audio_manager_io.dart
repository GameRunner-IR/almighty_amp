import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../bluetooth/devices/NuxDevice.dart';
import 'platformUtils.dart';
import 'simpleSharedPrefs.dart';
import 'windows_bluetooth_audio_script.dart';

/// Windows-only workaround for NUX amps whose Bluetooth audio (A2DP) profile
/// can interfere with BLE control / Jam Track playback on some systems.
///
/// This manager never touches BLE and never toggles the Bluetooth radio. It
/// asks Windows to disconnect/reconnect only the selected amp's Bluetooth
/// *audio* endpoint, using the documented KSPROPSETID_BtAudio one-shot
/// properties (the same mechanism as the Connect button in Windows Settings).
class WindowsBluetoothAudioManagerImpl {
  WindowsBluetoothAudioManagerImpl._();
  static final WindowsBluetoothAudioManagerImpl instance =
      WindowsBluetoothAudioManagerImpl._();

  static const String logPrefix = '[BT-AUDIO-WORKAROUND]';
  static const Duration _commandTimeout = Duration(seconds: 30);
  static const String _scriptFileName =
      'almighty_amp_bt_audio_workaround_v1.ps1';

  Future<void> _opChain = Future<void>.value();
  bool _loggedDisabled = false;
  String? _scriptPath;

  bool get isSupported => !kIsWeb && PlatformUtils.isWindows;

  bool get isEnabled =>
      isSupported &&
      SharedPrefs().getValue(SettingsKeys.winBtAudioWorkaround, false) == true;

  /// Resolves the Windows Bluetooth Audio endpoint name for [device].
  ///
  /// Kept in one place so new NUX models can be added safely. BLE names and
  /// audio endpoint names are not always identical, so these are candidates,
  /// not equality checks. Unknown models fall back to the live BLE name and
  /// then the product name.
  String? resolveAudioDeviceName(
    NuxDevice device, {
    String? connectedBleName,
  }) {
    const known = <String, String>{
      'mighty_20_mk2': 'NUX NGA-20',
      'mighty_40_mk2': 'NUX NGA-40',
      'mighty_60_mk2': 'NUX NGA-60',
      'mighty_plug_air':
          'NUX MIGHTY PLUG|NUX MIGHTY SPACE|MIGHTY PLUG|MIGHTY SPACE',
      'mighty_space': 'NUX MIGHTY SPACE|MIGHTY SPACE',
    };

    final ble = connectedBleName?.trim();
    final byId = known[device.productStringId];

    // Mighty 20/40 BT variants advertise two different BLE names, so use the
    // name of the device that is actually being connected when available.
    if (device.productStringId == 'mighty_20_40bt') {
      if (ble != null && ble.isNotEmpty) return ble;
      if (device.productBLENames.isNotEmpty) {
        return device.productBLENames.first;
      }
    }

    if (byId != null) {
      // deviceFromBLEId() falls back to the Plug/Air instance for unknown BLE
      // names. In that case prefer the live BLE name so an unrecognized amp is
      // not matched against a real Plug/Air audio endpoint.
      final plugAirFallback = device.productStringId == 'mighty_plug_air' &&
          ble != null &&
          ble.isNotEmpty &&
          !_bleMatchesAny(ble, device.productBLENames);
      if (!plugAirFallback) return byId;
    }

    // Other devices and unknown fallbacks: use the live BLE name first, then
    // the declared BLE names, then the product name.
    if (ble != null && ble.isNotEmpty) return ble;
    if (device.productBLENames.isNotEmpty) {
      return device.productBLENames.first;
    }
    final name = device.productNameShort.trim();
    return name.isEmpty ? null : name;
  }

  bool _bleMatchesAny(String ble, List<String> names) {
    final normalized = ble.toLowerCase();
    for (final name in names) {
      final candidate = name.toLowerCase().trim();
      if (candidate.isEmpty) continue;
      if (normalized.contains(candidate) || candidate.contains(normalized)) {
        return true;
      }
    }
    return false;
  }

  Future<T> _serialized<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _opChain = _opChain.catchError((_) {}).then((_) async {
      try {
        final result = await operation();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void _log(String message) {
    debugPrint('$logPrefix $message');
  }

  void _logDisabled(String reason) {
    // Keep non-Windows platforms completely silent/unchanged.
    if (!isSupported) return;
    if (_loggedDisabled) return;
    _loggedDisabled = true;
    _log('[$reason] workaround disabled; no Bluetooth audio changes');
  }

  Future<String> _ensureScriptPath() async {
    final cached = _scriptPath;
    if (cached != null) return cached;

    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$_scriptFileName');
    try {
      if (!await file.exists() ||
          await file.readAsString() != windowsBluetoothAudioScript) {
        await file.writeAsString(windowsBluetoothAudioScript, flush: true);
      }
      _scriptPath = file.path;
      return file.path;
    } catch (e) {
      _log('failed to write PowerShell helper: $e');
      rethrow;
    }
  }

  Future<_BtAudioResult> _run(
    String mode,
    String wanted, {
    String? pairsToken,
  }) async {
    final env = <String, String>{
      'NUX_BT_AUDIO_MODE': mode,
      'NUX_BT_AUDIO_NAME': wanted,
      if (pairsToken != null && pairsToken.isNotEmpty)
        'NUX_BT_AUDIO_PAIRS': pairsToken,
    };

    try {
      final scriptPath = await _ensureScriptPath();
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptPath,
        ],
        environment: env,
      ).timeout(_commandTimeout);

      final out = (result.stdout ?? '').toString();
      final err = (result.stderr ?? '').toString().trim();
      final lines = out
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      final line = lines.isNotEmpty ? lines.last : '';
      if (line.isEmpty) {
        return _BtAudioResult.error(
            wanted, err.isEmpty ? 'no output from helper' : err);
      }

      final parts = line.split('\t');
      if (parts.length < 5) {
        return _BtAudioResult.error(wanted, 'unexpected helper output: $line');
      }

      final status = parts[0];
      final was = parts[1] == '1';
      final now = parts[2] == '1';
      final token = parts[3];
      final name = parts.sublist(4).join('\t');

      if (status == 'ERROR') {
        return _BtAudioResult.error(wanted, name);
      }

      return _BtAudioResult(
        status: status,
        found: status != 'NOT_FOUND',
        wasConnected: was,
        nowConnected: now,
        pairsToken: token,
        name: name.isEmpty ? wanted : name,
      );
    } on TimeoutException {
      _log('$mode timed out after ${_commandTimeout.inSeconds}s for "$wanted"');
      return _BtAudioResult.error(wanted, 'timeout');
    } catch (e) {
      _log('$mode failed for "$wanted": $e');
      return _BtAudioResult.error(wanted, '$e');
    }
  }

  /// Temporarily disconnects the selected amp's Bluetooth audio endpoint while
  /// running [operation], then restores it only when it was connected before.
  ///
  /// Used for the BLE connection path. The initial state is queried first so a
  /// timeout cannot accidentally connect audio that was disconnected before.
  Future<T> runWithTemporaryDisconnect<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
    bool restoreOnError = true,
  }) async {
    if (!isEnabled) {
      _logDisabled(reason);
      return operation();
    }

    final wanted = resolveAudioDeviceName(
      device,
      connectedBleName: connectedBleName,
    );
    if (wanted == null || wanted.trim().isEmpty) {
      _log('[$reason] no audio device name resolved; skipping workaround');
      return operation();
    }

    return _serialized(() async {
      _log('[$reason] enabled; resolved audio name "$wanted"');

      final before = await _run('state', wanted);
      _log(
        '[$reason] initial state status=${before.status} '
        'found=${before.found} connected=${before.wasConnected} '
        'name="${before.name}"',
      );
      if (before.error != null) {
        _log('[$reason] initial state error: ${before.error}');
      }
      if (!before.found) {
        _log(
          '[$reason] audio endpoint not found; continuing without workaround',
        );
        return operation();
      }
      if (!before.wasConnected) {
        _log(
          '[$reason] audio was initially disconnected; '
          'not connecting audio',
        );
        return operation();
      }

      final disconnect = await _run('disconnect', wanted);
      _log(
        '[$reason] disconnect status=${disconnect.status} '
        'wasConnected=${disconnect.wasConnected} '
        'connected=${disconnect.nowConnected} name="${disconnect.name}"',
      );
      if (disconnect.error != null) {
        _log('[$reason] disconnect error: ${disconnect.error}');
      }

      // Restore whenever audio was connected before and is not confirmed
      // connected now. This covers operation failures and helper timeouts.
      final restoreNeeded = disconnect.error != null ||
          !disconnect.found ||
          (disconnect.wasConnected && !disconnect.nowConnected);

      try {
        return await operation();
      } finally {
        if (restoreNeeded) {
          final token = disconnect.pairsToken.isNotEmpty
              ? disconnect.pairsToken
              : before.pairsToken;
          _log('[$reason] restore requested for "${before.name}"');
          final reconnect = await _run('reconnect', wanted, pairsToken: token);
          _log(
            '[$reason] restore status=${reconnect.status} '
            'connected=${reconnect.nowConnected} name="${reconnect.name}"',
          );
          if (!reconnect.nowConnected) {
            _log(
              '[$reason] WARNING: audio reconnect failed; '
              'audio may need manual reconnection',
            );
          }
        } else {
          _log('[$reason] restore skipped because audio did not disconnect');
        }
      }
    });
  }

  /// Ensures the audio endpoint is disconnected and reconnected immediately
  /// before starting/resuming playback.
  ///
  /// Used for Jam Track first Play and Resume after > 8 s. If audio was already
  /// disconnected, it is deliberately left disconnected.
  Future<T> runBeforePlaybackStart<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
  }) async {
    if (!isEnabled) {
      _logDisabled(reason);
      return operation();
    }

    final wanted = resolveAudioDeviceName(
      device,
      connectedBleName: connectedBleName,
    );
    if (wanted == null || wanted.trim().isEmpty) {
      _log('[$reason] no audio device name resolved; skipping workaround');
      return operation();
    }

    return _serialized(() async {
      _log('[$reason] checking audio before playback start');
      final cycle = await _run('cycle', wanted);
      _log(
        '[$reason] initial state status=${cycle.status} '
        'found=${cycle.found} connected=${cycle.wasConnected} '
        'name="${cycle.name}"',
      );

      if (cycle.error != null) {
        _log(
          '[$reason] workaround error: ${cycle.error}; '
          'continuing playback',
        );
      } else if (!cycle.found) {
        _log('[$reason] audio endpoint not found; continuing playback');
      } else if (!cycle.wasConnected) {
        _log(
          '[$reason] audio was initially disconnected; '
          'not connecting audio',
        );
      } else if (cycle.status == 'OK' && cycle.nowConnected) {
        _log('[$reason] disconnect+reconnect completed');
        // Windows can take a moment to route audio after a BT endpoint
        // reconnects; starting playback immediately can be silently ignored.
        await Future.delayed(const Duration(milliseconds: 1500));
      } else {
        _log(
          '[$reason] WARNING: disconnect+reconnect incomplete '
          '(status=${cycle.status}); continuing playback',
        );
      }

      try {
        return await operation();
      } catch (e) {
        _log('[$reason] playback operation failed after workaround: $e');
        rethrow;
      }
    });
  }
}

class _BtAudioResult {
  final String status;
  final bool found;
  final bool wasConnected;
  final bool nowConnected;
  final String pairsToken;
  final String name;
  final String? error;

  const _BtAudioResult({
    required this.status,
    required this.found,
    required this.wasConnected,
    required this.nowConnected,
    required this.pairsToken,
    required this.name,
    this.error,
  });

  factory _BtAudioResult.error(String wanted, String message) {
    return _BtAudioResult(
      status: 'ERROR',
      found: false,
      wasConnected: false,
      nowConnected: false,
      pairsToken: '',
      name: wanted,
      error: message,
    );
  }
}
