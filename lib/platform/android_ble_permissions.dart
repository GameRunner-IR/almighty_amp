// Android-only Bluetooth permission handling.

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Result of checking the runtime permissions required for BLE scanning.
class AndroidBlePermissionResult {
  final bool granted;
  final Permission? deniedPermission;
  final PermissionStatus? status;
  final Object? error;

  const AndroidBlePermissionResult._({
    required this.granted,
    this.deniedPermission,
    this.status,
    this.error,
  });

  factory AndroidBlePermissionResult.granted() =>
      const AndroidBlePermissionResult._(granted: true);

  factory AndroidBlePermissionResult.denied({
    required Permission permission,
    required PermissionStatus status,
  }) => AndroidBlePermissionResult._(
    granted: false,
    deniedPermission: permission,
    status: status,
  );

  factory AndroidBlePermissionResult.failed({
    required Permission permission,
    required Object error,
  }) => AndroidBlePermissionResult._(
    granted: false,
    deniedPermission: permission,
    error: error,
  );

  bool get permanentlyDenied => status?.isPermanentlyDenied ?? false;

  Object? get diagnostic => status ?? error;
}

/// Runtime permissions needed by the Android FlutterBluePlus implementation.
class AndroidBlePermissions {
  static const int android12Sdk = 31;

  AndroidBlePermissions._();

  /// Android 12+ uses Nearby Devices permissions. Older versions use location.
  static List<Permission> requiredFor(int sdkInt) => sdkInt >= android12Sdk
      ? const [Permission.bluetoothScan, Permission.bluetoothConnect]
      : const [Permission.location];

  /// Checks and requests every permission required for [sdkInt].
  ///
  /// Returns as soon as one permission is unavailable so callers never report
  /// success after a partial grant.
  static Future<AndroidBlePermissionResult> ensureGranted(int sdkInt) async {
    Permission? current;
    try {
      for (current in requiredFor(sdkInt)) {
        var status = await current.status;
        if (status.isGranted) continue;

        status = await current.request();
        if (!status.isGranted) {
          debugPrint('Android BLE permission $current not granted: $status');
          return AndroidBlePermissionResult.denied(
            permission: current,
            status: status,
          );
        }
      }
      return AndroidBlePermissionResult.granted();
    } catch (e, stackTrace) {
      debugPrint(
        'Android BLE permission check failed for $current: $e\n$stackTrace',
      );
      return AndroidBlePermissionResult.failed(
        permission: current ?? Permission.location,
        error: e,
      );
    }
  }
}
