import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches default new-chat settings for a workspace or global scope.
final class GetChatPreset {
  /// Creates a [GetChatPreset] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatPreset>> call({String? workspaceId}) =>
      _repository.getPreset(workspaceId: workspaceId);
}
