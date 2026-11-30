import 'dart:convert';

import 'package:pocketbase/pocketbase.dart';

import '../../platform/simpleSharedPrefs.dart';

class CustomAuthStore extends AuthStore {
  final String key;
  final dynamic Function(String key, dynamic defaultValue) _getValue;
  final void Function(String key, dynamic value) _setValue;
  final void Function(String key) _remove;

  CustomAuthStore({
    this.key = "pb_auth",
    dynamic Function(String key, dynamic defaultValue)? getValue,
    void Function(String key, dynamic value)? setValue,
    void Function(String key)? remove,
  }) : _getValue = getValue ?? ((k, d) => SharedPrefs().getValue(k, d)),
       _setValue = setValue ?? ((k, v) => SharedPrefs().setValue(k, v)),
       _remove = remove ?? ((k) => SharedPrefs().remove(k)) {
    final String? raw = _getValue(key, null) as String?;

    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      final token = (decoded as Map<String, dynamic>)["token"] as String? ?? "";
      // Keep the historical "model" key so sessions written by the 0.16 build
      // (and by the 0.26 AsyncAuthStore) continue to restore unchanged.
      final record = RecordModel.fromJson(
        decoded["model"] as Map<String, dynamic>? ?? {},
      );

      save(token, record);
    }
  }

  @override
  void save(String newToken, RecordModel? newRecord) {
    super.save(newToken, newRecord);

    final encoded = jsonEncode(<String, dynamic>{
      "token": newToken,
      "model": newRecord,
    });

    _setValue(key, encoded);
  }

  @override
  void clear() {
    super.clear();

    _remove(key);
  }
}
