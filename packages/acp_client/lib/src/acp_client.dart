import 'dart:async';

import 'package:acp_client/src/acp_types.dart';
import 'package:acp_client/src/json_rpc.dart';

/// Answers a request from the agent. Every request gets exactly one answer:
/// return the result map, or throw. A throw becomes an error reply, and
/// throwing [AcpRpcError.methodNotFoundCode] answers an unknown method.
typedef AcpAgentRequestHandler = FutureOr<Map<String, Object?>> Function(
  AcpAgentRequest request,
);

/// A client for one ACP agent process, over any pair of byte streams.
///
/// Subscribe to [updates] and [rawLines] before calling [initialize]:
/// broadcast streams drop events that have no listener.
final class AcpClient {
  /// Starts reading [input] right away. [onAgentRequest] answers requests
  /// from the agent.
  new({
    required Stream<List<int>> input,
    required StreamSink<List<int>> output,
    required AcpAgentRequestHandler onAgentRequest,
  }) {
    _connection = JsonRpcConnection(
      input: input,
      output: output,
      onRequest: (method, params) =>
          onAgentRequest(AcpAgentRequest.fromJsonRpc(method, params)),
      onNotification: _onNotification,
    );
  }

  final StreamController<AcpSessionUpdate> _updates =
      StreamController<AcpSessionUpdate>.broadcast();
  late final JsonRpcConnection _connection;

  /// Typed `session/update` notifications from the agent.
  Stream<AcpSessionUpdate> get updates => _updates.stream;

  /// Every line in both directions, for logs.
  Stream<AcpRawLine> get rawLines => _connection.rawLines;

  /// Completes when the agent's output ends or the client is closed.
  Future<void> get done => _connection.done;

  /// Closes the connection and [updates]. Leaves the output sink open.
  Future<void> close() async {
    await _connection.close();
    await _updates.close();
  }

  /// Sends `initialize` with protocol version 1. The client offers no file
  /// system or terminal access.
  Future<AcpInitializeResult> initialize({
    required String clientName,
    required String clientVersion,
  }) async {
    final result = await _connection.sendRequest('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': {
        'fs': {'readTextFile': false, 'writeTextFile': false},
        'terminal': false,
      },
      'clientInfo': {'name': clientName, 'version': clientVersion},
    });
    return _parse<AcpInitializeResult>(
      'initialize',
      result,
      AcpInitializeResult.fromJson,
    );
  }

  /// Sends `session/new`. Omits `additionalDirectories` when the list is
  /// empty.
  Future<AcpNewSessionResult> newSession({
    required String cwd,
    List<AcpStdioMcpServer> mcpServers = const [],
    List<String> additionalDirectories = const [],
  }) async {
    final result = await _connection.sendRequest('session/new', {
      'cwd': cwd,
      'mcpServers': [for (final server in mcpServers) server.toJson()],
      if (additionalDirectories.isNotEmpty)
        'additionalDirectories': additionalDirectories,
    });
    return _parse<AcpNewSessionResult>(
      'session/new',
      result,
      AcpNewSessionResult.fromJson,
    );
  }

  /// Sets one config option. Returns the options the agent now reports.
  Future<List<AcpConfigOption>> setConfigOption({
    required String sessionId,
    required String configId,
    required String value,
  }) async {
    final result = await _connection.sendRequest('session/set_config_option', {
      'sessionId': sessionId,
      'configId': configId,
      'value': value,
      'type': 'id',
    });
    final json = _asResultMap('session/set_config_option', result);
    return AcpConfigOption.listFromJson(json['configOptions']);
  }

  /// Sends one text prompt and waits for the turn to end.
  Future<AcpPromptResult> prompt({
    required String sessionId,
    required String text,
  }) async {
    final result = await _connection.sendRequest('session/prompt', {
      'sessionId': sessionId,
      'prompt': [
        {'type': 'text', 'text': text},
      ],
    });
    return _parse<AcpPromptResult>(
      'session/prompt',
      result,
      AcpPromptResult.fromJson,
    );
  }

  /// Asks the agent to cancel the running turn. This is a notification, so
  /// it has no reply.
  void cancel(String sessionId) {
    _connection.sendNotification('session/cancel', {'sessionId': sessionId});
  }

  void _onNotification(String method, Map<String, Object?> params) {
    if (method == 'session/update' && !_updates.isClosed) {
      _updates.add(AcpSessionUpdate.fromParams(params));
    }
  }

  static Map<String, Object?> _asResultMap(String method, Object? result) {
    if (result is Map<String, Object?>) return result;
    throw AcpRpcError(
      AcpRpcError.internalErrorCode,
      'Malformed $method response',
      result,
    );
  }

  static T _parse<T>(
    String method,
    Object? result,
    T? Function(Map<String, Object?> json) fromJson,
  ) {
    final parsed = fromJson(_asResultMap(method, result));
    if (parsed == null) {
      throw AcpRpcError(
        AcpRpcError.internalErrorCode,
        'Malformed $method response',
        result,
      );
    }
    return parsed;
  }
}
