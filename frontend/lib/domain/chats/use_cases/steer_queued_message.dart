import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Turns a queued message into a steer of the running turn.
final class SteerQueuedMessage {
  /// Creates a [SteerQueuedMessage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatSteerResult>> call(String id, String messageId) =>
      _repository.steerQueuedMessage(id, messageId);
}
