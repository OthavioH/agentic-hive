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
      final sent1 = <WsEnvelope>[];
      final session1 = _FakeWsSession();
      final container1 = ProviderContainer.test(
        overrides: [
          ptyRepositoryProvider.overrideWith(
            (ref) => WsPtyRepository((envelope) async {
              sent1.add(envelope);
              return const Success(null);
            }),
          ),
          backendWebSocketSessionProvider.overrideWithValue(session1),
        ],
      );

      final subX = container1.listen(
        ptyTerminalControllerProvider('run-1', 'node-x', 1),
        (_, _) {},
      );
      final subY = container1.listen(
        ptyTerminalControllerProvider('run-1', 'node-y', 1),
        (_, _) {},
      );
      await pumpEventQueue();

      final idX = sent1
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-x',
          )
          .id;
      final idY = sent1
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-y',
          )
          .id;

      subX.close();
      subY.close();
      container1.dispose();
      await session1.close();

      final sent2 = <WsEnvelope>[];
      final session2 = _FakeWsSession();
      final container2 = ProviderContainer.test(
        overrides: [
          ptyRepositoryProvider.overrideWith(
            (ref) => WsPtyRepository((envelope) async {
              sent2.add(envelope);
              return const Success(null);
            }),
          ),
          backendWebSocketSessionProvider.overrideWithValue(session2),
        ],
      );
      addTearDown(() async {
        container2.dispose();
        await session2.close();
      });

      final subZ = container2.listen(
        ptyTerminalControllerProvider('run-1', 'node-z', 1),
        (_, _) {},
      );
      addTearDown(subZ.close);
      await pumpEventQueue();

      final idZ = sent2
          .firstWhere(
            (e) =>
                e.type == WsMessageType.ptySubscribe &&
                e.payload['nodeId'] == 'node-z',
          )
          .id;

      expect(<String>{idX, idY, idZ}, hasLength(3));
      final tokenX = idX.split('-').first;
      final tokenY = idY.split('-').first;
      final tokenZ = idZ.split('-').first;
      expect(<String>{tokenX, tokenY, tokenZ}, hasLength(3));
    },
  );
}
