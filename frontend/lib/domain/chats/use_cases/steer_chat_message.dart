import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Steers the running turn of a chat with a user message.
final class SteerChatMessage {
  /// Creates a [SteerChatMessage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatSteerResult>> call(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _repository.steerMessage(
    id,
    text,
    attachments: attachments,
    reviewCommentIds: reviewCommentIds,
  );
}
