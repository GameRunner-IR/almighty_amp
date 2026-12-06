import 'dart:async';

import '../bluetooth/devices/NuxDevice.dart';
import 'windows_bluetooth_audio_manager_stub.dart'
    if (dart.library.io) 'windows_bluetooth_audio_manager_io.dart'
    as impl;

class WindowsBluetoothAudioManager {
  WindowsBluetoothAudioManager._();
  static final WindowsBluetoothAudioManager instance =
      WindowsBluetoothAudioManager._();

  static const String logPrefix = '[BT-AUDIO-WORKAROUND]';

  bool get isSupported =>
      impl.WindowsBluetoothAudioManagerImpl.instance.isSupported;
  bool get isEnabled =>
      impl.WindowsBluetoothAudioManagerImpl.instance.isEnabled;

  String? resolveAudioDeviceName(
    NuxDevice device, {
    String? connectedBleName,
  }) =>
      impl.WindowsBluetoothAudioManagerImpl.instance.resolveAudioDeviceName(
        device,
        connectedBleName: connectedBleName,
      );

  Future<T> runWithTemporaryDisconnect<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
    bool restoreOnError = true,
  }) {
    return impl.WindowsBluetoothAudioManagerImpl.instance
        .runWithTemporaryDisconnect<T>(
      device: device,
      connectedBleName: connectedBleName,
      reason: reason,
      operation: operation,
      restoreOnError: restoreOnError,
    );
  }

  Future<T> runBeforePlaybackStart<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
  }) {
    return impl.WindowsBluetoothAudioManagerImpl.instance
        .runBeforePlaybackStart<T>(
      device: device,
      connectedBleName: connectedBleName,
      reason: reason,
      operation: operation,
    );
  }
}
