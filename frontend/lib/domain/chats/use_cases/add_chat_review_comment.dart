import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Adds an unsent review comment to a chat.
final class AddChatReviewComment {
  /// Creates a [AddChatReviewComment] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatReviewComment>> call(
    String chatId,
    CreateChatReviewCommentRequest request,
  ) => _repository.addReviewComment(chatId, request);
}
