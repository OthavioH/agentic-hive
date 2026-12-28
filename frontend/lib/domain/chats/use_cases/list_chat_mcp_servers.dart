import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists the MCP servers configured in a chat's harness.
final class ListChatMcpServers {
  /// Creates a [ListChatMcpServers] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case for [chatId].
  Future<Result<HarnessMcpServersResponse>> call(String chatId) =>
      _repository.listMcpServers(chatId);
}
