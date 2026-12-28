import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Requests stopping a running background shell in a chat.
final class StopChatBackgroundShell {
  /// Creates the use case with [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Stops background shell [shellId] in chat [chatId].
  Future<Result<ChatBackgroundShell>> call(String chatId, String shellId) =>
      _repository.stopBackgroundShell(chatId, shellId);
}
