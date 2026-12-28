import 'package:agentic_hive_shared/src/chats/chat_form.dart';
import 'package:agentic_hive_shared/src/chats/chat_review_comment.dart';
import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_block.freezed.dart';
part 'chat_block.g.dart';

/// Status of an item in a chat plan block.
enum ChatPlanItemStatus {
  /// Not started yet.
  @JsonValue('pending')
  pending,

  /// Currently being worked on.
  @JsonValue('in_progress')
  inProgress,

  /// Finished.
  @JsonValue('completed')
  completed,
}

/// State of a context compaction.
enum ChatCompactionStatus {
  /// The harness is summarizing the conversation.
  @JsonValue('in_progress')
  inProgress,

  /// The conversation was replaced by a summary.
  @JsonValue('completed')
  completed,

  /// The harness could not compact the conversation.
  @JsonValue('failed')
  failed,

  /// The compaction stopped before it ended.
  @JsonValue('cancelled')
  cancelled,
}

/// Reason a divider block was inserted into a chat timeline.
enum ChatDividerKind {
  /// The chat's harness was changed.
  @JsonValue('harness_changed')
  harnessChanged,

  /// The chat's agent was changed.
  @JsonValue('agent_changed')
  agentChanged,

  /// The session was restored after a restart or switch.
  @JsonValue('session_restored')
  sessionRestored,

  /// A background shell finished normally.
  @JsonValue('background_shell_completed')
  backgroundShellCompleted,

  /// A background shell was stopped by the user.
  @JsonValue('background_shell_stopped')
  backgroundShellStopped,

  /// A background shell exited with a failure.
  @JsonValue('background_shell_failed')
  backgroundShellFailed,
}

/// A file diff shown inside a tool call block.
@freezed
sealed class ChatFileDiff with _$ChatFileDiff {
  /// Creates a chat file diff.
  const factory({
    required String path,
    required String newText,
    String? oldText,
  }) = _ChatFileDiff;

  /// Decodes a chat file diff; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatFileDiffFromJson);
}

/// An image read or returned by a tool call.
///
/// Inline tool-result images are stored under the chat's backend-managed
/// folder and served by [id] (with [path] null). Image files referenced in the
/// chat's folder keep [path] so the backend re-validates containment, file
/// type, size, and image magic bytes on every read. Raw bytes are never stored
/// in the block.
@freezed
sealed class ChatToolImage with _$ChatToolImage {
  /// Creates metadata for a tool call image.
  const factory({
    required String id,
    required String fileName,
    String? mimeType,
    String? path,
  }) = _ChatToolImage;

  /// Decodes a tool call image; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatToolImageFromJson);
}

/// One step inside a [ChatBlockPlan].
@freezed
sealed class ChatPlanItem with _$ChatPlanItem {
  /// Creates a chat plan item.
  const factory({required String content, required ChatPlanItemStatus status}) =
      _ChatPlanItem;

  /// Decodes a chat plan item; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatPlanItemFromJson);
}

/// One entry in a chat's timeline.
@Freezed(unionKey: 'type')
sealed class ChatBlock with _$ChatBlock {
  /// A message sent by the user.
  const factory userMessage({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String text,
    String? turnId,
    @Default(<String>[]) List<String> attachmentIds,
    @Default(<ChatReviewComment>[]) List<ChatReviewComment> reviewComments,
    @Default(false) bool steered,
  }) = ChatBlockUserMessage;

  /// A markdown reply from the harness.
  const factory agentMessage({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String markdown,
    String? turnId,
  }) = ChatBlockAgentMessage;

  /// Reasoning/thinking text emitted by the harness.
  ///
  /// `endedAt` is when the reasoning finished; null while it still runs, and
  /// in chats that never recorded it.
  const factory thought({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String text,
    String? turnId,
    DateTime? endedAt,
  }) = ChatBlockThought;

  /// A tool invocation emitted by the harness.
  ///
  /// [toolName] is the harness's own name of the tool; [mcpServer] and
  /// [mcpTool] are set on MCP calls. [parentToolCallId] is the `toolCallId` of
  /// the subagent call that made this one. [status] is `failed` when a command
  /// ended with a non-zero [exitCode].
  ///
  /// [input] is the call's arguments as readable text, null when none were
  /// recorded or the other fields already show them; [inputTruncated] says only
  /// its start was kept.
  ///
  /// [output] is the call's result as plain text, null while it was not
  /// recorded; [outputTruncated] says only its end was kept.
  const factory toolCall({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String toolCallId,
    required String title,
    String? turnId,
    String? kind,
    String? status,
    String? toolName,
    String? mcpServer,
    String? mcpTool,
    String? parentToolCallId,
    int? exitCode,
    String? input,
    @Default(false) bool inputTruncated,
    String? output,
    @Default(false) bool outputTruncated,
    @Default(<String>[]) List<String> paths,
    @Default(<ChatFileDiff>[]) List<ChatFileDiff> diffs,
    @Default(<ChatToolImage>[]) List<ChatToolImage> images,
  }) = ChatBlockToolCall;

  /// A plan emitted by the harness.
  const factory plan({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required List<ChatPlanItem> items,
    String? turnId,
  }) = ChatBlockPlan;

  /// A summary of files edited during a turn.
  const factory editedFiles({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required List<String> paths,
    String? turnId,
  }) = ChatBlockEditedFiles;

  /// A visual divider marking a settings or session change.
  const factory divider({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required ChatDividerKind kind,
    String? turnId,
    String? label,
  }) = ChatBlockDivider;

  /// A persisted record of a submitted or dismissed form or native question.
  const factory formResponse({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String message,
    required ChatFormAction action,
    @Default(<ChatFormAnswerEntry>[]) List<ChatFormAnswerEntry> entries,
    String? turnId,
  }) = ChatBlockFormResponse;

  /// A context compaction reported by the harness.
  ///
  /// [status] stays `inProgress` when a backend restart cut the turn, so it
  /// only means "running" while the turn is active. [summary] is Markdown and
  /// null when the harness gives none; [error] says why it failed.
  const factory compaction({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required ChatCompactionStatus status,
    String? turnId,
    String? summary,
    String? error,
  }) = ChatBlockCompaction;

  /// A hive subagent was started from this chat (ADR 0052).
  const factory subagentStarted({
    required String id,
    required int sequence,
    required DateTime createdAt,
    required String subagentId,
    required String name,
    required HarnessId harnessId,
    String? turnId,
    String? model,
    String? effort,
    String? agentId,
    String? branch,
  }) = ChatBlockSubagentStarted;

  /// Decodes a chat block; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatBlockFromJson);
}
