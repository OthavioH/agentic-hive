import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Retries the latest failed turn of a chat.
final class RetryChatTurn {
  /// Creates a [RetryChatTurn] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatTurn>> call(String id, String turnId) =>
      _repository.retryTurn(id, turnId);
}
