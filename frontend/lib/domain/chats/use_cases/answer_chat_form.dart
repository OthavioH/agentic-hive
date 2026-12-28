import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Submits or dismisses a pending form in a chat.
final class AnswerChatForm {
  /// Creates an [AnswerChatForm] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<void>> call(
    String id,
    String formId,
    AnswerChatFormRequest request,
  ) => _repository.answerForm(id, formId, request);
}
