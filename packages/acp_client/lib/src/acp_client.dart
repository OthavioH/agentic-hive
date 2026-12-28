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
  ///
  /// When [terminalOutputDelta] is true, declares
  /// `clientCapabilities._meta.terminal_output_delta` so adapters stream live
  /// terminal chunks. When [asyncTasks] is true, declares the JetBrains Air
  /// `asyncTasks` extension so adapters report background shells. With
  /// [compactionUpdates] the agent reports context compaction as
  /// [AcpCompactionReport]s instead of a tool call. With
  /// [elicitationForm] it advertises `clientCapabilities.elicitation.form` so
  /// the agent can send form requests.
  Future<AcpInitializeResult> initialize({
    required String clientName,
    required String clientVersion,
    bool terminalOutputDelta = false,
    bool asyncTasks = false,
    bool compactionUpdates = false,
    bool elicitationForm = false,
  }) async {
    final result = await _connection.sendRequest('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': {
        'fs': {'readTextFile': false, 'writeTextFile': false},
        'terminal': false,
        if (terminalOutputDelta || asyncTasks)
          '_meta': {
            if (terminalOutputDelta) 'terminal_output_delta': true,
            if (asyncTasks)
              'jetbrains': {
                'air': {
                  'version': 1,
                  'capabilities': ['asyncTasks'],
                },
              },
          },
        if (compactionUpdates) 'session': {'compaction': <String, Object?>{}},
        if (elicitationForm) 'elicitation': const {'form': <String, Object?>{}},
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
    final result = await _connection.sendRequest(
      'session/new',
      _sessionParams(cwd, mcpServers, additionalDirectories),
    );
    return _parse<AcpNewSessionResult>(
      'session/new',
      result,
      AcpNewSessionResult.fromJson,
    );
  }

  /// Sends `session/resume` to attach to an existing session.
  Future<AcpNewSessionResult> resumeSession({
    required String sessionId,
    required String cwd,
    List<AcpStdioMcpServer> mcpServers = const [],
    List<String> additionalDirectories = const [],
  }) => _reopenSession(
    'session/resume',
    sessionId: sessionId,
    cwd: cwd,
    mcpServers: mcpServers,
    additionalDirectories: additionalDirectories,
  );

  /// Sends `session/load` to load an existing session and replay its history.
  Future<AcpNewSessionResult> loadSession({
    required String sessionId,
    required String cwd,
    List<AcpStdioMcpServer> mcpServers = const [],
    List<String> additionalDirectories = const [],
  }) => _reopenSession(
    'session/load',
    sessionId: sessionId,
    cwd: cwd,
    mcpServers: mcpServers,
    additionalDirectories: additionalDirectories,
  );

  Future<AcpNewSessionResult> _reopenSession(
    String method, {
    required String sessionId,
    required String cwd,
    required List<AcpStdioMcpServer> mcpServers,
    required List<String> additionalDirectories,
  }) async {
    final result = await _connection.sendRequest(method, {
      'sessionId': sessionId,
      ..._sessionParams(cwd, mcpServers, additionalDirectories),
    });
    return _parse<AcpNewSessionResult>(
      method,
      result,
      (json) => AcpNewSessionResult.fromJson({'sessionId': sessionId, ...json}),
    );
  }

  static Map<String, Object?> _sessionParams(
    String cwd,
    List<AcpStdioMcpServer> mcpServers,
    List<String> additionalDirectories,
  ) => {
    'cwd': cwd,
    'mcpServers': [for (final server in mcpServers) server.toJson()],
    if (additionalDirectories.isNotEmpty)
      'additionalDirectories': additionalDirectories,
  };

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

  /// Sends a prompt of [text] and/or [content] blocks and waits for the turn
  /// to end. Throws [ArgumentError] when both are empty.
  Future<AcpPromptResult> prompt({
    required String sessionId,
    String? text,
    List<AcpContentBlock> content = const [],
  }) async {
    final blocks = [
      if (text != null) {'type': 'text', 'text': text},
      for (final block in content) block.toJson(),
    ];
    if (blocks.isEmpty) {
      throw ArgumentError('prompt needs text or content');
    }
    final result = await _connection.sendRequest('session/prompt', {
      'sessionId': sessionId,
      'prompt': blocks,
    });
    return _parse<AcpPromptResult>(
      'session/prompt',
      result,
      AcpPromptResult.fromJson,
    );
  }

  /// Sends `_session/steering` with `idleBehavior: "promptRequired"` so the
  /// message joins the running turn or reports
  /// [AcpSteeringOutcome.promptRequired] when the turn already ended.
  /// Throws [ArgumentError] when both [text] and [content] are empty.
  Future<AcpSteeringResult> steer({
    required String sessionId,
    String? text,
    List<AcpContentBlock> content = const [],
  }) async {
    final blocks = [
      if (text != null) {'type': 'text', 'text': text},
      for (final block in content) block.toJson(),
    ];
    if (blocks.isEmpty) {
      throw ArgumentError('steer needs text or content');
    }
    final result = await _connection.sendRequest('_session/steering', {
      'sessionId': sessionId,
      'prompt': blocks,
      '_meta': const <String, Object?>{
        'steering': <String, Object?>{'idleBehavior': 'promptRequired'},
      },
    });
    return _parse<AcpSteeringResult>(
      '_session/steering',
      result,
      AcpSteeringResult.fromJson,
    );
  }

  /// Asks the agent to cancel the running turn. This is a notification, so
  /// it has no reply.
  void cancel(String sessionId) {
    _connection.sendNotification('session/cancel', {'sessionId': sessionId});
  }

  /// Asks the agent to stop a running background async task via the
  /// `_session/async_task/stop` extension. Returns `true` when the adapter
  /// confirms the task was stopped, `false` otherwise.
  Future<bool> stopAsyncTask({
    required String sessionId,
    required String asyncTaskId,
  }) async {
    final result = await _connection.sendRequest('_session/async_task/stop', {
      'sessionId': sessionId,
      'asyncTaskId': asyncTaskId,
    });
    final json = _asResultMap('_session/async_task/stop', result);
    return json['stopped'] == true;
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
