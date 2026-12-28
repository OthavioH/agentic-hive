import 'package:agentic_hive_shared/src/chats/chat.dart';
import 'package:agentic_hive_shared/src/chats/chat_attachment.dart';
import 'package:agentic_hive_shared/src/chats/chat_background_shell.dart';
import 'package:agentic_hive_shared/src/chats/chat_block.dart';
import 'package:agentic_hive_shared/src/chats/chat_queue.dart';
import 'package:agentic_hive_shared/src/chats/chat_review_comment.dart';
import 'package:agentic_hive_shared/src/chats/chat_turn.dart';
import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/runs/run_dtos.dart';
import 'package:agentic_hive_shared/src/subagents/subagent.dart';
import 'package:agentic_hive_shared/src/ws/chat_event_payload.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_dtos.freezed.dart';
part 'chat_dtos.g.dart';

/// Request body for `POST /api/v1/chats`.
@freezed
sealed class CreateChatRequest with _$CreateChatRequest {
  /// Creates a create-chat request.
  const factory({
    String? workspaceId,
    RunTarget? target,
    HarnessId? harnessId,
    String? model,
    String? effort,
    String? agentId,
    bool? fullPermissions,
  }) = _CreateChatRequest;

  /// Decodes a create-chat request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$CreateChatRequestFromJson);
}

/// Request body for `PATCH /api/v1/chats/:id`.
@freezed
sealed class RenameChatRequest with _$RenameChatRequest {
  /// Creates a rename-chat request.
  const factory({required String title}) = _RenameChatRequest;

  /// Decodes a rename-chat request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$RenameChatRequestFromJson);
}

/// Request body for `PUT /api/v1/chats/:id/settings`.
@freezed
sealed class UpdateChatSettingsRequest with _$UpdateChatSettingsRequest {
  /// Creates an update-chat-settings request.
  const factory({
    required HarnessId harnessId,
    required bool fullPermissions,
    String? model,
    String? effort,
    String? agentId,
  }) = _UpdateChatSettingsRequest;

  /// Decodes an update-chat-settings request; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$UpdateChatSettingsRequestFromJson);
}

/// Response body for `GET /api/v1/chats/preset`.
@freezed
sealed class ChatPreset with _$ChatPreset {
  /// Creates a chat preset.
  const factory({
    required bool fullPermissions,
    HarnessId? harnessId,
    String? model,
    String? effort,
    String? agentId,
  }) = _ChatPreset;

  /// Decodes a chat preset; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatPresetFromJson);
}

/// Response body for `GET /api/v1/chats`.
@freezed
sealed class ChatListResponse with _$ChatListResponse {
  /// Creates a chat list response.
  const factory({required List<Chat> items}) = _ChatListResponse;

  /// Decodes a chat list response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatListResponseFromJson);
}

/// Response body for `GET /api/v1/chats/:id`.
@freezed
sealed class ChatDetail with _$ChatDetail {
  /// Creates a chat detail response.
  const factory({
    required Chat chat,
    required List<ChatTurn> turns,
    required List<ChatBlock> blocks,
    required List<ChatAttachment> attachments,
    @Default(<ChatEventPayload>[]) List<ChatEventPayload> pendingRequests,
    @Default(<ChatBackgroundShell>[])
    List<ChatBackgroundShell> backgroundShells,
    @Default(<Subagent>[]) List<Subagent> subagents,
    @Default(ChatQueue()) ChatQueue queue,
    @Default(<ChatReviewComment>[]) List<ChatReviewComment> reviewComments,
    @Default(false) bool steeringSupported,
  }) = _ChatDetail;

  /// Decodes a chat detail response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatDetailFromJson);
}

/// Request body for `POST /api/v1/chats/:id/messages`.
@freezed
sealed class SendChatMessageRequest with _$SendChatMessageRequest {
  /// Creates a send-chat-message request.
  const factory({
    @Default('') String text,
    @Default(<ChatAttachmentPayload>[]) List<ChatAttachmentPayload> attachments,
    @Default(<String>[]) List<String> reviewCommentIds,
  }) = _SendChatMessageRequest;

  /// Decodes a send-chat-message request; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SendChatMessageRequestFromJson);
}

/// Outcome of a steer request (`POST /api/v1/chats/:id/steer` or
/// `POST /api/v1/chats/:id/queue/:messageId/steer`).
enum ChatSteerOutcome {
  /// The message joined the running turn.
  @JsonValue('steered')
  steered,

  /// No running turn accepted the steer, so the message was queued (and
  /// started a new turn when the chat was idle).
  @JsonValue('queued')
  queued,
}

/// Response body for `POST /api/v1/chats/:id/steer` and
/// `POST /api/v1/chats/:id/queue/:messageId/steer`.
@freezed
sealed class ChatSteerResult with _$ChatSteerResult {
  /// Creates a steer result.
  const factory({
    required ChatSteerOutcome outcome,
    ChatBlockUserMessage? block,
    ChatQueue? queue,
  }) = _ChatSteerResult;

  /// Decodes a steer result; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatSteerResultFromJson);
}

/// Request body for `POST /api/v1/chats/:id/permissions/:requestId/answer`.
@freezed
sealed class AnswerChatPermissionRequest with _$AnswerChatPermissionRequest {
  /// Creates an answer-chat-permission request.
  const factory({required String optionId}) = _AnswerChatPermissionRequest;

  /// Decodes an answer-chat-permission request; throws a [FormatException] on
  /// a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$AnswerChatPermissionRequestFromJson);
}

/// Request body for `POST /api/v1/chats/:id/questions/:questionId/answer`.
@freezed
sealed class AnswerChatQuestionRequest with _$AnswerChatQuestionRequest {
  /// Creates an answer-chat-question request.
  const factory({required List<String> answers}) = _AnswerChatQuestionRequest;

  /// Decodes an answer-chat-question request; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$AnswerChatQuestionRequestFromJson);
}
