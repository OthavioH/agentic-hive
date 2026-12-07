import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches full metadata, turns, blocks, and attachments for a chat.
final class GetChat {
  /// Creates a [GetChat] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatDetail>> call(String id) => _repository.getChat(id);
}
