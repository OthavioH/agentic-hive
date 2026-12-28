import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Resumes the paused message queue of a chat.
final class ResumeChatQueue {
  /// Creates a [ResumeChatQueue] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatQueue>> call(String id) => _repository.resumeQueue(id);
}
