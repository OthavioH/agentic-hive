import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Updates harness, model, effort, agent, and permission settings of a chat.
final class UpdateChatSettings {
  /// Creates an [UpdateChatSettings] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<Chat>> call(String id, UpdateChatSettingsRequest request) =>
      _repository.updateSettings(id, request);
}
