import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Deletes an unsent review comment of a chat.
final class DeleteChatReviewComment {
  /// Creates a [DeleteChatReviewComment] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<void>> call(String chatId, String commentId) =>
      _repository.deleteReviewComment(chatId, commentId);
}
