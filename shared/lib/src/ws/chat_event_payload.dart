import 'package:agentic_hive_shared/src/chats/chat_attachment.dart';
import 'package:agentic_hive_shared/src/chats/chat_background_shell.dart';
import 'package:agentic_hive_shared/src/chats/chat_block.dart';
import 'package:agentic_hive_shared/src/chats/chat_command.dart';
import 'package:agentic_hive_shared/src/chats/chat_context_usage.dart';
import 'package:agentic_hive_shared/src/chats/chat_form.dart';
import 'package:agentic_hive_shared/src/chats/chat_queue.dart';
import 'package:agentic_hive_shared/src/chats/chat_review_comment.dart';
import 'package:agentic_hive_shared/src/chats/chat_turn.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/pauses/question.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_event_payload.freezed.dart';
part 'chat_event_payload.g.dart';

/// One option offered in a chat permission request.
@freezed
sealed class ChatPermissionOption with _$ChatPermissionOption {
  /// Creates a chat permission option.
  const factory({
    required String optionId,
    required String name,
    required String kind,
  }) = _ChatPermissionOption;

  /// Decodes a chat permission option; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatPermissionOptionFromJson);
}

/// Payload of a `chat.event` WebSocket message.
@Freezed(unionKey: 'type')
sealed class ChatEventPayload with _$ChatEventPayload {
  /// A new turn has started.
  const factory turnStarted({required String chatId, required ChatTurn turn}) =
      ChatEventTurnStarted;

  /// An incremental markdown delta for an agent message block.
  const factory markdownDelta({
    required String chatId,
    required String turnId,
    required String blockId,
    required String text,
  }) = ChatEventMarkdownDelta;

  /// An incremental text delta for a thought block.
  const factory thinkingDelta({
    required String chatId,
    required String turnId,
    required String blockId,
    required String text,
  }) = ChatEventThinkingDelta;

  /// A timeline block was inserted or updated.
  const factory blockUpserted({
    required String chatId,
    required ChatBlock block,
    @Default(<ChatAttachment>[]) List<ChatAttachment> attachments,
  }) = ChatEventBlockUpserted;

  /// A turn has finished.
  const factory turnFinished({
    required String chatId,
    required ChatTurn turn,
    @Default(false) bool usageLimitReached,
  }) = ChatEventTurnFinished;

  /// The harness requested permission for a tool call.
  const factory permissionRequested({
    required String chatId,
    required String turnId,
    required String requestId,
    required String toolTitle,
    required List<ChatPermissionOption> options,
    @Default('other') String toolKind,
    String? details,
    String? subagentId,
    String? subagentName,
  }) = ChatEventPermissionRequested;

  /// A pending permission request was resolved.
  const factory permissionResolved({
    required String chatId,
    required String requestId,
    String? optionId,
  }) = ChatEventPermissionResolved;

  /// The harness asked the human one or more questions.
  const factory questionRequested({
    required String chatId,
    required String turnId,
    required String questionId,
    required List<Question> questions,
  }) = ChatEventQuestionRequested;

  /// A pending question was resolved.
  const factory questionResolved({
    required String chatId,
    required String questionId,
  }) = ChatEventQuestionResolved;

  /// An MCP server or harness asked the user to fill in a form.
  const factory formRequested({
    required String chatId,
    required String turnId,
    required String formId,
    required String message,
    required List<ChatFormField> fields,
    String? description,
  }) = ChatEventFormRequested;

  /// A pending form request was resolved.
  const factory formResolved({required String chatId, required String formId}) =
      ChatEventFormResolved;

  /// The harness reported updated context or turn token usage, or usage was
  /// cleared when switching harness or agent.
  const factory contextUsageUpdated({
    required String chatId,
    ChatContextUsage? contextUsage,
  }) = ChatEventContextUsageUpdated;

  /// The harness updated the slash commands available in this chat.
  const factory availableCommandsUpdated({
    required String chatId,
    required List<ChatAvailableCommand> commands,
  }) = ChatEventAvailableCommandsUpdated;

  /// The queued messages, their order or the pause changed; [queue] is the
  /// whole new state.
  const factory queueUpdated({
    required String chatId,
    required ChatQueue queue,
  }) = ChatEventQueueUpdated;

  /// Whether the live session of [chatId] supports steering the running turn.
  const factory steeringSupportChanged({
    required String chatId,
    required bool supported,
  }) = ChatEventSteeringSupportChanged;

  /// Files in the chat's folder changed so an open review panel can refresh.
  const factory reviewChanged({required String chatId}) =
      ChatEventReviewChanged;

  /// Unsent review comments of [chatId] changed; [comments] is the full list.
  const factory reviewCommentsUpdated({
    required String chatId,
    required List<ChatReviewComment> comments,
  }) = ChatEventReviewCommentsUpdated;

  /// A background shell was started, updated, or finished.
  const factory backgroundShellUpserted({
    required String chatId,
    required ChatBackgroundShell shell,
  }) = ChatEventBackgroundShellUpserted;

  /// Incremental plain-text output appended to a running background shell.
  const factory backgroundShellOutputDelta({
    required String chatId,
    required String shellId,
    required String text,
  }) = ChatEventBackgroundShellOutputDelta;

  /// Decodes a chat event payload; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatEventPayloadFromJson);
}
