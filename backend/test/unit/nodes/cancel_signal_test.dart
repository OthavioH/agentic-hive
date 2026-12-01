import 'dart:async';

import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:test/test.dart';

void main() {
  test('request runs every handler once and waits for all of them', () async {
    final signal = CancelSignal();
    final first = Completer<void>();
    var calls = 0;
    signal
      ..onCancel(() {
        calls++;
        return first.future;
      })
      ..onCancel(() async => calls++);
    expect(signal.isRequested, isFalse);

    var done = false;
    final requested = signal.request().then((_) => done = true);
    await pumpEventQueue();
    expect(signal.isRequested, isTrue);
    expect(done, isFalse);

    first.complete();
    await requested;
    await signal.request();
    expect(calls, 2);
  });

  test('an unregistered handler is not called', () async {
    final signal = CancelSignal();
    var calls = 0;
    final unregister = signal.onCancel(() async => calls++);

    unregister();
    await signal.request();

    expect(calls, 0);
  });

  test('a handler registered after the request runs at once', () async {
    final signal = CancelSignal();
    await signal.request();
    var calls = 0;

    signal.onCancel(() async => calls++);

    expect(calls, 1);
  });
}
