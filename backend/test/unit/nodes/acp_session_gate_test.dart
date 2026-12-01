import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:test/test.dart';

void main() {
  group('AcpSessionGate', () {
    test(
      'first acquire completes immediately; second waits for release',
      () async {
        final gate = AcpSessionGate();

        final releaseFirst = await gate.acquire();
        expect(releaseFirst, isNotNull);

        var secondCompleted = false;
        final secondFuture = gate.acquire().then((release) {
          secondCompleted = true;
          return release;
        });
        await pumpEventQueue();
        expect(secondCompleted, isFalse);

        releaseFirst!();
        final releaseSecond = await secondFuture;
        expect(secondCompleted, isTrue);
        expect(releaseSecond, isNotNull);
        releaseSecond!();
      },
    );

    test('grants queued waiters in strict FIFO order', () async {
      final gate = AcpSessionGate();
      final order = <String>[];

      final release0 = (await gate.acquire())!;
      final f1 = gate.acquire().then((r) {
        order.add('A');
        return r!;
      });
      final f2 = gate.acquire().then((r) {
        order.add('B');
        return r!;
      });
      final f3 = gate.acquire().then((r) {
        order.add('C');
        return r!;
      });
      await pumpEventQueue();
      expect(order, isEmpty);

      release0();
      final r1 = await f1;
      await pumpEventQueue();
      expect(order, const <String>['A']);

      r1();
      final r2 = await f2;
      await pumpEventQueue();
      expect(order, const <String>['A', 'B']);

      r2();
      final r3 = await f3;
      expect(order, const <String>['A', 'B', 'C']);
      r3();
    });

    test('calls onQueued only when waiting', () async {
      final gate = AcpSessionGate();
      var queuedCalls = 0;

      final release1 = (await gate.acquire(onQueued: () => queuedCalls++))!;
      expect(queuedCalls, 0);

      final future2 = gate.acquire(onQueued: () => queuedCalls++);
      await pumpEventQueue();
      expect(queuedCalls, 1);

      release1();
      (await future2)!();
    });

    test(
      'cancel while queued returns null and skips cancelled waiter',
      () async {
        final gate = AcpSessionGate();
        final signal = CancelSignal();
        final release0 = (await gate.acquire())!;

        final cancelledFuture = gate.acquire(cancelSignal: signal);
        final nextFuture = gate.acquire();
        await pumpEventQueue();

        await signal.request();
        expect(await cancelledFuture, isNull);

        release0();
        final releaseNext = await nextFuture;
        expect(releaseNext, isNotNull);
        releaseNext!();

        // Gate is free again.
        final releaseAfter = await gate.acquire();
        expect(releaseAfter, isNotNull);
        releaseAfter!();
      },
    );

    test('already-requested cancelSignal while queued returns null and leaves '
        'no entry in queue', () async {
      final gate = AcpSessionGate();
      final signal = CancelSignal();
      await signal.request();

      final release0 = (await gate.acquire())!;
      final cancelled = await gate.acquire(cancelSignal: signal);
      expect(cancelled, isNull);

      // Releasing slot 0 leaves the gate free (no stuck waiter).
      release0();
      var acquiredImmediately = false;
      final immediateFuture = gate.acquire().then((r) {
        acquiredImmediately = true;
        return r;
      });
      await pumpEventQueue();
      expect(acquiredImmediately, isTrue);
      (await immediateFuture)!();
    });

    test('release is idempotent and does not free next owner slot', () async {
      final gate = AcpSessionGate();
      final release1 = (await gate.acquire())!;
      final f2 = gate.acquire();
      await pumpEventQueue();

      release1();
      final release2 = (await f2)!;
      // Calling release1 again must not free release2's slot.
      release1();

      var thirdCompleted = false;
      final f3 = gate.acquire().then((r) {
        thirdCompleted = true;
        return r;
      });
      await pumpEventQueue();
      expect(thirdCompleted, isFalse);

      release2();
      (await f3)!();
    });
  });
}
