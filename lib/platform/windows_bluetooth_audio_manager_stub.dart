import '../bluetooth/devices/NuxDevice.dart';

class WindowsBluetoothAudioManagerImpl {
  WindowsBluetoothAudioManagerImpl._();
  static final WindowsBluetoothAudioManagerImpl instance =
      WindowsBluetoothAudioManagerImpl._();

  bool get isSupported => false;
  bool get isEnabled => false;

  String? resolveAudioDeviceName(
    NuxDevice device, {
    String? connectedBleName,
  }) =>
      null;

  Future<T> runWithTemporaryDisconnect<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
    bool restoreOnError = true,
  }) async {
    return operation();
  }

  Future<T> runBeforePlaybackStart<T>({
    required NuxDevice device,
    String? connectedBleName,
    required String reason,
    required Future<T> Function() operation,
  }) async {
    return operation();
  }
}
