import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackendClient implements BackendClient {
  final List<({String path, Duration? timeout})> getCalls =
      <({String path, Duration? timeout})>[];
  final List<({String path, JsonMap? body, Duration? timeout})> postCalls =
      <({String path, JsonMap? body, Duration? timeout})>[];
  Result<JsonMap> nextGetResult = const FailureResult(NetworkFailure('unused'));
  Result<JsonMap> nextPostResult = const FailureResult(
    NetworkFailure('unused'),
  );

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
  Future<Result<JsonMap>> getJson(String path, {Duration? timeout}) async {
    getCalls.add((path: path, timeout: timeout));
    return nextGetResult;
  }

  @override
  Future<Result<JsonMap>> postJson(
    String path, {
    JsonMap? body,
    Duration? timeout,
  }) async {
    postCalls.add((path: path, body: body, timeout: timeout));
    return nextPostResult;
  }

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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

  group('UsageLimitsRepositoryImpl.read', () {
    test('sends no custom timeout override', () async {
      final client = _FakeBackendClient()
        ..nextGetResult = const Success<JsonMap>(<String, Object?>{
          'harnesses': <Object?>[],
        });
      final repo = UsageLimitsRepositoryImpl(client);

      final result = await repo.read(refresh: false);

      expect(result, isA<Success<HarnessUsageReport>>());
      expect(client.getCalls, <({String path, Duration? timeout})>[
        (path: '/api/v1/harnesses/usage?refresh=false', timeout: null),
      ]);
    });
  });

  group('UsageLimitsRepositoryImpl.refreshHarness', () {
    test(
      'posts to /api/v1/harnesses/<id>/usage/refresh and parses report',
      () async {
        const report = HarnessUsageReport(
          harnesses: <HarnessUsage>[],
          anyRefreshing: true,
        );
        final client = _FakeBackendClient()
          ..nextPostResult = Success<JsonMap>(report.toJson());
        final repo = UsageLimitsRepositoryImpl(client);

        final result = await repo.refreshHarness(HarnessId.codex);

        expect(
          result,
          isA<Success<HarnessUsageReport>>().having(
            (s) => s.value,
            'value',
            report,
          ),
        );
        expect(
          client.postCalls,
          <({String path, JsonMap? body, Duration? timeout})>[
            (
              path: '/api/v1/harnesses/codex/usage/refresh',
              body: null,
              timeout: null,
            ),
          ],
        );
      },
    );
  });

  group('UsageLimitsRepositoryImpl.watchUsageUpdates', () {
    test(
      'parses usage.updated, ignores other types, and skips malformed frames',
      () async {
        final ws = StreamController<WsEnvelope>.broadcast();
        addTearDown(ws.close);

        final repo = UsageLimitsRepositoryImpl(
          _FakeBackendClient(),
          wsMessages: ws.stream,
        );

        final received = <HarnessUsageReport>[];
        final sub = repo.watchUsageUpdates().listen(received.add);
        addTearDown(sub.cancel);

        const valid = HarnessUsageReport(
          harnesses: <HarnessUsage>[],
          anyRefreshing: true,
        );

        ws
          ..add(const WsEnvelope(type: WsMessageType.serverHello, id: '1'))
          ..add(
            const WsEnvelope(
              type: WsMessageType.usageUpdated,
              id: '2',
              payload: <String, Object?>{'harnesses': 'invalid'},
            ),
          )
          ..add(
            WsEnvelope(
              type: WsMessageType.usageUpdated,
              id: '3',
              payload: valid.toJson(),
            ),
          );

        await pumpEventQueue();
        expect(received, <HarnessUsageReport>[valid]);
      },
    );
  });
}
