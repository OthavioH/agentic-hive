import 'dart:convert';

import 'package:agentic_hive_backend/src/mcp/hive_mcp_socket_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

export 'package:agentic_hive_backend/src/mcp/hive_mcp_socket_client.dart'
    show BackendToolCallResponse;

/// Stateless Unix-domain-socket HTTP client used by `hive-mcp` (ADR 0011,
/// ADR 0015, ADR 0052).
///
/// Never opens TCP ports, never sends an `Origin` header, holds no state, and
/// performs no retry loops.
sealed class HiveMcpBackendClient {
  const new();

  /// Whether this client belongs to a running hive subagent process.
  bool get isSubagent => false;

  /// Forwards `report_result` to the backend (or rejects it outside runs).
  Future<BackendToolCallResponse> reportResult(Map<String, Object?> arguments);

  /// Forwards `ask_human` to the backend with no short HTTP timeout so it
  /// blocks cleanly until the human answers or the run/turn ends.
  Future<BackendToolCallResponse> askHuman(Map<String, Object?> arguments);

  /// Forwards a subagent tool call ([toolName]) to the backend.
  Future<BackendToolCallResponse> callSubagentTool(
    String toolName,
    Map<String, Object?> arguments,
  );
}

BackendToolCallResponse _unwrapMcpToolText(BackendToolCallResponse response) {
  if (response.isError) return response;
  try {
    final decoded = jsonDecode(response.message);
    if (decoded is Map<String, Object?>) {
      return BackendToolCallResponse(
        isError: false,
        message: McpToolCallResponse.fromJson(decoded).text,
      );
    }
  } on Object {
    // Keep raw body.
  }
  return response;
}

Duration? _subagentToolTimeout(String toolName) => switch (toolName) {
  // Wait and question tools never expire (ADR 0049, ADR 0052).
  'start_subagent' || 'wait_subagents' || 'message_parent' => null,
  'stop_subagent' => const Duration(seconds: 30),
  _ => const Duration(seconds: 30),
};

/// Backend client scoped to a workflow node attempt.
final class RunHiveMcpBackendClient extends HiveMcpBackendClient {
  /// Creates a client targeting [socketPath] for a single node attempt.
  const new({
    required this.socketPath,
    required this.runId,
    required this.nodeId,
    required this.attempt,
  });

  /// Path to the backend Unix domain socket.
  final String socketPath;

  /// Active run identifier.
  final String runId;

  /// Active node identifier.
  final String nodeId;

  /// 1-based node attempt number.
  final int attempt;

  HiveMcpSocketClient get _socket =>
      HiveMcpSocketClient(socketPath: socketPath);

  String get _basePath =>
      '/api/v1/internal/runs/${Uri.encodeComponent(runId)}'
      '/nodes/${Uri.encodeComponent(nodeId)}'
      '/attempts/$attempt';

  @override
  Future<BackendToolCallResponse> reportResult(
    Map<String, Object?> arguments,
  ) => _socket.postJson(
    '$_basePath/report-result',
    arguments,
    timeout: const Duration(seconds: 15),
  );

  @override
  Future<BackendToolCallResponse> askHuman(Map<String, Object?> arguments) =>
      _socket.postJson('$_basePath/ask-human', arguments);

  @override
  Future<BackendToolCallResponse> callSubagentTool(
    String toolName,
    Map<String, Object?> arguments,
  ) async => _unwrapMcpToolText(
    await _socket.postJson(
      '$_basePath/subagents/tools/${Uri.encodeComponent(toolName)}',
      arguments,
      timeout: _subagentToolTimeout(toolName),
    ),
  );
}

/// Backend client scoped to a chat session.
final class ChatHiveMcpBackendClient extends HiveMcpBackendClient {
  /// Creates a client targeting [socketPath] for [chatId].
  const new({required this.socketPath, required this.chatId});

  /// Path to the backend Unix domain socket.
  final String socketPath;

  /// Active chat identifier.
  final String chatId;

  HiveMcpSocketClient get _socket =>
      HiveMcpSocketClient(socketPath: socketPath);

  String get _basePath =>
      '/api/v1/internal/chats/${Uri.encodeComponent(chatId)}';

  @override
  Future<BackendToolCallResponse> reportResult(
    Map<String, Object?> arguments,
  ) async => const BackendToolCallResponse(
    isError: true,
    message:
        'Chats have no result contract: report_result is only available inside '
        'an Agentic Hive workflow run. Reply to the user in the chat instead.',
  );

  @override
  Future<BackendToolCallResponse> askHuman(Map<String, Object?> arguments) =>
      _socket.postJson('$_basePath/ask-human', arguments);

  @override
  Future<BackendToolCallResponse> callSubagentTool(
    String toolName,
    Map<String, Object?> arguments,
  ) async => _unwrapMcpToolText(
    await _socket.postJson(
      '$_basePath/subagents/tools/${Uri.encodeComponent(toolName)}',
      arguments,
      timeout: _subagentToolTimeout(toolName),
    ),
  );
}

/// Backend client scoped to a running hive subagent (ADR 0052).
final class SubagentHiveMcpBackendClient extends HiveMcpBackendClient {
  /// Creates a client targeting [socketPath] for [subagentId].
  const new({required this.socketPath, required this.subagentId});

  /// Path to the backend Unix domain socket.
  final String socketPath;

  /// Active subagent identifier.
  final String subagentId;

  @override
  bool get isSubagent => true;

  HiveMcpSocketClient get _socket =>
      HiveMcpSocketClient(socketPath: socketPath);

  @override
  Future<BackendToolCallResponse> reportResult(
    Map<String, Object?> arguments,
  ) async => const BackendToolCallResponse(
    isError: true,
    message:
        'Subagents do not use report_result. Call finish_subagent with your '
        'final answer instead.',
  );

  @override
  Future<BackendToolCallResponse> askHuman(
    Map<String, Object?> arguments,
  ) async => const BackendToolCallResponse(
    isError: true,
    message:
        'Subagents do not use ask_human. Use message_parent to ask your main '
        'agent a question instead.',
  );

  @override
  Future<BackendToolCallResponse> callSubagentTool(
    String toolName,
    Map<String, Object?> arguments,
  ) async => _unwrapMcpToolText(
    await _socket.postJson(
      '/api/v1/internal/subagents/${Uri.encodeComponent(subagentId)}'
      '/tools/${Uri.encodeComponent(toolName)}',
      arguments,
      timeout: _subagentToolTimeout(toolName),
    ),
  );
}
