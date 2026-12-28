import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Searches `@` mention candidates for an existing chat.
final class SearchChatMentions {
  /// Creates a [SearchChatMentions] use case.
  const new(this._repository);

  final ChatRepository _repository;

  /// Searches files/folders (or attachments when the chat has no workspace)
  /// for chat [chatId] matching [query].
  Future<Result<ChatMentionsResponse>> call(
    String chatId, {
    String query = '',
  }) => _repository.searchMentions(chatId, query: query);
}
