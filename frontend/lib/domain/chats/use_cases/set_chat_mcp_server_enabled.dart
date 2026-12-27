import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Enables or disables one MCP server in a chat's harness configuration.
final class SetChatMcpServerEnabled {
  /// Creates a [SetChatMcpServerEnabled] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case for [serverName] in [chatId].
  Future<Result<HarnessMcpServersResponse>> call(
    String chatId,
    String serverName, {
    required bool enabled,
  }) => _repository.setMcpServerEnabled(chatId, serverName, enabled: enabled);
}
