// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)

//Good explanation for location usage
//https://support.chefsteps.com/hc/en-us/articles/360009480814-I-have-an-Android-Why-am-I-being-asked-to-allow-location-access-
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import '../platform/android_ble_permissions.dart';
import '../platform/platformUtils.dart';
import '../midi/midiScanDiagnostics.dart';
import 'ble_controllers/BLEController.dart';
import 'ble_controllers/OpenBluePlusController.dart';

typedef BluetoothErrorCallback = void Function(BleError, dynamic data);

class BLEMidiHandler {
  static final BLEMidiHandler _bleHandler = BLEMidiHandler._();

  late BLEController bleController;

  Stream<MidiSetupStatus> get status => bleController.status;
  Stream<bool> get isScanningStream => bleController.isScanningStream;
  MidiSetupStatus get currentStatus => bleController.currentStatus;

  bool _manualScan = false;
  bool _granted = false;
  bool _permanentlyDenied = false;

  bool get permissionGranted => PlatformUtils.isWeb || _granted;
  bool get permanentlyDenied => !PlatformUtils.isWeb && _permanentlyDenied;

  @visibleForTesting
  set permissionGrantedForTesting(bool value) => _granted = value;

  BleState get bleState => bleController.bleState;
  bool get isScanning => bleController.isScanning;
  bool get manualScan => _manualScan;

  factory BLEMidiHandler.instance() {
    return _bleHandler;
  }

  var _nuxDevices = <BLEScanResult>[];

  List<BLEScanResult> get nuxDevices => _nuxDevices;

  //controller devices
  var _controllerDevices = <BLEScanResult>[];

  List<BLEScanResult> get controllerDevices => _controllerDevices;

  BLEDevice? get connectedDevice {
    return bleController.connectedDevice;
  }

  BLEMidiHandler._() {
    bleController = OpenBluePlusController();
  }

  Future<void> initBle(BluetoothErrorCallback onError) async {
    final diag = MidiScanDiagnostics();
    diag.log(
      'BLE-INIT',
      'platform android=${PlatformUtils.isAndroid} '
      'ios=${PlatformUtils.isIOS} mobile=${PlatformUtils.isMobile} '
      'web=${PlatformUtils.isWeb}',
    );
    var deviceInfoPlugin = DeviceInfoPlugin();
    bool noLocationNeeded = false;

    //TODO: what happens with iOS?
    if (PlatformUtils.isAndroid) {
      final androidInfo = await deviceInfoPlugin.androidInfo;
      final sdkInt = androidInfo.version.sdkInt;
      noLocationNeeded = sdkInt >= AndroidBlePermissions.android12Sdk;
      diag.log(
        'BLE-INIT',
        'android sdkInt=$sdkInt model=${androidInfo.model} '
        'manufacturer=${androidInfo.manufacturer} '
        '(location permission needed: ${!noLocationNeeded})',
      );

      final result = await AndroidBlePermissions.ensureGranted(sdkInt);
      if (!result.granted) {
        _granted = false;
        _permanentlyDenied = result.permanentlyDenied;
        debugPrint('BLE permission check failed: ${result.diagnostic}');
        diag.error(
          'BLE-INIT',
          'BLE permission denied (permanentlyDenied=$_permanentlyDenied): '
          '${result.diagnostic}',
        );
        onError(
          noLocationNeeded
              ? BleError.scanPermissionDenied
              : BleError.permissionDenied,
          result.diagnostic,
        );
        return;
      }
      diag.log('BLE-INIT', 'BLE permission granted (android sdkInt=$sdkInt)');
    } else if (PlatformUtils.isMobile) {
      PermissionStatus pStatus;
      bool askOneTime = false;
      do {
        if (PlatformUtils.isIOS) break;
        pStatus = await Permission.location.status;
        if (pStatus.isGranted) break;
        if (!askOneTime) {
          pStatus = await Permission.location.request();
          if (pStatus.isPermanentlyDenied) _permanentlyDenied = true;
          askOneTime = true;
          if (!pStatus.isGranted) {
            onError(BleError.permissionDenied, pStatus);
          }
        }
        Future.delayed(const Duration(milliseconds: 500));
      } while (!pStatus.isGranted);
    }
    debugPrint("BLE permissions granted!");
    _granted = true;
    _permanentlyDenied = false;
    diag.log('BLE-INIT', 'permissions resolved: granted=$_granted');

    await bleController.init(_onScanResults);
    diag.log('BLE-INIT', 'BLE controller initialized');

    var available = await bleController.isAvailable();
    diag.log(
      'BLE-INIT',
      'adapter available=$available state=${bleController.bleState}',
    );
    if (!available) {
      onError(BleError.unavailable, null);
    }

    if (PlatformUtils.isAndroid && !noLocationNeeded) {
      ServiceStatus ss = await Permission.location.serviceStatus;
      diag.log(
        'BLE-INIT',
        'location service enabled=${ss.isEnabled}',
      );

      if (!ss.isEnabled) {
        onError(BleError.locationServiceOff, null);
      }
    }
    debugPrint("BLEMidiHandler:Init()");
  }

  void _onScanResults(
      List<BLEScanResult> nuxResults, List<BLEScanResult> controllerResults) {
    // Scan results arrive one device at a time. Don't wipe the other category:
    // a controller-only result would otherwise erase a previously seen amp and
    // break auto-connect when the deviceFound status is delivered.
    if (nuxResults.isNotEmpty) _nuxDevices = nuxResults;
    if (controllerResults.isNotEmpty) _controllerDevices = controllerResults;
    MidiScanDiagnostics().logScanResult(
      'ble-totals',
      '${_nuxDevices.length}|${_controllerDevices.length}',
      'BLE totals: amps=${_nuxDevices.length} '
      'controllers=${_controllerDevices.length}',
    );
  }

  void setAmpDeviceIdProvider(List<String> Function() provider) {
    bleController.setAmpDeviceIdProvider(provider);
  }

  void startScanning(bool manual) {
    if (!_granted) {
      MidiScanDiagnostics().log(
        'BLE',
        'startScanning(manual=$manual) ignored: permissions not granted',
      );
      return;
    }
    _manualScan = manual;
    MidiScanDiagnostics().log('BLE', 'startScanning manual=$manual');
    bleController.startScanning();
  }

  void stopScanning() {
    if (!_granted) {
      MidiScanDiagnostics()
          .log('BLE', 'stopScanning ignored: permissions not granted');
      return;
    }
    MidiScanDiagnostics().log('BLE', 'stopScanning requested');
    bleController.stopScanning();
  }

  Future<BLEConnection?> connectToDevice(BLEDevice device) async {
    if (!_granted) return null;
    return bleController.connectToDevice(device);
  }

  Future<void> disconnectDevice() async {
    if (!_granted) return;
    // The controller waits for the BLE backend to finish its teardown. This is
    // especially important for Windows GATT cleanup at application shutdown.
    await bleController.disconnectDevice();
  }

  StreamSubscription<List<int>> registerDataListener(
      Function(List<int>) listener) {
    return bleController.registerDataListener(listener);
  }

  void clearDataQueue() {
    bleController.clearDataQueue();
  }

  void onDataQueueEmpty(VoidCallback onEmpty) {
    bleController.onDataQueueEmpty(onEmpty);
  }

  void sendData(List<int> data) {
    if (!_granted) return;
    bleController.sendData(data);
  }

  void dispose() {
    bleController.dispose();
  }
}
