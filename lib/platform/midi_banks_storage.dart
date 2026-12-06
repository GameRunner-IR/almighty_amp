// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../bluetooth/NuxDeviceControl.dart';
import '../midi/controllers/ControllerHotkey.dart';
import '../midi/controllers/MidiController.dart';
import 'platformUtils.dart';
import 'presetsStorage.dart';

class MidiBanksStorage extends ChangeNotifier {
  static final MidiBanksStorage _instance = MidiBanksStorage._();
  factory MidiBanksStorage() => _instance;
  MidiBanksStorage._();

  static const _fileName = 'midi_banks.json';
  static const _version = 1;
  final Uuid _uuid = const Uuid();

  File? _file;
  bool _ready = false;
  bool enabled = false;
  final Map<String, String> _selectedBankByDevice = <String, String>{};
  final List<Map<String, dynamic>> banks = <Map<String, dynamic>>[];

  Future<void> init() async {
    if (_ready && _file != null) return;
    try {
      final dir = await PlatformUtils.getAppDataDirectory();
      if (dir != null) {
        _file = File(path.join(dir.path, _fileName));
        await _load();
        return;
      }
    } catch (e) {
      debugPrint('[MIDI-BANKS] init error: $e');
    }
    _ready = true;
  }

  Future<void> _load() async {
    try {
      if (_file != null && await _file!.exists()) {
        final raw = await _file!.readAsString();
        final data = json.decode(raw);
        if (data is Map<String, dynamic>) {
          enabled = data['enabled'] == true;
          final sel = data['selectedBankByDevice'];
          if (sel is Map) {
            _selectedBankByDevice.clear();
            sel.forEach((k, v) {
              if (k is String && v is String) _selectedBankByDevice[k] = v;
            });
          }
          final b = data['banks'];
          banks.clear();
          if (b is List) {
            for (final item in b) {
              if (item is Map) {
                banks.add(_normalizeBank(Map<String, dynamic>.from(item)));
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[MIDI-BANKS] load error: $e');
    }
    _ready = true;
    notifyListeners();
  }

  Map<String, dynamic> _normalizeBank(Map<String, dynamic> bank) {
    bank['id'] ??= _uuid.v4();
    bank['name'] ??= 'Bank';
    bank['productId'] ??= '';
    final mappings = <Map<String, dynamic>>[];
    final raw = bank['mappings'];
    if (raw is List) {
      for (final m in raw) {
        if (m is Map) {
          final mm = Map<String, dynamic>.from(m);
          mm['controllerId'] ??= '';
          mm['controllerName'] ??= '';
          mm['hotkeyCode'] ??= 0;
          mm['hotkeyName'] ??= '';
          mm['presetUuid'] ??= '';
          mm['presetName'] ??= '';
          mappings.add(mm);
        }
      }
    }
    bank['mappings'] = mappings;
    return bank;
  }

  Future<void> _ensureFile() async {
    if (_file != null) return;
    try {
      final dir = await PlatformUtils.getAppDataDirectory();
      if (dir != null) {
        _file = File(path.join(dir.path, _fileName));
      }
    } catch (e) {
      debugPrint('[MIDI-BANKS] file resolve error: $e');
    }
  }

  Future<void> _save() async {
    try {
      await _ensureFile();
      final data = <String, dynamic>{
        'version': _version,
        'enabled': enabled,
        'selectedBankByDevice': _selectedBankByDevice,
        'banks': banks,
      };
      if (_file != null) {
        await _file!.writeAsString(json.encode(data));
      } else {
        debugPrint('[MIDI-BANKS] save skipped: no file path');
      }
    } catch (e) {
      debugPrint('[MIDI-BANKS] save error: $e');
    }
    notifyListeners();
  }

  Future<void> waitLoading() async {
    for (int i = 0; i < 20; i++) {
      if (_ready) break;
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  List<Map<String, dynamic>> banksForDevice(String productId) {
    return banks.where((b) => b['productId'] == productId).toList();
  }

  String? selectedBankIdForDevice(String productId) {
    return _selectedBankByDevice[productId];
  }

  Map<String, dynamic>? selectedBankForDevice(String productId) {
    final id = _selectedBankByDevice[productId];
    if (id == null) return null;
    for (final b in banks) {
      if (b['id'] == id && b['productId'] == productId) return b;
    }
    return null;
  }

  void setEnabled(bool value) {
    enabled = value;
    _save();
  }

  void selectBankForDevice(String productId, String? bankId) {
    if (bankId == null) {
      _selectedBankByDevice.remove(productId);
    } else {
      _selectedBankByDevice[productId] = bankId;
    }
    _save();
  }

  Map<String, dynamic> createBank(
      {required String name, required String productId}) {
    final bank = <String, dynamic>{
      'id': _uuid.v4(),
      'name': name,
      'productId': productId,
      'mappings': <Map<String, dynamic>>[],
    };
    banks.add(bank);
    _selectedBankByDevice[productId] = bank['id'] as String;
    _save();
    return bank;
  }

  void deleteBank(String bankId) {
    banks.removeWhere((b) => b['id'] == bankId);
    _selectedBankByDevice.removeWhere((_, v) => v == bankId);
    _save();
  }

  void renameBank(String bankId, String name) {
    for (final b in banks) {
      if (b['id'] == bankId) {
        b['name'] = name;
        _save();
        return;
      }
    }
  }

  void upsertMapping(String bankId, Map<String, dynamic> mapping) {
    final bank = _bankById(bankId);
    if (bank == null) return;
    final mappings = (bank['mappings'] as List).cast<Map<String, dynamic>>();
    mappings.removeWhere((m) =>
        m['controllerId'] == mapping['controllerId'] &&
        m['hotkeyCode'] == mapping['hotkeyCode']);
    mappings.add(mapping);
    _save();
  }

  void removeMapping(String bankId, String controllerId, int hotkeyCode) {
    final bank = _bankById(bankId);
    if (bank == null) return;
    final mappings = (bank['mappings'] as List).cast<Map<String, dynamic>>();
    mappings.removeWhere((m) =>
        m['controllerId'] == controllerId && m['hotkeyCode'] == hotkeyCode);
    _save();
  }

  Map<String, dynamic>? _bankById(String bankId) {
    for (final b in banks) {
      if (b['id'] == bankId) return b;
    }
    return null;
  }

  List<Map<String, dynamic>> missingPresetsForBank(Map<String, dynamic> bank) {
    final missing = <Map<String, dynamic>>[];
    final mappings = (bank['mappings'] as List).cast<Map<String, dynamic>>();
    for (final m in mappings) {
      final uuid = m['presetUuid']?.toString() ?? '';
      if (uuid.isEmpty) {
        missing.add(m);
        continue;
      }
      final preset = PresetsStorage().findPresetByUuid(uuid);
      if (preset == null) missing.add(m);
    }
    return missing;
  }

  /// Returns true if the hotkey was handled by MIDI banks (including intentional no-op).
  bool handleHotkey(
      MidiController ctrl, int code, ControllerHotkey? hk, int? sliderValue) {
    if (!enabled) return false;
    final device = NuxDeviceControl.instance().device;
    final bank = selectedBankForDevice(device.productStringId);
    if (bank == null) return false;

    final mappings = (bank['mappings'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic>? mapping;
    for (final m in mappings) {
      if (m['controllerId'] != ctrl.id) continue;
      final mCode = (m['hotkeyCode'] as num?)?.toInt();
      if (mCode == null) continue;
      if ((hk != null && mCode == hk.hotkeyCode) || mCode == code) {
        mapping = m;
        break;
      }
      // Fallback for CC/value-byte differences.
      if ((mCode & 0xffffff00) == (code & 0xffffff00)) {
        mapping = m;
        break;
      }
    }
    if (mapping == null) return false;

    final uuid = mapping['presetUuid']?.toString() ?? '';
    if (uuid.isEmpty) return true; // mapping exists but invalid -> no-op
    final preset = PresetsStorage().findPresetByUuid(uuid);
    if (preset == null) {
      debugPrint('[MIDI-BANKS] Missing preset for mapping: $uuid');
      return true; // missing preset -> no-op
    }
    if (!device.isPresetSupported(preset)) {
      debugPrint('[MIDI-BANKS] Preset not supported by current device: $uuid');
      return true;
    }
    device.presetFromJson(preset, null);
    return true;
  }
}
