import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Sends a user message to a chat.
final class SendChatMessage {
  /// Creates a [SendChatMessage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatTurn>> call(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _repository.sendMessage(
    id,
    text,
    attachments: attachments,
    reviewCommentIds: reviewCommentIds,
  );
}
