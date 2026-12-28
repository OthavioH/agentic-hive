import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_storage.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_comments.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// The queued messages of every chat: what the user changes in them, and
/// starting the next one when a turn ends (ADR 0048).
///
/// The database is the only state. A message leaves the queue in the same
/// transaction that saves its turn, so it is never lost or sent twice.
final class ChatMessageQueue {
  /// Creates the queue and takes over [ChatSessionManager.onTurnEnded].
  new({
    required this._chats,
    required this._folders,
    required this._sessions,
    required this._attachments,
    required this._checkFolder,
    required this._resolveAgent,
    required this._generateId,
    required this._now,
  }) {
    _sessions.onTurnEnded = startNext;
  }

  static final Logger _log = Logger('chats');

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final ChatSessionManager _sessions;
  final ChatAttachmentStorage _attachments;
  final Result<Chat> Function(Chat chat) _checkFolder;
  final Future<Result<ResolvedAgent?>> Function(Chat chat) _resolveAgent;
  final String Function() _generateId;
  final DateTime Function() _now;

  /// Queues a message in chat [chatId]. It starts right away when the chat is
  /// idle and nothing waits before it.
  Future<Result<ChatQueue>> add(
    String chatId,
    SendChatMessageRequest request,
  ) async {
    final prepared = prepareChatMessage(request);
    if (prepared case FailureResult<List<PreparedChatAttachment>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final chat = (await _chats.getById(chatId)).flatMap(_checkFolder);
    if (chat case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final storedResult = await _attachments.store(
      chatId,
      prepared.valueOrNull!,
    );
    if (storedResult case FailureResult<StoredChatAttachments>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final stored = storedResult.valueOrNull!;
    final comments = await resolveReviewComments(
      _chats,
      chatId,
      request.reviewCommentIds,
    );
    if (comments case FailureResult<List<ChatReviewComment>>(:final failure)) {
      await stored.discard();
      return FailureResult(failure);
    }
    final added = await _chats.enqueueMessage(
      chatId,
      ChatQueuedMessage(
        id: _generateId(),
        text: request.text,
        createdAt: _now(),
        reviewComments: comments.valueOrNull!,
      ),
      attachments: stored.rows,
      consumedReviewCommentIds: request.reviewCommentIds,
    );
    if (added.isFailure) {
      await stored.discard();
      return added;
    }
    _broadcast(chatId, added);
    if (request.reviewCommentIds.isNotEmpty) {
      await _sessions.emitReviewComments(chatId);
    }
    // A message that could not start is safe in the paused queue.
    await startNext(chatId);
    return await _chats.getQueue(chatId);
  }

  /// Replaces the text of queued message [messageId].
  Future<Result<ChatQueue>> edit(
    String chatId,
    String messageId,
    EditQueuedMessageRequest request,
  ) async {
    if (request.text.trim().isEmpty) {
      final queue = await _chats.getQueue(chatId);
      final message = queue.valueOrNull?.messages
          .where((m) => m.id == messageId)
          .firstOrNull;
      if (message != null &&
          message.attachments.isEmpty &&
          message.reviewComments.isEmpty) {
        return const FailureResult(
          ValidationFailure('A message needs text or at least one attachment.'),
        );
      }
    }
    return _broadcast(
      chatId,
      await _chats.editQueuedMessage(chatId, messageId, request.text),
    );
  }

  /// Removes queued message [messageId] and its files.
  Future<Result<ChatQueue>> remove(String chatId, String messageId) async {
    final result = await _chats.removeQueuedMessage(chatId, messageId);
    if (result case Success(:final value)) {
      await _folders.deleteAttachmentFilesBestEffort(
        chatId,
        value.storedFileNames,
      );
    }
    return _broadcast(chatId, result.map((removed) => removed.queue));
  }

  /// Orders the queue of chat [chatId].
  Future<Result<ChatQueue>> reorder(
    String chatId,
    ReorderChatQueueRequest request,
  ) async =>
      _broadcast(chatId, await _chats.reorderQueue(chatId, request.messageIds));

  /// Resumes the paused queue of chat [chatId], starting its first message
  /// when the chat is idle. Fails, and pauses again, when it cannot start.
  Future<Result<ChatQueue>> resume(String chatId) async {
    final chat = (await _chats.getById(chatId)).flatMap(_checkFolder);
    if (chat case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final resumed = _broadcast(
      chatId,
      await _chats.setQueuePause(chatId, null),
    );
    if (resumed.isFailure) return resumed;
    final started = await startNext(chatId);
    if (started case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    return await _chats.getQueue(chatId);
  }

  /// Turns queued message [messageId] of chat [chatId] into a steer of the
  /// running turn. If the turn already ended or the harness does not support
  /// steering, the message stays in the queue (and starts if the chat is idle
  /// and not paused) so it is never lost.
  Future<Result<ChatSteerResult>> steer(String chatId, String messageId) async {
    final chatResult = (await _chats.getById(chatId)).flatMap(_checkFolder);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    final queueResult = await _chats.getQueue(chatId);
    if (queueResult case FailureResult<ChatQueue>(:final failure)) {
      return FailureResult(failure);
    }
    final message = queueResult.valueOrNull!.messages
        .where((m) => m.id == messageId)
        .firstOrNull;
    if (message == null) {
      return FailureResult(
        NotFoundFailure('Message "$messageId" is no longer queued.'),
      );
    }

    if (_sessions.supportsSteering(chatId) && _sessions.isTurnActive(chatId)) {
      final filesResult = await _attachments.find(
        chatId,
        message.attachments.map((a) => a.id),
      );
      if (filesResult case FailureResult<List<(ChatAttachment, String)>>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final steered = await _sessions.steer(
        chat,
        message.text,
        attachments: filesResult.valueOrNull!,
        queuedMessageId: messageId,
        reviewComments: message.reviewComments,
      );
      switch (steered) {
        case FailureResult<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          :final failure,
        ):
          return FailureResult(failure);
        case Success<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          value: final injected?,
        ):
          return Success(
            ChatSteerResult(
              outcome: ChatSteerOutcome.steered,
              block: injected.block,
              queue: injected.queue,
            ),
          );
        case Success<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          value: null,
        ):
          break;
      }
    }

    await startNext(chatId);
    final latestQueue = await _chats.getQueue(chatId);
    return latestQueue.map(
      (q) => ChatSteerResult(outcome: ChatSteerOutcome.queued, queue: q),
    );
  }

  /// Starts the first queued message of chat [chatId] unless the queue is
  /// empty or paused, or the chat is busy. Pauses the queue on failure.
  Future<Result<void>> startNext(String chatId) async {
    while (_sessions.canStartTurn(chatId)) {
      final queue = (await _chats.getQueue(chatId)).valueOrNull;
      final next = queue?.messages.firstOrNull;
      if (next == null || queue!.pauseReason != null) break;

      final started = await _start(chatId, next);
      if (started is! FailureResult<void>) break;
      // Another turn got ahead, or the message changed meanwhile: look again.
      if (started.failure is ConflictFailure) continue;
      _log.warning(
        LogEvent(
          'chat.queue.start_failed',
          fields: {'chatId': chatId, 'error': started.failure.message},
        ),
      );
      _broadcast(
        chatId,
        await _chats.setQueuePause(chatId, ChatQueuePauseReason.notStarted),
      );
      return started;
    }
    return const Success<void>(null);
  }

  Future<Result<void>> _start(String chatId, ChatQueuedMessage next) async {
    // Read now, so the turn uses the settings selected when it starts.
    final chatResult = (await _chats.getById(chatId)).flatMap(_checkFolder);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    final agent = await _resolveAgent(chat);
    if (agent case FailureResult<ResolvedAgent?>(:final failure)) {
      return FailureResult(failure);
    }
    final files = await _attachments.find(
      chatId,
      next.attachments.map((a) => a.id),
    );
    if (files case FailureResult<List<(ChatAttachment, String)>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final sent = await _sessions.send(
      chat,
      next.text,
      agent: agent.valueOrNull,
      attachments: files.valueOrNull!,
      queued: next,
    );
    return sent.map((_) {});
  }

  Result<ChatQueue> _broadcast(String chatId, Result<ChatQueue> result) {
    if (result case Success<ChatQueue>(:final value)) {
      _sessions.emitQueue(chatId, value);
    }
    return result;
  }
}
