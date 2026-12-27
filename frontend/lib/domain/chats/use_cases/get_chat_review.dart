import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the review panel file summary for a chat's folder.
final class GetChatReview {
  /// Creates a [GetChatReview] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Loads changed files in [chatId] under [source].
  Future<Result<ChatReviewSummary>> call(
    String chatId, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) => _repository.getReview(chatId, source: source);
}
