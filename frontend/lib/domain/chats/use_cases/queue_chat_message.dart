import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Queues a user message to send when the turns before it end.
final class QueueChatMessage {
  /// Creates a [QueueChatMessage] use case backed by [_repository].
  const new(this._repository);

  final ChatRepository _repository;

  /// Executes the use case.
  Future<Result<ChatQueue>> call(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _repository.queueMessage(
    id,
    text,
    attachments: attachments,
    reviewCommentIds: reviewCommentIds,
  );
}
