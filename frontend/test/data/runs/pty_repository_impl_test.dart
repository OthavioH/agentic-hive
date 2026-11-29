import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/runs/pty_repository_impl.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/presentation/runs/controllers/pty_terminal_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeWsSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();
  bool _closed = false;

  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    protocolVersion: wsProtocolVersion,
    serverVersion: '0.1.0',
  );

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => _closed;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async => const Success(null);

  @override
  Future<void> close([int? code, String? reason]) async {
    _closed = true;
    if (!_done.isCompleted) _done.complete();
    await _messages.close();
  }
}

void main() {
  test('WsPtyRepository formats request ids with caller prefix, kind, and '
      'per-instance sequence', () async {
    final sent = <WsEnvelope>[];
    final repo = WsPtyRepository((envelope) async {
      sent.add(envelope);
      return const Success(null);
    });

    await repo.subscribe(
      runId: 'run-1',
      nodeId: 'node-1',
      attempt: 1,
      requestIdPrefix: 'ptyA',
    );
    await repo.unsubscribe(
      runId: 'run-1',
      nodeId: 'node-1',
      attempt: 1,
      requestIdPrefix: 'ptyA',
    );
    await repo.sendInput(
      runId: 'run-1',
      nodeId: 'node-1',
      attempt: 1,
      bytes: const <int>[65],
      requestIdPrefix: 'ptyA',
    );
    await repo.resize(
      runId: 'run-1',
      nodeId: 'node-1',
      attempt: 1,
      cols: 80,
      rows: 24,
      requestIdPrefix: 'ptyA',
    );

    expect(sent, hasLength(4));
    expect(sent[0].id, 'ptyA-sub-1');
    expect(sent[0].type, WsMessageType.ptySubscribe);
    expect(sent[1].id, 'ptyA-unsub-2');
    expect(sent[1].type, WsMessageType.ptyUnsubscribe);
    expect(sent[2].id, 'ptyA-in-3');
    expect(sent[2].type, WsMessageType.ptyInput);
    expect(sent[3].id, 'ptyA-resize-4');
    expect(sent[3].type, WsMessageType.ptyResize);
  });

  test(
    'controller ids never collide even after WsPtyRepository is recreated',
    () async {
      final sent = <WsEnvelope>[];
      var repoBuilds = 0;
      final session = _FakeWsSession();
      final container = ProviderContainer.test(
        overrides: [
          ptyRepositoryProvider.overrideWith((ref) {
            repoBuilds++;
            return WsPtyRepository((envelope) async {
              sent.add(envelope);
              return const Success(null);
            });
          }),
          backendWebSocketSessionProvider.overrideWithValue(session),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await session.close();
      });

      final subX = container.listen(
        ptyTerminalControllerProvider('run-1', 'node-x', 1),
        (_, _) {},
      );
      final subY = container.listen(
        ptyTerminalControllerProvider('run-1', 'node-y', 1),
        (_, _) {},
      );
      await pumpEventQueue();

      final idX = sent
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-x',
          )
          .id;
      final idY = sent
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-y',
          )
          .id;

      // Close both controllers and invalidate the auto-dispose repository so
      // mounting Z constructs a fresh WsPtyRepository whose _nextId restarts.
      subX.close();
      subY.close();
      container.invalidate(ptyRepositoryProvider);
      await pumpEventQueue();

      final subZ = container.listen(
        ptyTerminalControllerProvider('run-1', 'node-z', 1),
        (_, _) {},
      );
      addTearDown(subZ.close);
      await pumpEventQueue();

      final idZ = sent
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-z',
          )
          .id;

      expect(repoBuilds, greaterThanOrEqualTo(2));
      expect(<String>{idX, idY, idZ}, hasLength(3));
      final tokenX = idX.split('-').first;
      final tokenY = idY.split('-').first;
      final tokenZ = idZ.split('-').first;
      expect(<String>{tokenX, tokenY, tokenZ}, hasLength(3));
    },
  );
}
