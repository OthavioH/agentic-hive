import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the full file content (or binary metadata) for one file in a chat's
/// folder.
final class GetChatReviewFile {
  /// Creates a [GetChatReviewFile] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Loads the full content of [path] inside [chatId]'s folder.
  Future<Result<ChatReviewFileContent>> call(
    String chatId, {
    required String path,
  }) => _repository.getReviewFileContent(chatId, path: path);
}
