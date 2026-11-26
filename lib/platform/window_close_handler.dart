// Handles the Windows title-bar close request so an active BLE link is torn
// down before the process exits. Registered only on Windows; other platforms
// keep their normal lifecycle.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../bluetooth/bleMidiHandler.dart';
import 'platformUtils.dart';

typedef WindowCloseDisconnect = Future<void> Function();

class WindowCloseHandler {
  static const String channelName = 'almighty_amp/window_close';
  static const Duration disconnectTimeout = Duration(seconds: 2);
  static const String requestCloseMethod = 'requestClose';

  static final WindowCloseHandler _instance = WindowCloseHandler._();

  final MethodChannel _channel;
  final WindowCloseDisconnect _disconnect;
  final Duration _timeout;

  Future<void>? _activeClose;

  WindowCloseHandler._({
    MethodChannel? channel,
    WindowCloseDisconnect? disconnect,
    Duration? timeout,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _disconnect = disconnect ?? _disconnectBle,
        _timeout = timeout ?? disconnectTimeout;

  /// Exposed for tests so the timeout and disconnect can be controlled without
  /// opening a real BLE connection.
  WindowCloseHandler.forTesting({
    required MethodChannel channel,
    required WindowCloseDisconnect disconnect,
    Duration timeout = disconnectTimeout,
  })  : _channel = channel,
        _disconnect = disconnect,
        _timeout = timeout;

  factory WindowCloseHandler.instance() => _instance;

  // Exactly the call made by the Disconnect button in Settings. Do not add a
  // connected-device check here: the settings button does not have one either,
  // and BLEMidiHandler.disconnectDevice() is a no-op when nothing is connected.
  static Future<void> _disconnectBle() =>
      BLEMidiHandler.instance().disconnectDevice();

  /// Call once after `WidgetsFlutterBinding.ensureInitialized()`.
  void initialize() {
    if (!PlatformUtils.isWindows) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == requestCloseMethod) {
        await handleCloseRequest();
      }
    });
  }

  /// Performs the BLE cleanup at most once for concurrent close requests.
  /// Always completes, so the native side can close the window even when the
  /// disconnect fails or times out.
  Future<void> handleCloseRequest() {
    final active = _activeClose;
    if (active != null) return active;

    final pending = _performDisconnect();
    _activeClose = pending;
    pending.whenComplete(() {
      if (identical(_activeClose, pending)) _activeClose = null;
    });
    return pending;
  }

  Future<void> _performDisconnect() async {
    try {
      await _disconnect().timeout(_timeout, onTimeout: () {
        debugPrint('WindowCloseHandler: BLE disconnect timed out after '
            '${_timeout.inMilliseconds}ms; closing anyway.');
      });
    } catch (e) {
      debugPrint('WindowCloseHandler: BLE disconnect failed: $e');
    }
  }
}
