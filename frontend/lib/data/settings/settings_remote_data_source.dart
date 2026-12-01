import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'settings_remote_data_source.g.dart';

/// Remote data source for `/api/v1/settings` and `settings.updated` WebSocket
/// events.
abstract interface class SettingsRemoteDataSource {
  /// Calls `GET /api/v1/settings`.
  Future<Result<AppSettings>> getSettings();

  /// Calls `PUT /api/v1/settings`.
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request);

  /// Calls `GET /api/v1/settings/execution`.
  Future<Result<ExecutionSettings>> getExecutionSettings();

  /// Calls `PUT /api/v1/settings/execution`; null fields are omitted.
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  );

  /// Stream of [AppSettings] emitted by `settings.updated` WebSocket messages.
  Stream<AppSettings> watchSettingsUpdates();
}

/// Default [SettingsRemoteDataSource] backed by [BackendClient] and
/// [WsEnvelope] messages.
final class SettingsRemoteDataSourceImpl implements SettingsRemoteDataSource {
  /// Creates a [SettingsRemoteDataSourceImpl].
  const new({required this._client, required this._wsMessages});

  static const String _settingsPath = '/api/v1/settings';
  static const String _executionPath = '/api/v1/settings/execution';

  final BackendClient _client;
  final Stream<WsEnvelope> _wsMessages;

  @override
  Future<Result<AppSettings>> getSettings() => _decode(
    _client.sendJsonRequest('GET', _settingsPath),
    AppSettings.fromJson,
    'settings',
  );

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      _decode(
        _client.sendJsonRequest('PUT', _settingsPath, body: request.toJson()),
        AppSettings.fromJson,
        'settings',
      );

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() => _decode(
    _client.sendJsonRequest('GET', _executionPath),
    ExecutionSettings.fromJson,
    'execution settings',
  );

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) => _decode(
    _client.sendJsonRequest('PUT', _executionPath, body: settings.toJson()),
    ExecutionSettings.fromJson,
    'execution settings',
  );

  @override
  Stream<AppSettings> watchSettingsUpdates() => _wsMessages
      .where((envelope) => envelope.type == WsMessageType.settingsUpdated)
      .transform(
        StreamTransformer<WsEnvelope, AppSettings>.fromHandlers(
          handleData: (envelope, sink) {
            try {
              final payload = SettingsUpdatedPayload.fromJson(envelope.payload);
              sink.add(payload.settings);
            } on FormatException {
              // Ignore malformed update frames without breaking the stream.
            }
          },
        ),
      );

  Future<Result<T>> _decode<T>(
    Future<Result<JsonMap>> request,
    T Function(JsonMap json) fromJson,
    String payloadName,
  ) async {
    final result = await request;
    switch (result) {
      case FailureResult<JsonMap>(:final failure):
        return FailureResult<T>(failure);
      case Success<JsonMap>(:final value):
        try {
          return Success<T>(fromJson(value));
        } on FormatException catch (error) {
          return FailureResult<T>(
            BackendFailure('Malformed $payloadName payload: ${error.message}'),
          );
        }
    }
  }
}

/// Provides the [SettingsRemoteDataSource] wired to [backendClientProvider]
/// and the active WebSocket session.
@riverpod
SettingsRemoteDataSource settingsRemoteDataSource(Ref ref) {
  final client = ref.watch(backendClientProvider);
  final session = ref.watch(backendWebSocketSessionProvider);
  return SettingsRemoteDataSourceImpl(
    client: client,
    wsMessages: session?.messages ?? const Stream<WsEnvelope>.empty(),
  );
}
