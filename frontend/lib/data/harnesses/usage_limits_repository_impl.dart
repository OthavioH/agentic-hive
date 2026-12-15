import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'usage_limits_repository_impl.g.dart';

/// [UsageLimitsRepository] backed by `GET /api/v1/harnesses/usage`,
/// `POST /api/v1/harnesses/<id>/usage/refresh`, and `usage.updated` /
/// `usage.threshold_crossed` WebSocket events.
final class UsageLimitsRepositoryImpl implements UsageLimitsRepository {
  /// Creates a [UsageLimitsRepositoryImpl].
  const new(
    this._client, {
    this._wsMessages = const Stream<WsEnvelope>.empty(),
  });

  final BackendClient _client;
  final Stream<WsEnvelope> _wsMessages;

  @override
  Future<Result<HarnessUsageReport>> read({required bool refresh}) async {
    final result = await _client.getJson(
      '/api/v1/harnesses/usage?refresh=$refresh',
    );
    return _parseReportResult(result);
  }

  @override
  Future<Result<HarnessUsageReport>> refreshHarness(HarnessId id) async {
    final result = await _client.postJson(
      '/api/v1/harnesses/${id.wireName}/usage/refresh',
    );
    return _parseReportResult(result);
  }

  @override
  Stream<HarnessUsageReport> watchUsageUpdates() =>
      _watchWsFrames(WsMessageType.usageUpdated, HarnessUsageReport.fromJson);

  @override
  Stream<UsageLimitThresholdCrossed> watchThresholdCrossings() =>
      _watchWsFrames(
        WsMessageType.usageLimitThresholdCrossed,
        UsageLimitThresholdCrossed.fromJson,
      );

  Stream<T> _watchWsFrames<T>(String type, T Function(JsonMap) fromJson) =>
      _wsMessages
          .where((envelope) => envelope.type == type)
          .transform(
            StreamTransformer<WsEnvelope, T>.fromHandlers(
              handleData: (envelope, sink) {
                try {
                  sink.add(fromJson(envelope.payload));
                } on FormatException {
                  // Ignore malformed frames without breaking the stream.
                }
              },
            ),
          );

  Result<HarnessUsageReport> _parseReportResult(Result<JsonMap> result) =>
      switch (result) {
        FailureResult<JsonMap>(:final failure) =>
          FailureResult<HarnessUsageReport>(failure),
        Success<JsonMap>(:final value) => _parse(value),
      };

  Result<HarnessUsageReport> _parse(JsonMap json) {
    try {
      return Success<HarnessUsageReport>(HarnessUsageReport.fromJson(json));
    } on FormatException catch (error) {
      return FailureResult<HarnessUsageReport>(
        BackendFailure('Malformed usage limits payload: ${error.message}'),
      );
    }
  }
}

/// Provides the [UsageLimitsRepository] wired to [backendClientProvider] and
/// the active WebSocket session.
@Riverpod(keepAlive: true)
UsageLimitsRepository usageLimitsRepository(Ref ref) {
  final client = ref.watch(backendClientProvider);
  final session = ref.watch(backendWebSocketSessionProvider);
  return UsageLimitsRepositoryImpl(
    client,
    wsMessages: session?.messages ?? const Stream<WsEnvelope>.empty(),
  );
}
