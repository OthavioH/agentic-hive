import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Answers a pending permission request in a chat.
final class AnswerChatPermission {
  /// Creates an [AnswerChatPermission] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<void>> call(String id, String requestId, String optionId) =>
      _repository.answerPermission(id, requestId, optionId);
}
