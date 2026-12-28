import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_title.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';

/// [ChatRepository] backed by the drift [AppDatabase].
final class DriftChatRepository implements ChatRepository {
  /// Creates a repository over [_db].
  new(this._db);

  final AppDatabase _db;

  @override
  Future<Result<Chat>> create(Chat chat) async {
    try {
      await _db
          .into(_db.chats)
          .insert(
            ChatsCompanion.insert(
              id: chat.id,
              title: chat.title,
              workspaceId: Value(chat.workspaceId),
              targetKind: _targetKindToWire(chat.targetKind),
              targetPath: chat.targetPath,
              worktreeId: Value(chat.worktreeId),
              harnessId: chat.harnessId.wireName,
              model: Value(chat.model),
              effort: Value(chat.effort),
              agentId: Value(chat.agentId),
              fullPermissions: chat.fullPermissions,
              contextUsageJson: Value(
                chat.contextUsage == null
                    ? null
                    : jsonEncode(chat.contextUsage!.toJson()),
              ),
              createdAt: chat.createdAt.toUtc().toIso8601String(),
              updatedAt: chat.updatedAt.toUtc().toIso8601String(),
              lastUsedAt: chat.lastUsedAt.toUtc().toIso8601String(),
            ),
          );
      return Success(chat);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to create chat "${chat.id}".', cause: error),
      );
    }
  }

  @override
  Future<Result<Chat>> getById(String id) async {
    try {
      final row = await (_db.select(
        _db.chats,
      )..where((r) => r.id.equals(id))).getSingleOrNull();
      if (row == null) {
        return FailureResult(NotFoundFailure('Chat "$id" not found.'));
      }
      final latest = await _latestTurnStatuses(chatIds: [id]);
      return Success(_chatFromRow(row, latest[id]));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to load chat "$id".', cause: error),
      );
    }
  }

  @override
  Future<Result<List<Chat>>> list({String? workspaceId}) async {
    try {
      final query = _db.select(_db.chats)
        ..orderBy([(r) => OrderingTerm.desc(r.lastUsedAt)]);
      if (workspaceId != null) {
        query.where((r) => r.workspaceId.equals(workspaceId));
      }
      final rows = await query.get();
      if (rows.isEmpty) return const Success([]);
      final latest = await _latestTurnStatuses(
        chatIds: [for (final r in rows) r.id],
      );
      return Success([
        for (final row in rows) _chatFromRow(row, latest[row.id]),
      ]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to list chats.', cause: error),
      );
    }
  }

  @override
  Future<Result<Chat?>> mostRecentlyUsed() async {
    try {
      final row =
          await (_db.select(_db.chats)
                ..orderBy([(r) => OrderingTerm.desc(r.lastUsedAt)])
                ..limit(1))
              .getSingleOrNull();
      if (row == null) return const Success(null);
      final latest = await _latestTurnStatuses(chatIds: [row.id]);
      return Success(_chatFromRow(row, latest[row.id]));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to load most recently used chat.',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<String>>> listIdsForWorkspace(String workspaceId) async {
    try {
      final rows = await (_db.select(
        _db.chats,
      )..where((r) => r.workspaceId.equals(workspaceId))).get();
      return Success([for (final row in rows) row.id]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to list chat ids for workspace "$workspaceId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<Chat>> rename(
    String id, {
    required String title,
    required DateTime updatedAt,
  }) async {
    try {
      final updated =
          await (_db.update(_db.chats)..where((r) => r.id.equals(id))).write(
            ChatsCompanion(
              title: Value(title),
              updatedAt: Value(updatedAt.toUtc().toIso8601String()),
            ),
          );
      if (updated == 0) {
        return FailureResult(NotFoundFailure('Chat "$id" not found.'));
      }
      return await getById(id);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to rename chat "$id".', cause: error),
      );
    }
  }

  @override
  Future<Result<Chat>> updateSettings(
    String id, {
    required HarnessId harnessId,
    required String? model,
    required String? effort,
    required String? agentId,
    required bool fullPermissions,
    required DateTime now,
  }) async {
    try {
      final stamp = now.toUtc().toIso8601String();
      final updated =
          await (_db.update(_db.chats)..where((r) => r.id.equals(id))).write(
            ChatsCompanion(
              harnessId: Value(harnessId.wireName),
              model: Value(model),
              effort: Value(effort),
              agentId: Value(agentId),
              fullPermissions: Value(fullPermissions),
              updatedAt: Value(stamp),
              lastUsedAt: Value(stamp),
            ),
          );
      if (updated == 0) {
        return FailureResult(NotFoundFailure('Chat "$id" not found.'));
      }
      return await getById(id);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to update settings for chat "$id".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String?>> getExternalSessionId(String chatId) async {
    try {
      final row = await (_db.select(
        _db.chats,
      )..where((r) => r.id.equals(chatId))).getSingleOrNull();
      if (row == null) {
        return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
      }
      return Success(row.externalSessionId);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to load external session id for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> setExternalSessionId(
    String chatId,
    String? sessionId,
  ) async {
    try {
      final updated =
          await (_db.update(_db.chats)..where((r) => r.id.equals(chatId)))
              .write(ChatsCompanion(externalSessionId: Value(sessionId)));
      if (updated == 0) {
        return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
      }
      return const Success(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to update external session id for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> setContextUsage(
    String chatId,
    ChatContextUsage? contextUsage,
  ) async {
    try {
      final updated =
          await (_db.update(
            _db.chats,
          )..where((r) => r.id.equals(chatId))).write(
            ChatsCompanion(
              contextUsageJson: Value(
                contextUsage == null ? null : jsonEncode(contextUsage.toJson()),
              ),
            ),
          );
      if (updated == 0) {
        return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
      }
      return const Success(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to update context usage for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> delete(String id) async {
    try {
      final deleted = await (_db.delete(
        _db.chats,
      )..where((r) => r.id.equals(id))).go();
      if (deleted == 0) {
        return FailureResult(NotFoundFailure('Chat "$id" not found.'));
      }
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to delete chat "$id".', cause: error),
      );
    }
  }

  @override
  Future<Result<bool>> hasActiveTurn(String chatId) async {
    try {
      final row =
          await (_db.select(_db.chatTurns)
                ..where(
                  (r) =>
                      r.chatId.equals(chatId) &
                      r.status.isIn(['running', 'waiting']),
                )
                ..limit(1))
              .getSingleOrNull();
      return Success(row != null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to check active turn for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<ChatDetail>> getDetail(String id) async {
    try {
      // One snapshot, so a queued message that starts meanwhile is never
      // missing from both the queue and the blocks.
      return await _db.transaction(() => _readDetail(id));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to load detail for chat "$id".',
          cause: error,
        ),
      );
    }
  }

  Future<Result<ChatDetail>> _readDetail(String id) async {
    final chatRow = await (_db.select(
      _db.chats,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (chatRow == null) {
      return FailureResult(NotFoundFailure('Chat "$id" not found.'));
    }
    final turnRows =
        await (_db.select(_db.chatTurns)
              ..where((r) => r.chatId.equals(id))
              ..orderBy([(r) => OrderingTerm.asc(r.sequence)]))
            .get();
    final blockRows =
        await (_db.select(_db.chatBlocks)
              ..where((r) => r.chatId.equals(id))
              ..orderBy([(r) => OrderingTerm.asc(r.sequence)]))
            .get();
    final attachmentRows =
        await (_db.select(_db.chatAttachments)
              ..where((r) => r.chatId.equals(id) & r.queuedMessageId.isNull())
              ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
            .get();

    final questionRows =
        await (_db.select(_db.chatPendingQuestions)
              ..where((r) => r.chatId.equals(id))
              ..orderBy([(r) => OrderingTerm.asc(r.rowId)]))
            .get();

    final turns = [for (final r in turnRows) _turnFromRow(r)];
    final latestStatus = turns.isEmpty ? null : turns.last.status;

    return Success(
      ChatDetail(
        chat: _chatFromRow(chatRow, latestStatus),
        turns: turns,
        blocks: [
          for (final r in blockRows)
            ChatBlock.fromJson(
              jsonDecode(r.payloadJson) as Map<String, Object?>,
            ),
        ],
        attachments: [for (final r in attachmentRows) _attachmentFromRow(r)],
        pendingRequests: [
          for (final r in questionRows)
            ChatEventPayload.questionRequested(
              chatId: r.chatId,
              turnId: r.turnId,
              questionId: r.id,
              questions: [
                for (final item in jsonDecode(r.questionsJson) as List)
                  Question.fromJson(item as Map<String, Object?>),
              ],
            ),
        ],
        queue: await _readQueue(id),
        reviewComments: await _readReviewComments(id),
      ),
    );
  }

  @override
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
  }) async {
    try {
      return await _db.transaction(() async {
        final chatRow = await (_db.select(
          _db.chats,
        )..where((r) => r.id.equals(chatId))).getSingleOrNull();
        if (chatRow == null) {
          return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
        }
        final conflicting =
            await (_db.select(_db.chatTurns)
                  ..where(
                    (r) =>
                        r.chatId.equals(chatId) &
                        r.sequence.isBiggerOrEqualValue(turn.sequence),
                  )
                  ..limit(1))
                .get();
        if (conflicting.isNotEmpty) {
          return const FailureResult(
            ConflictFailure('A turn is already running in this chat.'),
          );
        }
        if (queued != null) {
          final queue = await _readQueue(chatId);
          if (queue.pauseReason != null ||
              queue.messages.firstOrNull != queued) {
            return const FailureResult(
              ConflictFailure('The message queue changed.'),
            );
          }
        }
        if (answeredQuestionId != null) {
          final answered = await _deleteQuestions(
            (r) => r.id.equals(answeredQuestionId),
          );
          if (answered == 0) {
            return FailureResult(
              NotFoundFailure('Question "$answeredQuestionId" is not pending.'),
            );
          }
        }
        await _deleteQuestions((r) => r.chatId.equals(chatId));
        final stamp = now.toUtc().toIso8601String();
        await _db
            .into(_db.chatTurns)
            .insert(
              ChatTurnsCompanion.insert(
                id: turn.id,
                chatId: chatId,
                sequence: turn.sequence,
                status: turn.status.name,
                errorMessage: Value(turn.errorMessage),
                startedAt: turn.startedAt.toUtc().toIso8601String(),
                finishedAt: Value(turn.finishedAt?.toUtc().toIso8601String()),
                harnessId: Value(turn.harnessId?.wireName),
                model: Value(turn.model),
                effort: Value(turn.effort),
                agentId: Value(turn.agentId),
              ),
            );
        if (userMessage != null) {
          await _db
              .into(_db.chatBlocks)
              .insert(
                ChatBlocksCompanion.insert(
                  id: userMessage.id,
                  chatId: chatId,
                  turnId: Value(userMessage.turnId),
                  sequence: userMessage.sequence,
                  type: 'userMessage',
                  payloadJson: jsonEncode(userMessage.toJson()),
                  createdAt: userMessage.createdAt.toUtc().toIso8601String(),
                  updatedAt: stamp,
                ),
              );
        }
        await _insertAttachments(attachments);
        if (queued != null && userMessage != null) {
          // Move the attachments out before the delete cascades to them.
          await (_db.update(
            _db.chatAttachments,
          )..where((r) => r.queuedMessageId.equals(queued.id))).write(
            ChatAttachmentsCompanion(
              blockId: Value(userMessage.id),
              queuedMessageId: const Value(null),
            ),
          );
          await (_db.delete(
            _db.chatQueuedMessages,
          )..where((r) => r.id.equals(queued.id))).go();
        }
        if (consumedReviewCommentIds.isNotEmpty) {
          await (_db.delete(_db.chatReviewComments)..where(
                (r) =>
                    r.chatId.equals(chatId) &
                    r.id.isIn(consumedReviewCommentIds),
              ))
              .go();
        }
        var derivedTitle = chatRow.title;
        if (derivedTitle.isEmpty && userMessage != null) {
          derivedTitle = chatTitleFromMessage(userMessage.text);
          final firstFile =
              attachments.firstOrNull?.$1 ?? queued?.attachments.firstOrNull;
          if (derivedTitle.isEmpty && firstFile != null) {
            derivedTitle = chatTitleFromMessage(firstFile.fileName);
          }
          final firstComment = userMessage.reviewComments.firstOrNull;
          if (derivedTitle.isEmpty && firstComment != null) {
            derivedTitle = chatTitleFromMessage(firstComment.body);
          }
        }
        await (_db.update(_db.chats)..where((r) => r.id.equals(chatId))).write(
          ChatsCompanion(
            title: Value(derivedTitle),
            lastUsedAt: Value(stamp),
            updatedAt: Value(stamp),
          ),
        );
        return const Success<void>(null);
      });
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to start turn "${turn.id}" for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<(ChatAttachment, String storedFileName)>>>
  listAttachmentFiles(String chatId) async {
    try {
      final rows =
          await (_db.select(_db.chatAttachments)
                ..where((r) => r.chatId.equals(chatId))
                ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
              .get();
      return Success([
        for (final r in rows) (_attachmentFromRow(r), r.storedFileName),
      ]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to list attachments for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> finishTurn(
    String turnId,
    ChatTurnStatus status, {
    required DateTime finishedAt,
    String? errorMessage,
  }) async {
    try {
      final updated = await _db.transaction(() async {
        await _deleteQuestions((r) => r.turnId.equals(turnId));
        return await (_db.update(
          _db.chatTurns,
        )..where((r) => r.id.equals(turnId))).write(
          ChatTurnsCompanion(
            status: Value(status.name),
            errorMessage: Value(errorMessage),
            finishedAt: Value(finishedAt.toUtc().toIso8601String()),
          ),
        );
      });
      if (updated == 0) {
        return FailureResult(NotFoundFailure('Chat turn "$turnId" not found.'));
      }
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to finish turn "$turnId".', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> upsertBlock(
    String chatId,
    ChatBlock block, {
    required DateTime now,
  }) async {
    try {
      final json = block.toJson();
      final type = json['type']! as String;
      await _db
          .into(_db.chatBlocks)
          .insertOnConflictUpdate(
            ChatBlocksCompanion.insert(
              id: block.id,
              chatId: chatId,
              turnId: Value(block.turnId),
              sequence: block.sequence,
              type: type,
              payloadJson: jsonEncode(json),
              createdAt: block.createdAt.toUtc().toIso8601String(),
              updatedAt: now.toUtc().toIso8601String(),
            ),
          );
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to upsert block "${block.id}" for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> savePendingQuestion(
    ChatEventQuestionRequested question,
  ) async {
    try {
      await _db
          .into(_db.chatPendingQuestions)
          .insert(
            ChatPendingQuestionsCompanion.insert(
              id: question.questionId,
              chatId: question.chatId,
              turnId: question.turnId,
              questionsJson: jsonEncode(question.questions),
            ),
          );
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to save question "${question.questionId}".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deletePendingQuestions(
    String chatId, {
    String? questionId,
  }) async {
    try {
      await _deleteQuestions(
        (r) => questionId == null
            ? r.chatId.equals(chatId)
            : r.chatId.equals(chatId) & r.id.equals(questionId),
      );
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to delete pending questions of chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  Future<int> _deleteQuestions(
    Expression<bool> Function($ChatPendingQuestionsTable row) filter,
  ) => (_db.delete(_db.chatPendingQuestions)..where(filter)).go();

  @override
  Future<Result<void>> addAttachments(
    List<(ChatAttachment attachment, String storedFileName)> items,
  ) async {
    if (items.isEmpty) return const Success<void>(null);
    try {
      await _insertAttachments(items);
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to add chat attachments.', cause: error),
      );
    }
  }

  Future<void> _insertAttachments(
    List<(ChatAttachment attachment, String storedFileName)> items, {
    String? queuedMessageId,
  }) => _db.batch((batch) {
    for (final (att, storedFileName) in items) {
      batch.insert(
        _db.chatAttachments,
        ChatAttachmentsCompanion.insert(
          id: att.id,
          chatId: att.chatId,
          blockId: Value(att.blockId),
          queuedMessageId: Value(queuedMessageId),
          storedFileName: storedFileName,
          fileName: att.fileName,
          mimeType: att.mimeType,
          sizeBytes: att.sizeBytes,
          kind: att.kind.name,
          createdAt: att.createdAt.toUtc().toIso8601String(),
        ),
      );
    }
  });

  @override
  Future<Result<ChatQueue>> getQueue(String chatId) =>
      _queueTransaction(chatId, () async => Success(await _readQueue(chatId)));

  @override
  Future<Result<ChatQueue>> enqueueMessage(
    String chatId,
    ChatQueuedMessage message, {
    required List<(ChatAttachment attachment, String storedFileName)>
    attachments,
    List<String> consumedReviewCommentIds = const [],
  }) => _queueTransaction(chatId, () async {
    final chat = await (_db.select(
      _db.chats,
    )..where((r) => r.id.equals(chatId))).getSingleOrNull();
    if (chat == null) {
      return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
    }
    final last =
        await (_db.select(_db.chatQueuedMessages)
              ..where((r) => r.chatId.equals(chatId))
              ..orderBy([(r) => OrderingTerm.desc(r.position)])
              ..limit(1))
            .getSingleOrNull();
    await _db
        .into(_db.chatQueuedMessages)
        .insert(
          ChatQueuedMessagesCompanion.insert(
            id: message.id,
            chatId: chatId,
            position: (last?.position ?? 0) + 1,
            body: message.text,
            reviewCommentsJson: Value(
              jsonEncode([for (final c in message.reviewComments) c.toJson()]),
            ),
            createdAt: message.createdAt.toUtc().toIso8601String(),
          ),
        );
    await _insertAttachments(attachments, queuedMessageId: message.id);
    if (consumedReviewCommentIds.isNotEmpty) {
      await (_db.delete(_db.chatReviewComments)..where(
            (r) =>
                r.chatId.equals(chatId) & r.id.isIn(consumedReviewCommentIds),
          ))
          .go();
    }
    if (chat.queuePauseReason == null) {
      final latest = (await _latestTurnStatuses(chatIds: [chatId]))[chatId];
      final reason = switch (latest) {
        ChatTurnStatus.cancelled => ChatQueuePauseReason.stopped,
        ChatTurnStatus.failed => ChatQueuePauseReason.failed,
        ChatTurnStatus.interrupted => ChatQueuePauseReason.interrupted,
        _ => null,
      };
      if (reason != null) await _writeQueuePause(chatId, reason);
    }
    return Success(await _readQueue(chatId));
  });

  @override
  Future<Result<ChatQueue>> editQueuedMessage(
    String chatId,
    String messageId,
    String text,
  ) => _queueTransaction(chatId, () async {
    final updated =
        await (_db.update(_db.chatQueuedMessages)
              ..where((r) => r.id.equals(messageId) & r.chatId.equals(chatId)))
            .write(ChatQueuedMessagesCompanion(body: Value(text)));
    if (updated == 0) return _notQueued(messageId);
    return Success(await _readQueue(chatId));
  });

  @override
  Future<Result<({ChatQueue queue, List<String> storedFileNames})>>
  removeQueuedMessage(String chatId, String messageId) =>
      _queueTransaction(chatId, () async {
        final files = await (_db.select(
          _db.chatAttachments,
        )..where((r) => r.queuedMessageId.equals(messageId))).get();
        final deleted = await (_db.delete(
          _db.chatQueuedMessages,
        )..where((r) => r.id.equals(messageId) & r.chatId.equals(chatId))).go();
        if (deleted == 0) return _notQueued(messageId);
        final queue = await _readQueue(chatId);
        if (queue.messages.isEmpty) await _writeQueuePause(chatId, null);
        return Success((
          queue: queue,
          storedFileNames: [for (final f in files) f.storedFileName],
        ));
      });

  @override
  Future<Result<ChatQueue>> reorderQueue(
    String chatId,
    List<String> messageIds,
  ) => _queueTransaction(chatId, () async {
    final current = {
      for (final message in (await _readQueue(chatId)).messages) message.id,
    };
    final ordered = {...messageIds.where(current.contains), ...current};
    for (final (index, id) in ordered.indexed) {
      await (_db.update(_db.chatQueuedMessages)..where((r) => r.id.equals(id)))
          .write(ChatQueuedMessagesCompanion(position: Value(index + 1)));
    }
    return Success(await _readQueue(chatId));
  });

  @override
  Future<Result<ChatQueue>> setQueuePause(
    String chatId,
    ChatQueuePauseReason? reason,
  ) => _queueTransaction(chatId, () async {
    final queue = await _readQueue(chatId);
    if (reason != null && queue.messages.isEmpty) return Success(queue);
    await _writeQueuePause(chatId, reason);
    return Success(queue.copyWith(pauseReason: reason));
  });

  @override
  Future<Result<void>> addSteeredMessage(
    String chatId, {
    required ChatBlockUserMessage block,
    required DateTime now,
    List<(ChatAttachment attachment, String storedFileName)> attachments =
        const [],
    List<String> consumedReviewCommentIds = const [],
  }) => _queueTransaction(chatId, () async {
    final stamp = now.toUtc().toIso8601String();
    await _db
        .into(_db.chatBlocks)
        .insert(
          ChatBlocksCompanion.insert(
            id: block.id,
            chatId: chatId,
            turnId: Value(block.turnId),
            sequence: block.sequence,
            type: 'userMessage',
            payloadJson: jsonEncode(block.toJson()),
            createdAt: block.createdAt.toUtc().toIso8601String(),
            updatedAt: stamp,
          ),
        );
    await _insertAttachments(attachments);
    if (consumedReviewCommentIds.isNotEmpty) {
      await (_db.delete(_db.chatReviewComments)..where(
            (r) =>
                r.chatId.equals(chatId) & r.id.isIn(consumedReviewCommentIds),
          ))
          .go();
    }
    await (_db.update(_db.chats)..where((r) => r.id.equals(chatId))).write(
      ChatsCompanion(lastUsedAt: Value(stamp), updatedAt: Value(stamp)),
    );
    return const Success<void>(null);
  });

  @override
  Future<Result<({ChatQueue queue, List<ChatAttachment> attachments})>>
  promoteQueuedMessageToBlock(
    String chatId, {
    required String messageId,
    required ChatBlockUserMessage block,
    required DateTime now,
  }) => _queueTransaction(chatId, () async {
    final row =
        await (_db.select(_db.chatQueuedMessages)
              ..where((r) => r.id.equals(messageId) & r.chatId.equals(chatId)))
            .getSingleOrNull();
    if (row == null) return _notQueued(messageId);
    final files =
        await (_db.select(_db.chatAttachments)
              ..where((r) => r.queuedMessageId.equals(messageId))
              ..orderBy([(r) => OrderingTerm.asc(r.rowId)]))
            .get();
    final stamp = now.toUtc().toIso8601String();
    await _db
        .into(_db.chatBlocks)
        .insert(
          ChatBlocksCompanion.insert(
            id: block.id,
            chatId: chatId,
            turnId: Value(block.turnId),
            sequence: block.sequence,
            type: 'userMessage',
            payloadJson: jsonEncode(block.toJson()),
            createdAt: block.createdAt.toUtc().toIso8601String(),
            updatedAt: stamp,
          ),
        );
    // Move the attachments out before the delete cascades to them.
    await (_db.update(
      _db.chatAttachments,
    )..where((r) => r.queuedMessageId.equals(messageId))).write(
      ChatAttachmentsCompanion(
        blockId: Value(block.id),
        queuedMessageId: const Value(null),
      ),
    );
    await (_db.delete(
      _db.chatQueuedMessages,
    )..where((r) => r.id.equals(messageId) & r.chatId.equals(chatId))).go();
    final queue = await _readQueue(chatId);
    if (queue.messages.isEmpty) await _writeQueuePause(chatId, null);
    await (_db.update(_db.chats)..where((r) => r.id.equals(chatId))).write(
      ChatsCompanion(lastUsedAt: Value(stamp), updatedAt: Value(stamp)),
    );
    final updatedQueue = queue.messages.isEmpty ? const ChatQueue() : queue;
    return Success((
      queue: updatedQueue,
      attachments: [
        for (final f in files)
          _attachmentFromRow(f).copyWith(blockId: block.id),
      ],
    ));
  });

  Future<Result<T>> _queueTransaction<T>(
    String chatId,
    Future<Result<T>> Function() action,
  ) async {
    try {
      return await _db.transaction(action);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to access the message queue of chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  static FailureResult<T> _notQueued<T>(String messageId) => FailureResult(
    NotFoundFailure('Message "$messageId" is no longer queued.'),
  );

  Future<void> _writeQueuePause(String chatId, ChatQueuePauseReason? reason) =>
      (_db.update(_db.chats)..where((r) => r.id.equals(chatId))).write(
        ChatsCompanion(queuePauseReason: Value(reason?.name)),
      );

  @override
  Future<Result<List<ChatReviewComment>>> listReviewComments(
    String chatId,
  ) async {
    try {
      return Success(await _readReviewComments(chatId));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to list review comments of chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<ChatReviewComment>> addReviewComment(
    String chatId,
    ChatReviewComment comment,
  ) async {
    try {
      final chat = await (_db.select(
        _db.chats,
      )..where((r) => r.id.equals(chatId))).getSingleOrNull();
      if (chat == null) {
        return FailureResult(NotFoundFailure('Chat "$chatId" not found.'));
      }
      await _db
          .into(_db.chatReviewComments)
          .insert(
            ChatReviewCommentsCompanion.insert(
              id: comment.id,
              chatId: chatId,
              path: comment.path,
              startLine: Value(comment.startLine),
              endLine: Value(comment.endLine),
              side: Value(comment.side.name == 'oldSide' ? 'old' : 'new'),
              quotedCode: Value(comment.quotedCode),
              body: comment.body,
              createdAt: comment.createdAt.toUtc().toIso8601String(),
            ),
          );
      return Success(comment);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to add a review comment.', cause: error),
      );
    }
  }

  @override
  Future<Result<ChatReviewComment>> updateReviewComment(
    String chatId,
    String commentId,
    String body,
  ) async {
    try {
      final updated =
          await (_db.update(_db.chatReviewComments)..where(
                (r) => r.chatId.equals(chatId) & r.id.equals(commentId),
              ))
              .write(ChatReviewCommentsCompanion(body: Value(body)));
      if (updated == 0) {
        return FailureResult(
          NotFoundFailure('Review comment "$commentId" not found.'),
        );
      }
      final comments = await _readReviewComments(chatId);
      return Success(comments.firstWhere((c) => c.id == commentId));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to update a review comment.', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> deleteReviewComment(
    String chatId,
    String commentId,
  ) async {
    try {
      final deleted =
          await (_db.delete(_db.chatReviewComments)..where(
                (r) => r.chatId.equals(chatId) & r.id.equals(commentId),
              ))
              .go();
      if (deleted == 0) {
        return FailureResult(
          NotFoundFailure('Review comment "$commentId" not found.'),
        );
      }
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to delete a review comment.', cause: error),
      );
    }
  }

  Future<List<ChatReviewComment>> _readReviewComments(String chatId) async {
    final rows =
        await (_db.select(_db.chatReviewComments)
              ..where((r) => r.chatId.equals(chatId))
              ..orderBy([
                (r) => OrderingTerm.asc(r.createdAt),
                (r) => OrderingTerm.asc(r.rowId),
              ]))
            .get();
    return [
      for (final row in rows)
        ChatReviewComment(
          id: row.id,
          path: row.path,
          body: row.body,
          createdAt: DateTime.parse(row.createdAt),
          startLine: row.startLine,
          endLine: row.endLine,
          side: row.side == 'old'
              ? ChatReviewCommentSide.oldSide
              : ChatReviewCommentSide.newSide,
          quotedCode: row.quotedCode,
        ),
    ];
  }

  List<ChatReviewComment> _decodeReviewComments(String json) => [
    for (final item in jsonDecode(json) as List)
      ChatReviewComment.fromJson(item as Map<String, Object?>),
  ];

  Future<ChatQueue> _readQueue(String chatId) async {
    final rows =
        await (_db.select(_db.chatQueuedMessages)
              ..where((r) => r.chatId.equals(chatId))
              ..orderBy([(r) => OrderingTerm.asc(r.position)]))
            .get();
    if (rows.isEmpty) return const ChatQueue();
    final files =
        await (_db.select(_db.chatAttachments)
              ..where(
                (r) => r.queuedMessageId.isIn([for (final m in rows) m.id]),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.rowId)]))
            .get();
    final chat = await (_db.select(
      _db.chats,
    )..where((r) => r.id.equals(chatId))).getSingle();
    final pause = chat.queuePauseReason;
    return ChatQueue(
      messages: [
        for (final row in rows)
          ChatQueuedMessage(
            id: row.id,
            text: row.body,
            createdAt: DateTime.parse(row.createdAt),
            attachments: [
              for (final file in files)
                if (file.queuedMessageId == row.id) _attachmentFromRow(file),
            ],
            reviewComments: _decodeReviewComments(row.reviewCommentsJson),
          ),
      ],
      pauseReason: pause == null
          ? null
          : ChatQueuePauseReason.values.byName(pause),
    );
  }

  @override
  Future<Result<int>> markActiveTurnsInterrupted({
    required DateTime now,
  }) async {
    try {
      final count = await _db.transaction(() async {
        // Every queue, also one caught between two turns, so nothing starts by
        // itself after a restart.
        await (_db.update(_db.chats)..where(
              (r) =>
                  r.queuePauseReason.isNull() &
                  r.id.isInQuery(
                    _db.selectOnly(_db.chatQueuedMessages)
                      ..addColumns([_db.chatQueuedMessages.chatId]),
                  ),
            ))
            .write(
              ChatsCompanion(
                queuePauseReason: Value(ChatQueuePauseReason.interrupted.name),
              ),
            );
        return await (_db.update(
          _db.chatTurns,
        )..where((r) => r.status.isIn(['running', 'waiting']))).write(
          ChatTurnsCompanion(
            status: const Value('interrupted'),
            finishedAt: Value(now.toUtc().toIso8601String()),
          ),
        );
      });
      return Success(count);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to mark active chat turns interrupted.',
          cause: error,
        ),
      );
    }
  }

  Future<Map<String, ChatTurnStatus>> _latestTurnStatuses({
    required List<String> chatIds,
  }) async {
    if (chatIds.isEmpty) return const {};
    final rows =
        await (_db.select(_db.chatTurns)
              ..where((r) => r.chatId.isIn(chatIds))
              ..orderBy([(r) => OrderingTerm.desc(r.sequence)]))
            .get();
    final result = <String, ChatTurnStatus>{};
    for (final row in rows) {
      result.putIfAbsent(
        row.chatId,
        () => ChatTurnStatus.values.byName(row.status),
      );
    }
    return result;
  }

  Chat _chatFromRow(ChatRow row, ChatTurnStatus? latestTurnStatus) {
    final harnessId = HarnessId.tryParse(row.harnessId);
    if (harnessId == null) {
      throw FormatException('Unknown harnessId "${row.harnessId}".');
    }
    return Chat(
      id: row.id,
      title: row.title,
      workspaceId: row.workspaceId,
      targetKind: _targetKindFromWire(row.targetKind),
      targetPath: row.targetPath,
      worktreeId: row.worktreeId,
      harnessId: harnessId,
      model: row.model,
      effort: row.effort,
      agentId: row.agentId,
      fullPermissions: row.fullPermissions,
      latestTurnStatus: latestTurnStatus,
      contextUsage: row.contextUsageJson == null
          ? null
          : ChatContextUsage.fromJson(
              jsonDecode(row.contextUsageJson!) as Map<String, Object?>,
            ),
      createdAt: DateTime.parse(row.createdAt),
      updatedAt: DateTime.parse(row.updatedAt),
      lastUsedAt: DateTime.parse(row.lastUsedAt),
    );
  }

  ChatTurn _turnFromRow(ChatTurnRow row) => ChatTurn(
    id: row.id,
    chatId: row.chatId,
    sequence: row.sequence,
    status: ChatTurnStatus.values.byName(row.status),
    errorMessage: row.errorMessage,
    startedAt: DateTime.parse(row.startedAt),
    finishedAt: row.finishedAt == null ? null : DateTime.parse(row.finishedAt!),
    harnessId: row.harnessId == null
        ? null
        : HarnessId.tryParse(row.harnessId!),
    model: row.model,
    effort: row.effort,
    agentId: row.agentId,
  );

  ChatAttachment _attachmentFromRow(ChatAttachmentRow row) => ChatAttachment(
    id: row.id,
    chatId: row.chatId,
    blockId: row.blockId,
    fileName: row.fileName,
    mimeType: row.mimeType,
    sizeBytes: row.sizeBytes,
    kind: ChatAttachmentKind.values.byName(row.kind),
    createdAt: DateTime.parse(row.createdAt),
  );

  static String _targetKindToWire(ChatTargetKind kind) => switch (kind) {
    ChatTargetKind.scratch => 'scratch',
    ChatTargetKind.primaryCheckout => 'primary_checkout',
    ChatTargetKind.worktree => 'worktree',
  };

  static ChatTargetKind _targetKindFromWire(String wire) => switch (wire) {
    'scratch' => ChatTargetKind.scratch,
    'primary_checkout' => ChatTargetKind.primaryCheckout,
    'worktree' => ChatTargetKind.worktree,
    _ => throw FormatException('Unknown ChatTargetKind "$wire".'),
  };
}
