// Focused regression coverage for the PocketBase 0.16 -> 0.26 AuthStore
// migration. Verifies that legacy stored sessions still restore through
// AuthStore.record and that save/clear continue to persist under the original
// "pb_auth" key.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/modules/cloud/customAuthStore.dart';
import 'package:pocketbase/pocketbase.dart';

String _tokenWithExpiry(DateTime expiry) {
  final payload = base64UrlEncode(
    utf8.encode(
      jsonEncode(<String, dynamic>{
        'exp': expiry.millisecondsSinceEpoch ~/ 1000,
      }),
    ),
  );
  return 'header.$payload.signature';
}

void main() {
  test('restores a legacy model payload into AuthStore.record', () {
    final prefs = <String, dynamic>{
      'pb_auth': jsonEncode(<String, dynamic>{
        'token': _tokenWithExpiry(DateTime.now().add(const Duration(hours: 1))),
        'model': <String, dynamic>{'id': 'user-1', 'email': 'user@example.com'},
      }),
    };

    final store = CustomAuthStore(
      getValue: (key, fallback) => prefs[key] ?? fallback,
      setValue: (key, value) => prefs[key] = value,
      remove: (key) => prefs.remove(key),
    );

    expect(store.token, isNotEmpty);
    expect(store.isValid, isTrue);
    expect(store.record?.id, 'user-1');
    expect(store.record?.get<String>('email'), 'user@example.com');
  });

  test('saves and clears auth state using the legacy model key', () async {
    final prefs = <String, dynamic>{};
    final store = CustomAuthStore(
      getValue: (key, fallback) => prefs[key] ?? fallback,
      setValue: (key, value) => prefs[key] = value,
      remove: (key) => prefs.remove(key),
    );

    final events = <AuthStoreEvent>[];
    final subscription = store.onChange.listen(events.add);
    addTearDown(subscription.cancel);

    final token = _tokenWithExpiry(
      DateTime.now().add(const Duration(hours: 1)),
    );
    store.save(
      token,
      RecordModel(<String, dynamic>{
        'id': 'user-2',
        'email': 'new@example.com',
      }),
    );

    expect(store.token, token);
    expect(store.record?.id, 'user-2');

    final stored =
        jsonDecode(prefs['pb_auth'] as String) as Map<String, dynamic>;
    expect(stored['token'], token);
    expect((stored['model'] as Map<String, dynamic>)['id'], 'user-2');

    // onChange is a broadcast stream, so let the event dispatch before
    // asserting on it.
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(1));
    expect(events.single.record?.id, 'user-2');

    store.clear();

    expect(store.token, isEmpty);
    expect(store.record, isNull);
    expect(prefs.containsKey('pb_auth'), isFalse);
  });
}
