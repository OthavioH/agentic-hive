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

  /// Loads a chat with its full ordered turns, blocks, attachments, and
  /// unanswered questions (as `pendingRequests`), or returns
  /// `NotFoundFailure`.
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
  Future<Result<void>> startTurn(
    String chatId, {
    required ChatTurn turn,
    required ChatBlockUserMessage? userMessage,
    required DateTime now,
    List<(ChatAttachment attachment, String storedFileName)> attachments =
        const [],
    String? answeredQuestionId,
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
  /// `finishedAt = now`, returning the number of updated rows.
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
}
