import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Renames a chat.
final class RenameChat {
  /// Creates a [RenameChat] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<Chat>> call(String id, String title) =>
      _repository.renameChat(id, title);
}
