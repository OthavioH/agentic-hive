import 'package:agentic_hive_frontend/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  ChatDetail baseDetail({
    String chatId = 'c1',
    List<ChatTurn> turns = const <ChatTurn>[],
    List<ChatBlock> blocks = const <ChatBlock>[],
  }) {
    return ChatDetail(
      chat: Chat(
        id: chatId,
        title: 'Test chat',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/chat',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      ),
      turns: turns,
      blocks: blocks,
      attachments: const <ChatAttachment>[],
    );
  }

  group('applyChatEvent', () {
    test('blockUpserted inserts, replaces by id, and sorts by sequence', () {
      final block2 = ChatBlock.agentMessage(
        id: 'b2',
        sequence: 2,
        createdAt: now,
        markdown: 'Second',
      );
      final block1 = ChatBlock.userMessage(
        id: 'b1',
        sequence: 1,
        createdAt: now,
        text: 'First',
      );
      final block2Updated = ChatBlock.agentMessage(
        id: 'b2',
        sequence: 2,
        createdAt: now,
        markdown: 'Second updated',
      );

      var detail = baseDetail();
      detail = applyChatEvent(
        detail,
        ChatEventPayload.blockUpserted(chatId: 'c1', block: block2),
      );
      detail = applyChatEvent(
        detail,
        ChatEventPayload.blockUpserted(chatId: 'c1', block: block1),
      );
      expect(detail.blocks.map((b) => b.id).toList(), <String>['b1', 'b2']);

      detail = applyChatEvent(
        detail,
        ChatEventPayload.blockUpserted(chatId: 'c1', block: block2Updated),
      );
      expect(detail.blocks, hasLength(2));
      expect(
        (detail.blocks[1] as ChatBlockAgentMessage).markdown,
        'Second updated',
      );
    });

    test('markdownDelta appends text to matching agentMessage block', () {
      final detail = baseDetail(
        blocks: <ChatBlock>[
          ChatBlock.agentMessage(
            id: 'b1',
            sequence: 1,
            createdAt: now,
            markdown: 'Hello',
          ),
        ],
      );

      final updated = applyChatEvent(
        detail,
        const ChatEventPayload.markdownDelta(
          chatId: 'c1',
          turnId: 't1',
          blockId: 'b1',
          text: ' world',
        ),
      );

      expect(
        (updated.blocks.single as ChatBlockAgentMessage).markdown,
        'Hello world',
      );
    });

    test('thinkingDelta appends text to matching thought block', () {
      final detail = baseDetail(
        blocks: <ChatBlock>[
          ChatBlock.thought(
            id: 'th1',
            sequence: 1,
            createdAt: now,
            text: 'Step 1',
          ),
        ],
      );

      final updated = applyChatEvent(
        detail,
        const ChatEventPayload.thinkingDelta(
          chatId: 'c1',
          turnId: 't1',
          blockId: 'th1',
          text: '\nStep 2',
        ),
      );

      expect(
        (updated.blocks.single as ChatBlockThought).text,
        'Step 1\nStep 2',
      );
    });

    test('returns input unchanged when delta blockId is unknown', () {
      final detail = baseDetail();

      final updated = applyChatEvent(
        detail,
        const ChatEventPayload.markdownDelta(
          chatId: 'c1',
          turnId: 't1',
          blockId: 'missing',
          text: 'delta',
        ),
      );

      expect(identical(updated, detail), isTrue);
    });

    test('ignores events for another chatId', () {
      final detail = baseDetail();

      final updated = applyChatEvent(
        detail,
        ChatEventPayload.blockUpserted(
          chatId: 'other',
          block: ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            createdAt: now,
            text: 'Other',
          ),
        ),
      );

      expect(identical(updated, detail), isTrue);
    });

    test('turnStarted inserts and turnFinished replaces turn by id', () {
      final running = ChatTurn(
        id: 't1',
        chatId: 'c1',
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: now,
      );
      final completed = running.copyWith(
        status: ChatTurnStatus.completed,
        finishedAt: DateTime.utc(2026, 12, 7, 10, 0, 5),
      );

      var detail = baseDetail();
      detail = applyChatEvent(
        detail,
        ChatEventPayload.turnStarted(chatId: 'c1', turn: running),
      );
      expect(detail.turns, hasLength(1));
      expect(detail.turns.single.status, ChatTurnStatus.running);

      detail = applyChatEvent(
        detail,
        ChatEventPayload.turnFinished(chatId: 'c1', turn: completed),
      );
      expect(detail.turns, hasLength(1));
      expect(detail.turns.single.status, ChatTurnStatus.completed);
    });

    test('blockUpserted merges new attachments and deduplicates by id', () {
      final existingAtt = ChatAttachment(
        id: 'att-1',
        chatId: 'c1',
        blockId: 'b1',
        fileName: 'a.png',
        mimeType: 'image/png',
        sizeBytes: 10,
        kind: ChatAttachmentKind.image,
        createdAt: now,
      );
      final newAtt = ChatAttachment(
        id: 'att-2',
        chatId: 'c1',
        blockId: 'b2',
        fileName: 'b.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 20,
        kind: ChatAttachmentKind.document,
        createdAt: now,
      );
      final detail = baseDetail().copyWith(
        attachments: <ChatAttachment>[existingAtt],
      );

      final updated = applyChatEvent(
        detail,
        ChatEventPayload.blockUpserted(
          chatId: 'c1',
          block: ChatBlock.userMessage(
            id: 'b2',
            sequence: 2,
            createdAt: now,
            text: '',
            attachmentIds: const <String>['att-1', 'att-2'],
          ),
          attachments: <ChatAttachment>[existingAtt, newAtt],
        ),
      );

      expect(updated.attachments, <ChatAttachment>[existingAtt, newAtt]);
    });
  });
}
