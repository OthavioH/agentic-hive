import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 19 to 20 adding chat tables and indexes with '
      'working FK cascades', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);

    final fresh = AppDatabase.open(dbFile);
    await fresh
        .into(fresh.workspaces)
        .insert(
          WorkspacesCompanion.insert(
            id: 'ws-1',
            name: 'Workspace',
            rootPath: dir.path,
            isGit: false,
            createdAt: '2026-12-06T00:00:00.000Z',
            updatedAt: '2026-12-06T00:00:00.000Z',
          ),
        );

    // Downgrade to v19 by removing the v20 tables and v24 columns.
    await fresh.customStatement('DROP TABLE IF EXISTS chat_pending_questions');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_attachments');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_queued_messages');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_turns');
    await fresh.customStatement('DROP TABLE IF EXISTS chats');
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN paused_duration_ms',
    );
    await fresh.customStatement('ALTER TABLE runs DROP COLUMN paused_since');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 19');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    await reopened
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='chats'",
        )
        .get();

    final tables =
        (await reopened
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type='table' "
                  "AND name LIKE 'chat%'",
                )
                .get())
            .map((r) => r.read<String>('name'))
            .toSet();
    expect(tables, {
      'chats',
      'chat_turns',
      'chat_blocks',
      'chat_attachments',
      'chat_pending_questions',
      'chat_queued_messages',
      'chat_review_comments',
    });

    final indexes =
        (await reopened
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type='index' "
                  "AND name LIKE 'idx_chat%'",
                )
                .get())
            .map((r) => r.read<String>('name'))
            .toSet();
    expect(indexes, {
      'idx_chats_workspace_id',
      'idx_chats_last_used_at',
      'idx_chat_turns_chat_sequence',
      'idx_chat_blocks_chat_sequence',
      'idx_chat_attachments_chat_id',
      'idx_chat_queued_messages_chat_position',
      'idx_chat_review_comments_chat_created_at',
    });

    final ws = await reopened.select(reopened.workspaces).get();
    expect(ws.map((w) => w.id), ['ws-1']);

    // Verify FK cascade from workspaces -> chats.
    await reopened
        .into(reopened.chats)
        .insert(
          ChatsCompanion.insert(
            id: 'chat-1',
            title: 'Test',
            workspaceId: const Value('ws-1'),
            targetKind: 'primary_checkout',
            targetPath: dir.path,
            harnessId: 'claude_code',
            fullPermissions: false,
            createdAt: '2026-12-06T00:00:00.000Z',
            updatedAt: '2026-12-06T00:00:00.000Z',
            lastUsedAt: '2026-12-06T00:00:00.000Z',
          ),
        );
    await (reopened.delete(
      reopened.workspaces,
    )..where((t) => t.id.equals('ws-1'))).go();
    final remainingChats = await reopened.select(reopened.chats).get();
    expect(remainingChats, isEmpty);

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });

  test('migrates schemaVersion 24 to 25 adding pending questions that go away '
      'with their chat', () async {
    final dbFile = databaseFileIn(createTestDir());
    final fresh = AppDatabase.open(dbFile);
    await fresh.customStatement('DROP TABLE chat_pending_questions');
    await fresh.customStatement(
      'ALTER TABLE chats DROP COLUMN context_usage_json',
    );
    await dropMessageQueue(fresh);
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 24');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftChatRepository(reopened);
    final at = DateTime.utc(2026, 12, 26);
    await repo.create(
      Chat(
        id: 'chat-1',
        title: '',
        targetKind: ChatTargetKind.scratch,
        targetPath: 'scratch',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: at,
        updatedAt: at,
        lastUsedAt: at,
      ),
    );
    await repo.startTurn(
      'chat-1',
      turn: ChatTurn(
        id: 'turn-1',
        chatId: 'chat-1',
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: at,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'block-1',
        sequence: 1,
        turnId: 'turn-1',
        createdAt: at,
        text: 'Hi',
      ),
      now: at,
    );
    const question = ChatEventQuestionRequested(
      chatId: 'chat-1',
      turnId: 'turn-1',
      questionId: 'q-1',
      questions: [
        Question(question: 'Color?', suggestions: ['Red']),
      ],
    );
    expect((await repo.savePendingQuestion(question)).isSuccess, isTrue);
    final detail = (await repo.getDetail('chat-1')).valueOrNull!;
    expect(detail.pendingRequests, [question]);

    await repo.delete('chat-1');
    expect(await reopened.select(reopened.chatPendingQuestions).get(), isEmpty);

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });

  test('migrates schemaVersion 25 to 26 adding nullable context_usage_json '
      'column without breaking existing chats', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);
    final fresh = AppDatabase.open(dbFile);
    await fresh
        .into(fresh.chats)
        .insert(
          ChatsCompanion.insert(
            id: 'chat-legacy',
            title: 'Legacy',
            targetKind: 'scratch',
            targetPath: dir.path,
            harnessId: 'claude_code',
            fullPermissions: false,
            createdAt: '2026-12-26T00:00:00.000Z',
            updatedAt: '2026-12-26T00:00:00.000Z',
            lastUsedAt: '2026-12-26T00:00:00.000Z',
          ),
        );
    await fresh.customStatement(
      'ALTER TABLE chats DROP COLUMN context_usage_json',
    );
    await dropMessageQueue(fresh);
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 25');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftChatRepository(reopened);
    final loaded = (await repo.getById('chat-legacy')).valueOrNull!;
    expect(loaded.contextUsage, isNull);

    final usage = ChatContextUsage(
      usedTokens: 19781,
      limitTokens: 1048576,
      inputTokens: 19634,
      outputTokens: 147,
      thoughtTokens: 67,
      model: 'gemini-4-hydrogen',
      updatedAt: DateTime.utc(2026, 12, 27, 12),
    );
    expect(
      (await repo.setContextUsage('chat-legacy', usage)).isSuccess,
      isTrue,
    );
    expect(
      (await repo.getById('chat-legacy')).valueOrNull!.contextUsage,
      usage,
    );
    expect((await repo.setContextUsage('chat-legacy', null)).isSuccess, isTrue);
    expect(
      (await repo.getById('chat-legacy')).valueOrNull!.contextUsage,
      isNull,
    );

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });

  test('migrates schemaVersion 26 to 27 adding the message queue without '
      'touching chats and their attachments', () async {
    final dbFile = databaseFileIn(createTestDir());
    final fresh = AppDatabase.open(dbFile);
    final at = DateTime.utc(2026, 12, 27);
    final chat = Chat(
      id: 'chat-1',
      title: 'Old',
      targetKind: ChatTargetKind.scratch,
      targetPath: 'scratch',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: at,
      updatedAt: at,
      lastUsedAt: at,
    );
    await fresh.customStatement(
      'INSERT INTO chats (id, title, target_kind, target_path, harness_id, '
      'full_permissions, created_at, updated_at, last_used_at) VALUES '
      "('chat-1', 'Old', 'scratch', 'scratch', 'claude_code', 0, "
      "'2026-12-27T00:00:00.000Z', '2026-12-27T00:00:00.000Z', "
      "'2026-12-27T00:00:00.000Z')",
    );
    await fresh.customStatement(
      'INSERT INTO chat_attachments (id, chat_id, stored_file_name, '
      'file_name, mime_type, size_bytes, kind, created_at) VALUES '
      "('att-1', 'chat-1', 'att-1.txt', 'a.txt', 'text/plain', 1, "
      "'document', '2026-12-27T00:00:00.000Z')",
    );
    await dropMessageQueue(fresh);
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 26');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftChatRepository(reopened);
    final old = (await repo.getDetail('chat-1')).valueOrNull!;
    expect(old.chat, chat);
    expect(old.attachments.single.id, 'att-1');
    expect(old.queue, const ChatQueue());

    final message = ChatQueuedMessage(id: 'q-1', text: 'Next', createdAt: at);
    final file = old.attachments.single.copyWith(id: 'att-2');
    final queue = await repo.enqueueMessage(
      'chat-1',
      message,
      attachments: [(file, 'att-2.txt')],
    );
    expect(queue.valueOrNull!.messages, [
      message.copyWith(attachments: [file]),
    ]);
    final paused = await repo.setQueuePause(
      'chat-1',
      ChatQueuePauseReason.stopped,
    );
    expect(paused.valueOrNull!.pauseReason, ChatQueuePauseReason.stopped);

    await repo.delete('chat-1');
    expect(await reopened.select(reopened.chatQueuedMessages).get(), isEmpty);
    expect(await reopened.select(reopened.chatAttachments).get(), isEmpty);
    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });

  test('migrates schemaVersion 20 to 21 adding nullable turn settings columns '
      'without backfill', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);

    final fresh = AppDatabase.open(dbFile);
    await fresh
        .into(fresh.chats)
        .insert(
          ChatsCompanion.insert(
            id: 'chat-1',
            title: 'Legacy',
            targetKind: 'scratch',
            targetPath: dir.path,
            harnessId: 'claude_code',
            fullPermissions: false,
            createdAt: '2026-12-06T00:00:00.000Z',
            updatedAt: '2026-12-06T00:00:00.000Z',
            lastUsedAt: '2026-12-06T00:00:00.000Z',
          ),
        );
    await fresh
        .into(fresh.chatTurns)
        .insert(
          ChatTurnsCompanion.insert(
            id: 'turn-1',
            chatId: 'chat-1',
            sequence: 1,
            status: 'completed',
            startedAt: '2026-12-06T00:00:00.000Z',
          ),
        );

    // Downgrade chat_turns to v20 by dropping the four v21 columns.
    await fresh.customStatement(
      'ALTER TABLE chat_turns DROP COLUMN harness_id',
    );
    await fresh.customStatement('ALTER TABLE chat_turns DROP COLUMN model');
    await fresh.customStatement('ALTER TABLE chat_turns DROP COLUMN effort');
    await fresh.customStatement('ALTER TABLE chat_turns DROP COLUMN agent_id');
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN paused_duration_ms',
    );
    await fresh.customStatement('ALTER TABLE runs DROP COLUMN paused_since');
    await fresh.customStatement(
      'ALTER TABLE chats DROP COLUMN context_usage_json',
    );
    await dropMessageQueue(fresh);
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 20');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final cols = await reopened
        .customSelect('PRAGMA table_info(chat_turns)')
        .get();
    final byName = {
      for (final row in cols)
        row.read<String>('name'): row.read<int>('notnull'),
    };
    expect(byName['harness_id'], 0);
    expect(byName['model'], 0);
    expect(byName['effort'], 0);
    expect(byName['agent_id'], 0);

    final rawTurn = await reopened
        .customSelect(
          'SELECT harness_id, model, effort, agent_id '
          "FROM chat_turns WHERE id = 'turn-1'",
        )
        .getSingle();
    expect(rawTurn.read<String?>('harness_id'), isNull);
    expect(rawTurn.read<String?>('model'), isNull);
    expect(rawTurn.read<String?>('effort'), isNull);
    expect(rawTurn.read<String?>('agent_id'), isNull);

    final repo = DriftChatRepository(reopened);
    final detail = switch (await repo.getDetail('chat-1')) {
      Success(:final value) => value,
      FailureResult(:final failure) => fail('Unexpected failure: $failure'),
    };
    expect(detail.turns, hasLength(1));
    expect(detail.turns.single.harnessId, isNull);
    expect(detail.turns.single.model, isNull);
    expect(detail.turns.single.effort, isNull);
    expect(detail.turns.single.agentId, isNull);

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
