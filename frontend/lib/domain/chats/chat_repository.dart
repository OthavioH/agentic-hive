import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Contract for reading, mutating, and streaming chats from the backend.
abstract interface class ChatRepository {
  /// Lists chats, optionally filtered to [workspaceId].
  Future<Result<List<Chat>>> listChats({String? workspaceId});

  /// Returns the default preset for a new chat in [workspaceId].
  Future<Result<ChatPreset>> getPreset({String? workspaceId});

  /// Creates a new chat from [request].
  Future<Result<Chat>> createChat(CreateChatRequest request);

  /// Fetches full history and metadata for chat [id].
  Future<Result<ChatDetail>> getChat(String id);

  /// Renames chat [id] to [title].
  Future<Result<Chat>> renameChat(String id, String title);

  /// Updates harness/model/effort/agent/permissions settings for chat [id].
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  );

  /// Sends a user message [text] and optional [attachments] to chat [id].
  Future<Result<ChatTurn>> sendMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  });

  /// Steers the running turn of chat [id] with [text] and optional
  /// [attachments].
  Future<Result<ChatSteerResult>> steerMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  });

  /// Queues a message [text] with [attachments] behind the turns of chat [id].
  Future<Result<ChatQueue>> queueMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  });

  /// Turns queued message [messageId] of chat [id] into a steer of the running
  /// turn.
  Future<Result<ChatSteerResult>> steerQueuedMessage(
    String id,
    String messageId,
  );

  /// Replaces the text of queued message [messageId] in chat [id].
  Future<Result<ChatQueue>> editQueuedMessage(
    String id,
    String messageId,
    String text,
  );

  /// Removes queued message [messageId] from chat [id].
  Future<Result<ChatQueue>> removeQueuedMessage(String id, String messageId);

  /// Orders the queued messages of chat [id] like [messageIds].
  Future<Result<ChatQueue>> reorderQueue(String id, List<String> messageIds);

  /// Resumes the paused queue of chat [id].
  Future<Result<ChatQueue>> resumeQueue(String id);

  /// Requests stopping the active turn in chat [id].
  Future<Result<ChatTurn>> stopTurn(String id);

  /// Requests stopping background shell [shellId] in chat [id].
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  );

  /// Retries the failed turn [turnId], which must be the last of chat [id].
  Future<Result<ChatTurn>> retryTurn(String id, String turnId);

  /// Answers a pending permission request [requestId] in chat [id].
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  );

  /// Answers a pending question [questionId] in chat [id].
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    List<String> answers,
  );

  /// Submits or dismisses pending form [formId] in chat [id].
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  );

  /// Fetches the bytes of attachment [attachmentId] of chat [id].
  Future<Result<Uint8List>> getAttachment(String id, String attachmentId);

  /// Fetches the bytes of image [imageId] from tool call block [blockId] of
  /// chat [id].
  Future<Result<Uint8List>> getToolCallImage(
    String id,
    String blockId,
    String imageId,
  );

  /// Lists available slash commands for chat [id].
  Future<Result<List<ChatAvailableCommand>>> getCommands(String id);

  /// Lists available slash commands for [harnessId] in [workspaceId] (or
  /// global scope when `null`) before a chat is created.
  Future<Result<List<ChatAvailableCommand>>> getHarnessCommands(
    HarnessId harnessId, {
    String? workspaceId,
  });

  /// Searches `@` mention candidates for chat [id].
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
  });

  /// Searches `@` mention candidates for a New Chat draft in [workspaceId].
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  });

  /// Lists MCP servers configured in chat [id]'s harness.
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id);

  /// Enables or disables [serverName] in chat [id]'s harness configuration
  /// and returns the refreshed server list.
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName, {
    required bool enabled,
  });

  /// Fetches the review panel summary for chat [id].
  Future<Result<ChatReviewSummary>> getReview(
    String id, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Fetches the diff (or binary metadata) for [path] in chat [id].
  Future<Result<ChatReviewFileDiff>> getReviewFileDiff(
    String id, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Fetches the full file content (or binary metadata) for [path] in chat
  /// [id].
  Future<Result<ChatReviewFileContent>> getReviewFileContent(
    String id, {
    required String path,
  });

  /// Adds an unsent review comment to chat [id].
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  );

  /// Deletes unsent review comment [commentId] of chat [id].
  Future<Result<void>> deleteReviewComment(String id, String commentId);

  /// Discards the uncommitted changes of one file of chat [id].
  Future<Result<ChatReviewDiscardResult>> discardReviewFile(
    String id, {
    required String path,
    String? oldPath,
  });

  /// Restores what the discard [undoId] saved.
  Future<Result<ChatReviewUndoResult>> undoReviewDiscard(
    String id, {
    required String undoId,
  });

  /// Deletes chat [id].
  Future<Result<void>> deleteChat(String id);

  /// Broadcast stream of live chat events from the backend WebSocket.
  Stream<ChatEventPayload> watchEvents();

  /// Reports whether [chatId] is currently viewed in the UI.
  Future<void> setViewed(String chatId, {required bool viewed});
}
