import 'package:agentic_hive_shared/src/chats/chat_attachment.dart';
import 'package:agentic_hive_shared/src/chats/chat_review_comment.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_queue.freezed.dart';
part 'chat_queue.g.dart';

/// Why a chat's queue waits for the user to resume it.
enum ChatQueuePauseReason {
  /// The user stopped the turn.
  @JsonValue('stopped')
  stopped,

  /// The turn failed.
  @JsonValue('failed')
  failed,

  /// The backend restarted.
  @JsonValue('interrupted')
  interrupted,

  /// The next message could not start a turn.
  @JsonValue('notStarted')
  notStarted,
}

/// A message that waits to start the next turn.
@freezed
sealed class ChatQueuedMessage with _$ChatQueuedMessage {
  /// Creates a queued message.
  const factory({
    required String id,
    required String text,
    required DateTime createdAt,
    @Default(<ChatAttachment>[]) List<ChatAttachment> attachments,
    @Default(<ChatReviewComment>[]) List<ChatReviewComment> reviewComments,
  }) = _ChatQueuedMessage;

  /// Decodes a queued message; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatQueuedMessageFromJson);
}

/// The queued messages of a chat, in the order they start.
@freezed
sealed class ChatQueue with _$ChatQueue {
  /// Creates a queue.
  const factory({
    @Default(<ChatQueuedMessage>[]) List<ChatQueuedMessage> messages,

    /// Why the queue is paused, or null while it advances by itself.
    ChatQueuePauseReason? pauseReason,
  }) = _ChatQueue;

  /// Decodes a queue; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatQueueFromJson);
}

/// Request body for `PUT /api/v1/chats/:id/queue/:messageId`.
@freezed
sealed class EditQueuedMessageRequest with _$EditQueuedMessageRequest {
  /// Creates an edit-queued-message request.
  const factory({required String text}) = _EditQueuedMessageRequest;

  /// Decodes an edit-queued-message request; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$EditQueuedMessageRequestFromJson);
}

/// Request body for `PUT /api/v1/chats/:id/queue`.
@freezed
sealed class ReorderChatQueueRequest with _$ReorderChatQueueRequest {
  /// Creates a reorder-queue request with every message id in its new order.
  const factory({required List<String> messageIds}) = _ReorderChatQueueRequest;

  /// Decodes a reorder-queue request; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ReorderChatQueueRequestFromJson);
}
