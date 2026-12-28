import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Persistence contract for [Chat]s, turns, blocks, and attachments.
abstract interface class ChatRepository {
  /// Persists a new [chat].
  Future<Result<Chat>> create(Chat chat);

  /// Loads a chat by [id] (with `latestTurnStatus` populated), or returns
  /// `NotFoundFailure`.
  Future<Result<Chat>> getById(String id);

  /// Lists chats ordered by `lastUsedAt` descending (with `latestTurnStatus`
  /// populated), optionally filtered to [workspaceId].
  Future<Result<List<Chat>>> list({String? workspaceId});

  /// Returns the most recently used chat (by `lastUsedAt`), or `null` if none
  /// exist.
  Future<Result<Chat?>> mostRecentlyUsed();

  /// Lists all chat ids belonging to [workspaceId].
  Future<Result<List<String>>> listIdsForWorkspace(String workspaceId);

  /// Renames chat [id] to [title] and stamps [updatedAt] (leaving
  /// `lastUsedAt` unchanged).
  Future<Result<Chat>> rename(
    String id, {
    required String title,
    required DateTime updatedAt,
  });

  /// Replaces the harness, model, effort, agent, and permission settings of
  /// chat [id], stamping both `updatedAt` and `lastUsedAt` to [now].
  Future<Result<Chat>> updateSettings(
    String id, {
    required HarnessId harnessId,
    required String? model,
    required String? effort,
    required String? agentId,
    required bool fullPermissions,
    required DateTime now,
  });

  /// Deletes chat [id] (cascading to turns, blocks, and attachments), or
  /// returns `NotFoundFailure`.
  Future<Result<void>> delete(String id);

  /// Whether chat [chatId] currently has a turn in `running` or `waiting`
  /// status.
  Future<Result<bool>> hasActiveTurn(String chatId);

  /// Loads a chat with its full ordered turns, blocks, attachments, queue, and
  /// unanswered questions (as `pendingRequests`), or returns
  /// `NotFoundFailure`. Attachments of queued messages come only in the queue.
  Future<Result<ChatDetail>> getDetail(String id);

  /// Inserts [turn], its [userMessage] block (null when [turn] retries the
  /// message of an earlier one), and any [attachments] in one transaction,
  /// updates `lastUsedAt` to [now], and derives the chat title from
  /// [userMessage] (or the first attachment's file name) if the chat's title is
  /// currently empty.
  ///
  /// Returns `ConflictFailure` and writes nothing when another turn is active
  /// or already took the turn's sequence number.
  ///
  /// Also drops the chat's unanswered questions. When the turn answers one of
  /// them, [answeredQuestionId] must still be unanswered, or nothing is written
  /// and `NotFoundFailure` is returned.
  ///
  /// [queued] is the queued message this turn sends: it leaves the queue and
  /// its attachments move to [userMessage]. Unless it is still first in a
  /// queue that is not paused, exactly as given, nothing is written and
  /// `ConflictFailure` is returned.
  Future<Result<void>> startTurn(
    String chatId, {
    required ChatTurn turn,
    required ChatBlockUserMessage? userMessage,
    required DateTime now,
    List<(ChatAttachment attachment, String storedFileName)> attachments =
        const [],
    String? answeredQuestionId,
    ChatQueuedMessage? queued,
    List<String> consumedReviewCommentIds = const [],
  });

  /// The queue of chat [chatId], empty when it has none.
  Future<Result<ChatQueue>> getQueue(String chatId);

  /// Appends [message] to the queue of [chatId] with the stored files of its
  /// attachments, and returns the new queue.
  ///
  /// The queue pauses if the latest turn was stopped, failed or interrupted:
  /// that turn may have ended while the user was sending the message.
  Future<Result<ChatQueue>> enqueueMessage(
    String chatId,
    ChatQueuedMessage message, {
    required List<(ChatAttachment attachment, String storedFileName)>
    attachments,
    List<String> consumedReviewCommentIds = const [],
  });

  /// Replaces the text of queued message [messageId], or returns
  /// `NotFoundFailure` when it already left the queue.
  Future<Result<ChatQueue>> editQueuedMessage(
    String chatId,
    String messageId,
    String text,
  );

  /// Removes queued message [messageId] and returns the new queue with the
  /// stored filenames that nothing uses anymore, or `NotFoundFailure` when it
  /// already left the queue.
  Future<Result<({ChatQueue queue, List<String> storedFileNames})>>
  removeQueuedMessage(String chatId, String messageId);

  /// Orders the queue of [chatId] as [messageIds]. Ids that already left the
  /// queue are ignored and messages missing from [messageIds] go last.
  Future<Result<ChatQueue>> reorderQueue(
    String chatId,
    List<String> messageIds,
  );

  /// Pauses the queue of [chatId] for [reason], or resumes it when null. An
  /// empty queue never pauses.
  Future<Result<ChatQueue>> setQueuePause(
    String chatId,
    ChatQueuePauseReason? reason,
  );

  /// Persists a steered user message [block] and its [attachments] in one
  /// transaction, updating `updatedAt` and `lastUsedAt` to [now].
  Future<Result<void>> addSteeredMessage(
    String chatId, {
    required ChatBlockUserMessage block,
    required DateTime now,
    List<(ChatAttachment attachment, String storedFileName)> attachments =
        const [],
    List<String> consumedReviewCommentIds = const [],
  });

  /// Moves queued message [messageId] out of the queue into the timeline as
  /// [block] in one transaction, re-attaching its stored attachments to
  /// [block]. Returns the updated queue and moved attachments, or
  /// `NotFoundFailure` when [messageId] already left the queue.
  Future<Result<({ChatQueue queue, List<ChatAttachment> attachments})>>
  promoteQueuedMessageToBlock(
    String chatId, {
    required String messageId,
    required ChatBlockUserMessage block,
    required DateTime now,
  });

  /// Lists all attachments for [chatId] paired with their backend-only stored
  /// filenames, ordered by `createdAt` ascending.
  Future<Result<List<(ChatAttachment, String storedFileName)>>>
  listAttachmentFiles(String chatId);

  /// Marks [turnId] as finished with [status], optional [errorMessage], and
  /// [finishedAt], and drops its unanswered questions.
  Future<Result<void>> finishTurn(
    String turnId,
    ChatTurnStatus status, {
    required DateTime finishedAt,
    String? errorMessage,
  });

  /// Inserts or replaces [block] in [chatId], stamping `updatedAt` to [now].
  Future<Result<void>> upsertBlock(
    String chatId,
    ChatBlock block, {
    required DateTime now,
  });

  /// Persists the unanswered [question] so it survives a restart.
  Future<Result<void>> savePendingQuestion(ChatEventQuestionRequested question);

  /// Deletes the unanswered questions of [chatId], or only [questionId].
  Future<Result<void>> deletePendingQuestions(
    String chatId, {
    String? questionId,
  });

  /// Persists attachment metadata rows paired with their backend-only stored
  /// filenames.
  Future<Result<void>> addAttachments(
    List<(ChatAttachment attachment, String storedFileName)> items,
  );

  /// Marks every `running` or `waiting` turn as `interrupted` with
  /// `finishedAt = now` and pauses every queue, returning the number of turns
  /// marked.
  Future<Result<int>> markActiveTurnsInterrupted({required DateTime now});

  /// Stored ACP session id of chat [chatId], or `null`.
  Future<Result<String?>> getExternalSessionId(String chatId);

  /// Stores (or clears with `null`) the ACP session id of chat [chatId].
  Future<Result<void>> setExternalSessionId(String chatId, String? sessionId);

  /// Stores (or clears with `null`) the last reported [contextUsage] of chat
  /// [chatId].
  Future<Result<void>> setContextUsage(
    String chatId,
    ChatContextUsage? contextUsage,
  );

  /// Lists all unsent review comments for [chatId], ordered by `createdAt`
  /// ascending.
  Future<Result<List<ChatReviewComment>>> listReviewComments(String chatId);

  /// Persists a new unsent review [comment] for [chatId].
  Future<Result<ChatReviewComment>> addReviewComment(
    String chatId,
    ChatReviewComment comment,
  );

  /// Replaces the body of unsent review comment [commentId] in [chatId], or
  /// returns `NotFoundFailure`.
  Future<Result<ChatReviewComment>> updateReviewComment(
    String chatId,
    String commentId,
    String body,
  );

  /// Deletes unsent review comment [commentId] in [chatId], or returns
  /// `NotFoundFailure`.
  Future<Result<void>> deleteReviewComment(String chatId, String commentId);
}
