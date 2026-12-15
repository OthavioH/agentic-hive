import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Creates a new chat.
final class CreateChat {
  /// Creates a [CreateChat] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<Chat>> call(CreateChatRequest request) =>
      _repository.createChat(request);
}
