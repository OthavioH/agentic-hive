import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Changes the order of the queued messages of a chat.
final class ReorderChatQueue {
  /// Creates a [ReorderChatQueue] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatQueue>> call(String id, List<String> messageIds) =>
      _repository.reorderQueue(id, messageIds);
}
