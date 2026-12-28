@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test(
    'Backend.start marks running and waiting chat turns interrupted',
    () async {
      final dataDir = (await createTempDir()).path;
      final at = DateTime.utc(2026, 12, 6, 10);
      final queuedFile = ChatAttachment(
        id: 'att-q',
        chatId: 'chat-1',
        fileName: 'spec.txt',
        mimeType: 'text/plain',
        sizeBytes: 1,
        kind: ChatAttachmentKind.document,
        createdAt: at,
      );
      const question = ChatEventQuestionRequested(
        chatId: 'chat-2',
        turnId: 't-ask',
        questionId: 'q-1',
        questions: [Question(question: 'Color?')],
      );
      final db = AppDatabase.open(File(configFor(dataDir).databasePath));
      try {
        final repo = DriftChatRepository(db);
        await repo.create(
          Chat(
            id: 'chat-1',
            title: 'Active chat',
            targetKind: ChatTargetKind.scratch,
            targetPath: dataDir,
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
            id: 't-run',
            chatId: 'chat-1',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: at,
          ),
          userMessage: ChatBlockUserMessage(
            id: 'b-1',
            sequence: 1,
            turnId: 't-run',
            createdAt: at,
            text: 'one',
          ),
          now: at,
        );
        await repo.startTurn(
          'chat-1',
          turn: ChatTurn(
            id: 't-wait',
            chatId: 'chat-1',
            sequence: 2,
            status: ChatTurnStatus.waiting,
            startedAt: at,
          ),
          userMessage: ChatBlockUserMessage(
            id: 'b-2',
            sequence: 2,
            turnId: 't-wait',
            createdAt: at,
            text: 'two',
          ),
          now: at,
        );
        await repo.startTurn(
          'chat-1',
          turn: ChatTurn(
            id: 't-done',
            chatId: 'chat-1',
            sequence: 3,
            status: ChatTurnStatus.completed,
            startedAt: at,
            finishedAt: at,
          ),
          userMessage: ChatBlockUserMessage(
            id: 'b-3',
            sequence: 3,
            turnId: 't-done',
            createdAt: at,
            text: 'three',
          ),
          now: at,
        );
        await repo.create(
          Chat(
            id: 'chat-2',
            title: 'Asking chat',
            targetKind: ChatTargetKind.scratch,
            targetPath: dataDir,
            harnessId: HarnessId.claudeCode,
            fullPermissions: false,
            createdAt: at,
            updatedAt: at,
            lastUsedAt: at,
          ),
        );
        await repo.startTurn(
          'chat-2',
          turn: ChatTurn(
            id: 't-ask',
            chatId: 'chat-2',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: at,
          ),
          userMessage: ChatBlockUserMessage(
            id: 'b-ask',
            sequence: 1,
            turnId: 't-ask',
            createdAt: at,
            text: 'ask',
          ),
          now: at,
        );
        await repo.savePendingQuestion(question);
        for (final chatId in ['chat-1', 'chat-2']) {
          final queued = await repo.enqueueMessage(
            chatId,
            ChatQueuedMessage(id: 'q-$chatId', text: 'next', createdAt: at),
            attachments: [if (chatId == 'chat-1') (queuedFile, 'att-q.txt')],
          );
          expect(queued.valueOrNull!.pauseReason, isNull);
        }
      } finally {
        await db.close();
      }

      final backend = await startBackend(dataDir);
      final client = openClient(backend.socketPath);

      final res = await client.get('/api/v1/chats/chat-1');
      expect(res.statusCode, 200);
      final detail = ChatDetail.fromJson(res.json);
      expect(detail.turns[0].status, ChatTurnStatus.interrupted);
      expect(detail.turns[0].finishedAt, isNotNull);
      expect(detail.turns[1].status, ChatTurnStatus.interrupted);
      expect(detail.turns[1].finishedAt, isNotNull);
      expect(detail.turns[2].status, ChatTurnStatus.completed);
      expect(detail.turns[2].finishedAt, at);
      expect(detail.pendingRequests, isEmpty);

      final asking = ChatDetail.fromJson(
        (await client.get('/api/v1/chats/chat-2')).json,
      );
      expect(asking.turns.single.status, ChatTurnStatus.interrupted);
      expect(asking.pendingRequests, [question]);

      // The queue survives and waits, also when the last turn had finished.
      for (final restored in [detail, asking]) {
        expect(restored.queue.messages.single.text, 'next');
        expect(restored.queue.pauseReason, ChatQueuePauseReason.interrupted);
      }
      expect(detail.turns, hasLength(3));
      expect(detail.queue.messages.single.attachments, [queuedFile]);
    },
  );
}
