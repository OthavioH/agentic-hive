import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Reports whether a chat is currently viewed by the user.
final class SetChatPresence {
  /// Creates a [SetChatPresence] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<void> call(String chatId, {required bool viewed}) =>
      _repository.setViewed(chatId, viewed: viewed);
}
