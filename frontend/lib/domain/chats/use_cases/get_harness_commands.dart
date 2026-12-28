import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Lists available slash commands for a harness before a chat is created.
final class GetHarnessCommands {
  /// Creates a [GetHarnessCommands] use case.
  const new(this._repository);

  final ChatRepository _repository;

  /// Fetches available slash commands for [harnessId] in [workspaceId] (or
  /// global scope when `null`).
  Future<Result<List<ChatAvailableCommand>>> call(
    HarnessId harnessId, {
    String? workspaceId,
  }) => _repository.getHarnessCommands(harnessId, workspaceId: workspaceId);
}
