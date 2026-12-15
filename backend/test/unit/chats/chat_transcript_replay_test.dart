import 'package:agentic_hive_backend/src/domain/chats/chat_transcript_replay.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final ts = DateTime.utc(2026, 12, 7, 10);

  group('buildChatTranscriptReplay', () {
    test('returns null when blocks are empty or have only dividers', () {
      expect(
        buildChatTranscriptReplay(const [], attachments: const {}),
        isNull,
      );

      expect(
        buildChatTranscriptReplay([
          ChatBlock.divider(
            id: 'd1',
            sequence: 1,
            createdAt: ts,
            kind: ChatDividerKind.sessionRestored,
          ),
        ], attachments: const {}),
        isNull,
      );
    });

    test('orders turns and blocks by sequence and formats each type', () {
      final blocks = <ChatBlock>[
        // Out-of-order blocks across two turns plus skipped block types.
        ChatBlock.agentMessage(
          id: 'b4',
          sequence: 6,
          createdAt: ts,
          turnId: 't2',
          markdown: 'Done.',
        ),
        ChatBlock.userMessage(
          id: 'b3',
          sequence: 5,
          createdAt: ts,
          turnId: 't2',
          text: 'Second turn',
        ),
        ChatBlock.divider(
          id: 'd1',
          sequence: 4,
          createdAt: ts,
          kind: ChatDividerKind.harnessChanged,
          label: 'Codex',
        ),
        ChatBlock.toolCall(
          id: 'tc2',
          sequence: 3,
          createdAt: ts,
          turnId: 't1',
          toolCallId: 'call-2',
          title: '',
          kind: 'read',
        ),
        ChatBlock.toolCall(
          id: 'tc1',
          sequence: 2,
          createdAt: ts,
          turnId: 't1',
          toolCallId: 'call-1',
          title: 'Edit file',
          status: 'completed',
          paths: ['/a.dart', '/b.dart'],
        ),
        ChatBlock.thought(
          id: 'th1',
          sequence: 1,
          createdAt: ts,
          turnId: 't1',
          text: 'internal reasoning',
        ),
        ChatBlock.plan(
          id: 'pl1',
          sequence: 1,
          createdAt: ts,
          turnId: 't1',
          items: [
            const ChatPlanItem(
              content: 'step 1',
              status: ChatPlanItemStatus.completed,
            ),
          ],
        ),
        ChatBlock.editedFiles(
          id: 'ef1',
          sequence: 1,
          createdAt: ts,
          turnId: 't1',
          paths: ['/a.dart'],
        ),
        ChatBlock.userMessage(
          id: 'b1',
          sequence: 0,
          createdAt: ts,
          turnId: 't1',
          text: 'First turn',
          attachmentIds: ['att-1'],
        ),
        ChatBlock.agentMessage(
          id: 'b2',
          sequence: 3,
          createdAt: ts,
          turnId: 't1',
          markdown: '',
        ),
      ];

      final replay = buildChatTranscriptReplay(
        blocks,
        attachments: const {
          'att-1': (path: '/tmp/notes.txt', fileName: 'notes.txt'),
        },
      );

      expect(replay, isNotNull);
      expect(
        replay,
        '# Conversation so far\n'
        'The messages below happened earlier in this chat. '
        'Continue from where it left off.\n\n'
        '## User\n'
        'First turn\n'
        'Attachments:\n'
        '- /tmp/notes.txt (notes.txt)\n\n'
        '- Tool: Edit file [completed] — /a.dart, /b.dart\n\n'
        '- Tool: read [pending]\n\n'
        '## Agent\n\n\n'
        '## User\n'
        'Second turn\n\n'
        '## Agent\n'
        'Done.',
      );
      expect(replay, isNot(contains('internal reasoning')));
      expect(replay, isNot(contains('step 1')));
      expect(replay, isNot(contains('Codex')));
    });

    test('tool call with no title, kind, status, or paths uses defaults', () {
      final replay = buildChatTranscriptReplay([
        ChatBlock.toolCall(
          id: 'tc1',
          sequence: 1,
          createdAt: ts,
          turnId: 't1',
          toolCallId: 'c1',
          title: '',
        ),
      ], attachments: const {});

      expect(replay, contains('- Tool: tool [pending]'));
    });

    test(
      'drops oldest turns when exceeding maxChars and adds omission note',
      () {
        final blocks = <ChatBlock>[
          for (var i = 1; i <= 3; i++)
            ChatBlock.userMessage(
              id: 'u$i',
              sequence: i,
              createdAt: ts,
              turnId: 't$i',
              text: 'Turn $i ${'x' * 60}',
            ),
        ];

        final replay = buildChatTranscriptReplay(
          blocks,
          attachments: const {},
          maxChars: 240,
        );

        expect(replay, isNotNull);
        expect(replay!.length, lessThanOrEqualTo(240));
        expect(
          replay,
          contains('_2 earlier turn(s) omitted to fit the size limit._'),
        );
        expect(replay, isNot(contains('Turn 1')));
        expect(replay, isNot(contains('Turn 2')));
        expect(replay, contains('Turn 3'));
      },
    );

    test('drops even newest turn when it alone exceeds maxChars', () {
      final blocks = <ChatBlock>[
        ChatBlock.userMessage(
          id: 'u1',
          sequence: 1,
          createdAt: ts,
          turnId: 't1',
          text: 'x' * 500,
        ),
      ];

      final replay = buildChatTranscriptReplay(
        blocks,
        attachments: const {},
        maxChars: 200,
      );

      expect(replay, isNotNull);
      expect(
        replay,
        '# Conversation so far\n'
        'The messages below happened earlier in this chat. '
        'Continue from where it left off.\n\n'
        '_1 earlier turn(s) omitted to fit the size limit._',
      );
    });

    test('enforces default chatReplayMaxChars of 200000', () {
      expect(chatReplayMaxChars, 200000);
      final blocks = <ChatBlock>[
        for (var i = 1; i <= 3; i++)
          ChatBlock.userMessage(
            id: 'u$i',
            sequence: i,
            createdAt: ts,
            turnId: 't$i',
            text: 'Turn $i ${'a' * 90000}',
          ),
      ];

      final replay = buildChatTranscriptReplay(blocks, attachments: const {});

      expect(replay, isNotNull);
      expect(replay!.length, lessThanOrEqualTo(chatReplayMaxChars));
      expect(
        replay,
        contains('_1 earlier turn(s) omitted to fit the size limit._'),
      );
      expect(replay, isNot(contains('Turn 1 ')));
      expect(replay, contains('Turn 2 '));
      expect(replay, contains('Turn 3 '));
    });
  });
}
