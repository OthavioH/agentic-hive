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
                ..where((r) => r.chatId.equals(id))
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
        ),
      );
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to load detail for chat "$id".',
          cause: error,
        ),
      );
    }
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
                        (r.sequence.isBiggerOrEqualValue(turn.sequence) |
                            r.status.isIn(['running', 'waiting'])),
                  )
                  ..limit(1))
                .get();
        if (conflicting.isNotEmpty) {
          return const FailureResult(
            ConflictFailure('A turn is already running in this chat.'),
          );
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
        for (final (att, storedFileName) in attachments) {
          await _db
              .into(_db.chatAttachments)
              .insert(
                ChatAttachmentsCompanion.insert(
                  id: att.id,
                  chatId: att.chatId,
                  blockId: Value(att.blockId),
                  storedFileName: storedFileName,
                  fileName: att.fileName,
                  mimeType: att.mimeType,
                  sizeBytes: att.sizeBytes,
                  kind: att.kind.name,
                  createdAt: att.createdAt.toUtc().toIso8601String(),
                ),
              );
        }
        var derivedTitle = chatRow.title;
        if (derivedTitle.isEmpty && userMessage != null) {
          derivedTitle = chatTitleFromMessage(userMessage.text);
          if (derivedTitle.isEmpty && attachments.isNotEmpty) {
            derivedTitle = chatTitleFromMessage(attachments.first.$1.fileName);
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
      await _db.batch((batch) {
        for (final (att, storedFileName) in items) {
          batch.insert(
            _db.chatAttachments,
            ChatAttachmentsCompanion.insert(
              id: att.id,
              chatId: att.chatId,
              blockId: Value(att.blockId),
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
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to add chat attachments.', cause: error),
      );
    }
  }

  @override
  Future<Result<int>> markActiveTurnsInterrupted({
    required DateTime now,
  }) async {
    try {
      final count =
          await (_db.update(
            _db.chatTurns,
          )..where((r) => r.status.isIn(['running', 'waiting']))).write(
            ChatTurnsCompanion(
              status: const Value('interrupted'),
              finishedAt: Value(now.toUtc().toIso8601String()),
            ),
          );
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
