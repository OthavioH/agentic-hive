import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Requests stopping the active turn of a chat.
final class StopChatTurn {
  /// Creates a [StopChatTurn] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatTurn>> call(String id) => _repository.stopTurn(id);
}
