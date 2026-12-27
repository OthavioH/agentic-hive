import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Replaces the text of a queued message.
final class EditQueuedMessage {
  /// Creates an [EditQueuedMessage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatQueue>> call(String id, String messageId, String text) =>
      _repository.editQueuedMessage(id, messageId, text);
}
