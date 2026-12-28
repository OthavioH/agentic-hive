import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Searches `@` mention candidates for a New Chat draft before a chat exists.
final class SearchWorkspaceMentions {
  /// Creates a [SearchWorkspaceMentions] use case.
  const new(this._repository);

  final ChatRepository _repository;

  /// Searches files/folders in [workspaceId] (or [worktreeId] when set)
  /// matching [query].
  Future<Result<ChatMentionsResponse>> call({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  }) => _repository.searchWorkspaceMentions(
    workspaceId: workspaceId,
    worktreeId: worktreeId,
    query: query,
  );
}
