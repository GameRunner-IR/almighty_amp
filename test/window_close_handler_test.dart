// Verifies that the Windows close handler always completes, waits at most for
// the configured BLE disconnect timeout, and never runs a disconnect twice
// for concurrent close requests.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almighty_amp/platform/window_close_handler.dart';

WindowCloseHandler _handler({
  required Future<void> Function() disconnect,
  Duration timeout = const Duration(milliseconds: 50),
}) {
  return WindowCloseHandler.forTesting(
    channel: const MethodChannel('test/window_close'),
    disconnect: disconnect,
    timeout: timeout,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('waits for disconnect to finish', () async {
    var completed = false;
    final handler = _handler(disconnect: () async {
      await Future.delayed(const Duration(milliseconds: 5));
      completed = true;
    });

    await handler.handleCloseRequest();

    expect(completed, isTrue);
  });

  test('timeout still allows the window to close', () async {
    final never = Completer<void>();
    final handler = _handler(disconnect: () => never.future);
    final stopwatch = Stopwatch()..start();

    await handler.handleCloseRequest();

    expect(stopwatch.elapsedMilliseconds, lessThan(1000));
    never.complete();
  });

  test('concurrent close requests share one disconnect', () async {
    var calls = 0;
    final gate = Completer<void>();
    final handler = _handler(disconnect: () {
      calls++;
      return gate.future;
    });

    final first = handler.handleCloseRequest();
    final second = handler.handleCloseRequest();
    await Future.delayed(Duration.zero);

    expect(calls, 1);
    gate.complete();
    await Future.wait([first, second]);
  });

  test('disconnect errors do not prevent close', () async {
    final handler = _handler(disconnect: () async {
      throw StateError('simulated disconnect failure');
    });

    await handler.handleCloseRequest();
  });
}
