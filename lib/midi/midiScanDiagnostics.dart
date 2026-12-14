import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Collects diagnostics for MIDI/HID device discovery.
///
/// Every line is printed to the console (visible with `flutter logs`,
/// `adb logcat` or the Windows debug console) and kept in a small in-memory
/// ring buffer that is shown in Settings -> Remote Control from the bug icon
/// in the app bar.
///
/// This exists to answer "why is my BLE/USB device not listed?" without a
/// debugger attached:
///   * every BLE advertisement is logged with its name, id, advertised
///     service UUIDs and the classification decision (amp / controller /
///     ignored),
///   * every USB MIDI enumeration is logged with the devices the platform
///     reported,
///   * permission and adapter problems are logged as well.
class MidiScanDiagnostics extends ChangeNotifier {
  /// Flip to `false` to silence both the console output and the in-app buffer.
  static const bool enabled = true;

  /// Maximum number of lines kept for the in-app viewer.
  static const int maxEntries = 400;

  static final MidiScanDiagnostics _instance = MidiScanDiagnostics._();

  factory MidiScanDiagnostics() => _instance;

  MidiScanDiagnostics._();

  final ListQueue<String> _entries = ListQueue<String>();
  final Map<String, String> _lastScanSignature = <String, String>{};
  Timer? _notifyTimer;

  List<String> get entries => List<String>.unmodifiable(_entries);

  /// Newest line first; convenient to read on a phone.
  String get report =>
      _entries.isEmpty ? '' : _entries.toList().reversed.join('\n');

  void log(String tag, String message) {
    if (!enabled) return;
    _add(_format(tag, message));
  }

  void error(String tag, String message) => log(tag, 'ERROR $message');

  /// Logs a scan result once per [signature] for the given [deviceKey].
  ///
  /// A BLE scan with `allowDuplicates` reports the same peripheral many times
  /// per second. Repeated results with identical data are dropped so the
  /// buffer stays readable, while a result whose advertisement changed (for
  /// example the scan response finally resolved the name or services) is
  /// logged again.
  void logScanResult(String deviceKey, String signature, String message) {
    if (!enabled) return;
    if (_lastScanSignature[deviceKey] == signature) return;
    _lastScanSignature[deviceKey] = signature;
    _add(_format('SCAN', message));
  }

  /// Starts a new discovery session: logs a separator and forgets the
  /// previous scan-result signatures so every device is logged again.
  void beginSession(String reason) {
    if (!enabled) return;
    _lastScanSignature.clear();
    _add(_format('SESSION', '--- $reason ---'));
  }

  void clear() {
    _entries.clear();
    _lastScanSignature.clear();
    _scheduleNotify();
  }

  String _format(String tag, String message) {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    final ms = now.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms [$tag] $message';
  }

  void _add(String line) {
    debugPrint('[MIDI-SCAN] $line');
    _entries.addLast(line);
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
    _scheduleNotify();
  }

  void _scheduleNotify() {
    // Scanning can produce many lines per second; coalesce UI rebuilds.
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 250), () {
      _notifyTimer = null;
      if (hasListeners) notifyListeners();
    });
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    super.dispose();
  }
}
