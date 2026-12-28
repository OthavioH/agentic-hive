import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Discards one file's uncommitted changes in a chat's folder.
final class DiscardChatReviewFile {
  /// Creates a [DiscardChatReviewFile] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Discards the changes of [path] (and [oldPath] when renamed).
  Future<Result<ChatReviewDiscardResult>> call(
    String chatId, {
    required String path,
    String? oldPath,
  }) => _repository.discardReviewFile(chatId, path: path, oldPath: oldPath);
}
