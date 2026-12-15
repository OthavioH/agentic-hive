import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists chats, optionally filtered to a workspace.
final class ListChats {
  /// Creates a [ListChats] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<List<Chat>>> call({String? workspaceId}) =>
      _repository.listChats(workspaceId: workspaceId);
}
