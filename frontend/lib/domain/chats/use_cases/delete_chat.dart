import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';

/// Deletes a chat and its history.
final class DeleteChat {
  /// Creates a [DeleteChat] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<void>> call(String id) => _repository.deleteChat(id);
}
