// Focused coverage for the Android BLE permission gates. The fake platform
// instance makes permission outcomes deterministic without a device.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// The platform interface is not a direct pubspec dependency.
// ignore: depend_on_referenced_packages
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:almighty_amp/platform/android_ble_permissions.dart';

class _FakePermissionHandler extends PermissionHandlerPlatform {
  _FakePermissionHandler({
    required this._statuses,
    Map<Permission, PermissionStatus>? requestResults,
    this._requestError,
  }) : _requestResults = requestResults ?? const {};

  final Map<Permission, PermissionStatus> _statuses;
  final Map<Permission, PermissionStatus> _requestResults;
  final Object? _requestError;
  final List<Permission> requested = [];

  @override
  Future<PermissionStatus> checkPermissionStatus(Permission permission) async =>
      _statuses[permission] ?? PermissionStatus.denied;

  @override
  Future<Map<Permission, PermissionStatus>> requestPermissions(
    List<Permission> permissions,
  ) async {
    final requestError = _requestError;
    if (requestError != null) throw requestError;
    requested.addAll(permissions);
    return {
      for (final permission in permissions)
        permission:
            _requestResults[permission] ??
            _statuses[permission] ??
            PermissionStatus.denied,
    };
  }

  @override
  Future<ServiceStatus> checkServiceStatus(Permission permission) async =>
      ServiceStatus.enabled;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> shouldShowRequestPermissionRationale(
    Permission permission,
  ) async {
    return false;
  }
}

void main() {
  late PermissionHandlerPlatform previousPlatform;

  setUp(() {
    previousPlatform = PermissionHandlerPlatform.instance;
  });

  tearDown(() {
    PermissionHandlerPlatform.instance = previousPlatform;
  });

  test('required permissions follow the Android API level', () {
    expect(AndroidBlePermissions.requiredFor(33), [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ]);
    expect(AndroidBlePermissions.requiredFor(31), [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ]);
    expect(AndroidBlePermissions.requiredFor(30), [Permission.location]);
  });

  test('already granted permissions are not requested again', () async {
    PermissionHandlerPlatform.instance = _FakePermissionHandler(
      statuses: {
        Permission.bluetoothScan: PermissionStatus.granted,
        Permission.bluetoothConnect: PermissionStatus.granted,
      },
    );

    final result = await AndroidBlePermissions.ensureGranted(33);

    expect(result.granted, isTrue);
    expect(
      (PermissionHandlerPlatform.instance as _FakePermissionHandler).requested,
      isEmpty,
    );
  });

  test(
    'connect denial fails the whole check and reports permanent denial',
    () async {
      final fake = _FakePermissionHandler(
        statuses: {
          Permission.bluetoothScan: PermissionStatus.granted,
          Permission.bluetoothConnect: PermissionStatus.denied,
        },
        requestResults: {
          Permission.bluetoothConnect: PermissionStatus.permanentlyDenied,
        },
      );
      PermissionHandlerPlatform.instance = fake;

      final result = await AndroidBlePermissions.ensureGranted(33);

      expect(result.granted, isFalse);
      expect(result.deniedPermission, Permission.bluetoothConnect);
      expect(result.status, PermissionStatus.permanentlyDenied);
      expect(result.permanentlyDenied, isTrue);
      expect(fake.requested, [Permission.bluetoothConnect]);
    },
  );

  test('scan denial stops before requesting connect', () async {
    final fake = _FakePermissionHandler(
      statuses: {Permission.bluetoothScan: PermissionStatus.denied},
      requestResults: {Permission.bluetoothScan: PermissionStatus.denied},
    );
    PermissionHandlerPlatform.instance = fake;

    final result = await AndroidBlePermissions.ensureGranted(33);

    expect(result.granted, isFalse);
    expect(result.deniedPermission, Permission.bluetoothScan);
    expect(fake.requested, [Permission.bluetoothScan]);
  });

  test('legacy Android only requires location at runtime', () async {
    final fake = _FakePermissionHandler(
      statuses: {Permission.location: PermissionStatus.denied},
      requestResults: {Permission.location: PermissionStatus.granted},
    );
    PermissionHandlerPlatform.instance = fake;

    final result = await AndroidBlePermissions.ensureGranted(30);

    expect(result.granted, isTrue);
    expect(fake.requested, [Permission.location]);
    expect(
      AndroidBlePermissions.requiredFor(30),
      isNot(contains(Permission.bluetoothConnect)),
    );
  });

  test('permission plugin failures return a safe denied result', () async {
    final error = StateError('permission plugin unavailable');
    PermissionHandlerPlatform.instance = _FakePermissionHandler(
      statuses: {Permission.bluetoothScan: PermissionStatus.denied},
      requestError: error,
    );

    final result = await AndroidBlePermissions.ensureGranted(33);

    expect(result.granted, isFalse);
    expect(result.deniedPermission, Permission.bluetoothScan);
    expect(result.diagnostic, same(error));
    expect(result.permanentlyDenied, isFalse);
  });

  test('manifest declares modern and legacy Bluetooth permissions', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    final scanTag = RegExp(
      r'<uses-permission[^>]*android\.permission\.BLUETOOTH_SCAN[^>]*>',
    ).firstMatch(manifest)?.group(0);
    final connectTag = RegExp(
      r'<uses-permission[^>]*android\.permission\.BLUETOOTH_CONNECT[^>]*>',
    ).firstMatch(manifest)?.group(0);

    expect(scanTag, isNotNull);
    expect(scanTag, contains('neverForLocation'));
    expect(connectTag, isNotNull);
    expect(connectTag, isNot(contains('neverForLocation')));
    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />',
      ),
    );
    expect(
      manifest,
      contains(
        '<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />',
      ),
    );
    expect(manifest, contains('android.permission.ACCESS_FINE_LOCATION'));
  });
}
