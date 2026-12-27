import 'package:agentic_hive_frontend/domain/chats/chat_task_list.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime.utc(2026, 12, 27, 12);

ChatDetail _detail({
  List<ChatTurn> turns = const <ChatTurn>[],
  List<ChatBlock> blocks = const <ChatBlock>[],
}) => ChatDetail(
  chat: Chat(
    id: 'c1',
    title: 'Task list test',
    harnessId: HarnessId.claudeCode,
    targetKind: ChatTargetKind.scratch,
    targetPath: '/repo',
    fullPermissions: false,
    createdAt: _now,
    updatedAt: _now,
    lastUsedAt: _now,
  ),
  turns: turns,
  blocks: blocks,
  attachments: const <ChatAttachment>[],
);

ChatTurn _turn(String id, ChatTurnStatus status, {int sequence = 1}) =>
    ChatTurn(
      id: id,
      chatId: 'c1',
      sequence: sequence,
      status: status,
      startedAt: _now,
      finishedAt: status.isActive ? null : _now,
    );

void main() {
  group('activeChatTaskList', () {
    test('returns null when there are no plan blocks', () {
      expect(activeChatTaskList(_detail()), isNull);
    });

    test('returns null when latest plan block is empty', () {
      final detail = _detail(
        turns: <ChatTurn>[_turn('t1', ChatTurnStatus.running)],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[],
          ),
        ],
      );

      expect(activeChatTaskList(detail), isNull);
    });

    test('picks the first in-progress item and counts completed items', () {
      final detail = _detail(
        turns: <ChatTurn>[_turn('t1', ChatTurnStatus.running)],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect code',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Implement fix',
                status: ChatPlanItemStatus.inProgress,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
        ],
      );

      final list = activeChatTaskList(detail);
      expect(list, isNotNull);
      expect(list!.currentTask, 'Implement fix');
      expect(list.currentStatus, ChatPlanItemStatus.inProgress);
      expect(list.completedCount, 1);
      expect(list.totalCount, 3);
    });

    test('falls back to the first pending item when none are in progress', () {
      final detail = _detail(
        turns: <ChatTurn>[_turn('t1', ChatTurnStatus.running)],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect code',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
        ],
      );

      final list = activeChatTaskList(detail);
      expect(list, isNotNull);
      expect(list!.currentTask, 'Run tests');
      expect(list.currentStatus, ChatPlanItemStatus.pending);
      expect(list.completedCount, 1);
      expect(list.totalCount, 2);
    });

    test('stays visible while all tasks are completed if the turn is still '
        'running', () {
      final detail = _detail(
        turns: <ChatTurn>[_turn('t1', ChatTurnStatus.running)],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect code',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.completed,
              ),
            ],
          ),
        ],
      );

      final list = activeChatTaskList(detail);
      expect(list, isNotNull);
      expect(list!.currentTask, 'Run tests');
      expect(list.currentStatus, ChatPlanItemStatus.completed);
      expect(list.completedCount, 2);
      expect(list.totalCount, 2);
    });

    test('disappears when all tasks are completed and the turn has ended', () {
      for (final status in const <ChatTurnStatus>[
        ChatTurnStatus.completed,
        ChatTurnStatus.failed,
        ChatTurnStatus.cancelled,
      ]) {
        final detail = _detail(
          turns: <ChatTurn>[_turn('t1', status)],
          blocks: <ChatBlock>[
            ChatBlock.plan(
              id: 'p1',
              sequence: 1,
              createdAt: _now,
              turnId: 't1',
              items: const <ChatPlanItem>[
                ChatPlanItem(
                  content: 'Inspect code',
                  status: ChatPlanItemStatus.completed,
                ),
                ChatPlanItem(
                  content: 'Run tests',
                  status: ChatPlanItemStatus.completed,
                ),
              ],
            ),
          ],
        );

        expect(activeChatTaskList(detail), isNull, reason: 'status: $status');
      }
    });

    test('stays visible after the turn ends if tasks remain', () {
      final detail = _detail(
        turns: <ChatTurn>[_turn('t1', ChatTurnStatus.completed)],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect code',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Run tests',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
        ],
      );

      final list = activeChatTaskList(detail);
      expect(list, isNotNull);
      expect(list!.currentTask, 'Run tests');
      expect(list.completedCount, 1);
      expect(list.totalCount, 2);
    });

    test('does not revive an earlier completed plan when a new turn '
        'starts', () {
      final detail = _detail(
        turns: <ChatTurn>[
          _turn('t1', ChatTurnStatus.completed),
          _turn('t2', ChatTurnStatus.running, sequence: 2),
        ],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Inspect code',
                status: ChatPlanItemStatus.completed,
              ),
            ],
          ),
        ],
      );

      expect(activeChatTaskList(detail), isNull);
    });

    test('uses the latest plan block across turns', () {
      final detail = _detail(
        turns: <ChatTurn>[
          _turn('t1', ChatTurnStatus.completed),
          _turn('t2', ChatTurnStatus.running, sequence: 2),
        ],
        blocks: <ChatBlock>[
          ChatBlock.plan(
            id: 'p1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Old task',
                status: ChatPlanItemStatus.pending,
              ),
            ],
          ),
          ChatBlock.plan(
            id: 'p2',
            sequence: 2,
            createdAt: _now,
            turnId: 't2',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'New task',
                status: ChatPlanItemStatus.inProgress,
              ),
            ],
          ),
        ],
      );

      final list = activeChatTaskList(detail);
      expect(list, isNotNull);
      expect(list!.currentTask, 'New task');
    });
  });
}
