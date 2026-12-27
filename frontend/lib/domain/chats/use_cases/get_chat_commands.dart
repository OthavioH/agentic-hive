import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists available slash commands for an existing chat.
final class GetChatCommands {
  /// Creates a [GetChatCommands] use case.
  const new(this._repository);

  final ChatRepository _repository;

  /// Fetches available slash commands for chat [chatId].
  Future<Result<List<ChatAvailableCommand>>> call(String chatId) =>
      _repository.getCommands(chatId);
}
