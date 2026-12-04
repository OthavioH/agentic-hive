import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackendClient implements BackendClient {
  @override
  Future<Result<StatusResponse>> checkStatus() async =>
      const FailureResult(NetworkFailure('unused'));

  @override
  Future<Result<BackendWebSocketSession>> connectWebSocket() async =>
      const FailureResult(NetworkFailure('unused'));

  @override
  Future<Result<ShutdownResponse>> shutdown({required bool force}) async =>
      const Success(ShutdownResponse());

  @override
  Future<Result<JsonMap>> getJson(String path, {Duration? timeout}) async =>
      const FailureResult(NetworkFailure('unused'));

  @override
  Future<Result<JsonMap>> postJson(
    String path, {
    JsonMap? body,
    Duration? timeout,
  }) async => const FailureResult(NetworkFailure('unused'));

  @override
  Future<Result<JsonMap>> putJson(String path, JsonMap body) async =>
      const FailureResult(NetworkFailure('unused'));

  @override
  Future<Result<void>> delete(String path) async => const Success<void>(null);

  @override
  Future<Result<JsonMap>> sendJsonRequest(
    String method,
    String path, {
    JsonMap? body,
  }) async => const FailureResult(NetworkFailure('unused'));

  @override
  Future<void> close() async {}
}

void main() {
  group('UsageLimitsRepositoryImpl.watchThresholdCrossings', () {
    test(
      'ignores unrelated and malformed frames and emits valid crossing',
      () async {
        final ws = StreamController<WsEnvelope>.broadcast();
        addTearDown(ws.close);

        final repo = UsageLimitsRepositoryImpl(
          _FakeBackendClient(),
          wsMessages: ws.stream,
        );

        final received = <UsageLimitThresholdCrossed>[];
        final sub = repo.watchThresholdCrossings().listen(received.add);
        addTearDown(sub.cancel);

        final valid = UsageLimitThresholdCrossed(
          harnessId: HarnessId.claudeCode,
          windowId: 'five_hour',
          durationMinutes: 300,
          threshold: 90,
          usedFraction: 0.93,
          resetsAt: DateTime.utc(2026, 12, 4, 15),
        );

        ws
          ..add(const WsEnvelope(type: WsMessageType.serverHello, id: '1'))
          ..add(
            const WsEnvelope(
              type: WsMessageType.usageLimitThresholdCrossed,
              id: '2',
              payload: <String, Object?>{'invalid': true},
            ),
          )
          ..add(
            WsEnvelope(
              type: WsMessageType.usageLimitThresholdCrossed,
              id: '3',
              payload: valid.toJson(),
            ),
          );

        await pumpEventQueue();
        expect(received, <UsageLimitThresholdCrossed>[valid]);
      },
    );
  });
}
