import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the unified diff (or binary metadata) for one file in a chat's
/// review panel.
final class GetChatReviewDiff {
  /// Creates a [GetChatReviewDiff] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Loads the diff for [path] (and optional [oldPath] for renames) in
  /// [chatId] under [source].
  Future<Result<ChatReviewFileDiff>> call(
    String chatId, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) => _repository.getReviewFileDiff(
    chatId,
    path: path,
    oldPath: oldPath,
    source: source,
  );
}
