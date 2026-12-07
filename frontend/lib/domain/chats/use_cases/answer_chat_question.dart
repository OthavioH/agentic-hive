import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Answers a pending question in a chat.
final class AnswerChatQuestion {
  /// Creates an [AnswerChatQuestion] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<void>> call(
    String id,
    String questionId,
    List<String> answers,
  ) => _repository.answerQuestion(id, questionId, answers);
}
