import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'harnesses_remote_data_source.g.dart';

/// Remote data source for harness endpoints and WebSocket status updates.
abstract interface class HarnessesRemoteDataSource {
  /// Calls `GET /api/v1/harnesses`.
  Future<Result<HarnessListResponse>> getHarnesses();

  /// Calls `POST /api/v1/harnesses/refresh`.
  Future<Result<HarnessListResponse>> refreshAll();

  /// Calls `POST /api/v1/harnesses/:id/refresh`.
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id);

  /// Calls `POST /api/v1/harnesses/:id/mcp/install`.
  Future<Result<HarnessInfo>> installMcp(HarnessId id);

  /// Calls `POST /api/v1/harnesses/:id/skill/install`.
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  });

  /// Calls `DELETE /api/v1/harnesses/:id/skill`.
  Future<Result<HarnessInfo>> removeSkill(HarnessId id);

  /// Calls `GET /api/v1/harnesses/:id/mcp/servers`.
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id);

  /// Calls `POST /api/v1/harnesses/:id/mcp/servers`.
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  );

  /// Calls `PUT /api/v1/harnesses/:id/mcp/servers/:name`.
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  );

  /// Calls `DELETE /api/v1/harnesses/:id/mcp/servers/:name`.
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  );

  /// Calls `GET /api/v1/harnesses/:id/mcp/sign-in`.
  Future<Result<HarnessMcpSignInListResponse>> listMcpSignInStates(
    HarnessId id,
  );

  /// Calls `POST /api/v1/harnesses/:id/mcp/servers/:name/sign-in`.
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  });

  /// Calls `POST /api/v1/harnesses/:id/mcp/servers/:name/sign-in/cancel`.
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  );

  /// Stream of [HarnessInfo] updates parsed from `harness.status_updated`
  /// WebSocket messages.
  Stream<HarnessInfo> watchHarnessUpdates();

  /// Stream of [McpSignInState] updates parsed from
  /// `harness.mcp_sign_in_updated` WebSocket messages.
  Stream<McpSignInState> watchMcpSignInUpdates();
}

/// Default [HarnessesRemoteDataSource] backed by [BackendClient] and
/// [WsEnvelope] messages.
final class HarnessesRemoteDataSourceImpl implements HarnessesRemoteDataSource {
  /// Creates a [HarnessesRemoteDataSourceImpl].
  const new({required this._client, required this._wsMessages});

  final BackendClient _client;
  final Stream<WsEnvelope> _wsMessages;

  @override
  Future<Result<HarnessListResponse>> getHarnesses() => _decodeJsonResult(
    _client.getJson('/api/v1/harnesses'),
    HarnessListResponse.fromJson,
  );

  @override
  Future<Result<HarnessListResponse>> refreshAll() => _decodeJsonResult(
    _client.postJson('/api/v1/harnesses/refresh'),
    HarnessListResponse.fromJson,
  );

  @override
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id) => _decodeJsonResult(
    _client.postJson('/api/v1/harnesses/${id.wireName}/refresh'),
    HarnessInfo.fromJson,
  );

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) => _decodeJsonResult(
    _client.postJson('/api/v1/harnesses/${id.wireName}/mcp/install'),
    HarnessInfo.fromJson,
  );

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  }) => _decodeJsonResult(
    _client.postJson(
      '/api/v1/harnesses/${id.wireName}/skill/install'
      '?overwriteModified=$overwriteModified',
    ),
    HarnessInfo.fromJson,
    mapConflict: true,
  );

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) => _decodeJsonResult(
    _client.sendJsonRequest('DELETE', '/api/v1/harnesses/${id.wireName}/skill'),
    HarnessInfo.fromJson,
    mapConflict: true,
  );

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id) =>
      _decodeJsonResult(
        _client.getJson('/api/v1/harnesses/${id.wireName}/mcp/servers'),
        HarnessMcpConfigListResponse.fromJson,
        mapSemanticErrors: true,
      );

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) => _decodeJsonResult(
    _client.postJson(
      '/api/v1/harnesses/${id.wireName}/mcp/servers',
      body: request.toJson(),
    ),
    HarnessMcpConfigListResponse.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) => _decodeJsonResult(
    _client.putJson(
      '/api/v1/harnesses/${id.wireName}/mcp/servers/'
      '${Uri.encodeComponent(serverName)}',
      request.toJson(),
    ),
    HarnessMcpConfigListResponse.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) => _decodeJsonResult(
    _client.sendJsonRequest(
      'DELETE',
      '/api/v1/harnesses/${id.wireName}/mcp/servers/'
          '${Uri.encodeComponent(serverName)}',
    ),
    HarnessMcpConfigListResponse.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Future<Result<HarnessMcpSignInListResponse>> listMcpSignInStates(
    HarnessId id,
  ) => _decodeJsonResult(
    _client.getJson('/api/v1/harnesses/${id.wireName}/mcp/sign-in'),
    HarnessMcpSignInListResponse.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) => _decodeJsonResult(
    _client.postJson(
      '/api/v1/harnesses/${id.wireName}/mcp/servers/'
      '${Uri.encodeComponent(serverName)}/sign-in',
      body: chatId == null
          ? null
          : StartMcpSignInRequest(chatId: chatId).toJson(),
    ),
    McpSignInState.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) => _decodeJsonResult(
    _client.postJson(
      '/api/v1/harnesses/${id.wireName}/mcp/servers/'
      '${Uri.encodeComponent(serverName)}/sign-in/cancel',
    ),
    McpSignInState.fromJson,
    mapSemanticErrors: true,
  );

  @override
  Stream<HarnessInfo> watchHarnessUpdates() => _wsMessages
      .where((envelope) => envelope.type == WsMessageType.harnessStatusUpdated)
      .transform(
        StreamTransformer<WsEnvelope, HarnessInfo>.fromHandlers(
          handleData: (envelope, sink) {
            try {
              final payload = HarnessStatusUpdatedPayload.fromJson(
                envelope.payload,
              );
              sink.add(payload.harness);
            } on FormatException {
              // Ignore malformed update frames without breaking the stream.
            }
          },
        ),
      );

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => _wsMessages
      .where((envelope) => envelope.type == WsMessageType.mcpSignInUpdated)
      .transform(
        StreamTransformer<WsEnvelope, McpSignInState>.fromHandlers(
          handleData: (envelope, sink) {
            try {
              sink.add(McpSignInState.fromJson(envelope.payload));
            } on FormatException {
              // Ignore malformed update frames without breaking the stream.
            }
          },
        ),
      );

  Future<Result<T>> _decodeJsonResult<T>(
    Future<Result<JsonMap>> request,
    T Function(JsonMap json) fromJson, {
    bool mapConflict = false,
    bool mapSemanticErrors = false,
  }) async {
    final result = await request;
    return switch (result) {
      FailureResult<JsonMap>(:final failure) => FailureResult<T>(
        mapSemanticErrors
            ? _mapSemanticError(failure)
            : mapConflict
            ? _mapConflictIfNeeded(failure)
            : failure,
      ),
      Success<JsonMap>(:final value) => _parse(value, fromJson),
    };
  }

  Failure _mapSemanticError(Failure failure) {
    if (failure case BackendFailure(
      :final message,
      :final code,
      :final statusCode,
    )) {
      if (statusCode == HttpStatus.conflict || code == ApiErrorCode.conflict) {
        return ConflictFailure(message);
      }
      if (statusCode == HttpStatus.badRequest ||
          code == ApiErrorCode.badRequest) {
        return ValidationFailure(message);
      }
      if (statusCode == HttpStatus.notFound || code == ApiErrorCode.notFound) {
        return NotFoundFailure(message);
      }
    }
    return failure;
  }

  Failure _mapConflictIfNeeded(Failure failure) {
    if (failure
        case BackendFailure(:final message, :final code, :final statusCode)
        when statusCode == HttpStatus.conflict ||
            code == ApiErrorCode.conflict) {
      return ConflictFailure(message);
    }
    return failure;
  }

  Result<T> _parse<T>(JsonMap json, T Function(JsonMap json) fromJson) {
    try {
      return Success<T>(fromJson(json));
    } on FormatException catch (error) {
      return FailureResult<T>(
        BackendFailure('Malformed harness payload: ${error.message}'),
      );
    }
  }
}

/// Provides the [HarnessesRemoteDataSource] wired to [backendClientProvider]
/// and the active WebSocket session.
@riverpod
HarnessesRemoteDataSource harnessesRemoteDataSource(Ref ref) {
  final client = ref.watch(backendClientProvider);
  final session = ref.watch(backendWebSocketSessionProvider);
  return HarnessesRemoteDataSourceImpl(
    client: client,
    wsMessages: session?.messages ?? const Stream<WsEnvelope>.empty(),
  );
}
