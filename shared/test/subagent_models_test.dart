import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 28, 10, 30);

  group('Subagent shared models', () {
    test('Subagent round-trips through JSON', () {
      final subagent = Subagent(
        id: 'sub-1',
        ownerKind: SubagentOwnerKind.chat,
        chatId: 'chat-1',
        name: 'worker-a',
        task: 'Implement helper',
        harnessId: HarnessId.codex,
        model: 'gpt-5.4',
        effort: 'high',
        agentId: 'reviewer',
        fullPermissions: true,
        targetPath: '/repo/worktrees/sub-1',
        worktreePath: '/repo/worktrees/sub-1',
        worktreeBranch: 'subagent/worker-a-sub1',
        status: SubagentStatus.finished,
        finalAnswer: 'Done.',
        createdAt: now,
        updatedAt: now,
        finishedAt: now,
      );

      final decoded = Subagent.fromJson(subagent.toJson());
      expect(decoded, equals(subagent));
    });

    test('SubagentEventPayload variants round-trip through JSON', () {
      final subagent = Subagent(
        id: 'sub-2',
        ownerKind: SubagentOwnerKind.runNode,
        runId: 'run-1',
        nodeId: 'node-1',
        attempt: 1,
        name: 'worker-b',
        task: 'Audit',
        harnessId: HarnessId.antigravity,
        fullPermissions: false,
        targetPath: '/repo',
        status: SubagentStatus.running,
        createdAt: now,
        updatedAt: now,
      );

      final events = <SubagentEventPayload>[
        SubagentEventPayload.upserted(subagent: subagent),
        SubagentEventPayload.blockUpserted(
          subagentId: 'sub-2',
          block: ChatBlock.agentMessage(
            id: 'blk-1',
            sequence: 1,
            createdAt: now,
            markdown: 'Working...',
          ),
        ),
        const SubagentEventPayload.markdownDelta(
          subagentId: 'sub-2',
          blockId: 'blk-1',
          text: ' more',
        ),
        const SubagentEventPayload.thinkingDelta(
          subagentId: 'sub-2',
          blockId: 'blk-2',
          text: 'thinking',
        ),
        const SubagentEventPayload.permissionRequested(
          subagentId: 'sub-2',
          requestId: 'req-1',
          toolTitle: 'Run shell',
          subagentName: 'worker-b',
          options: [
            ChatPermissionOption(
              optionId: 'allow',
              name: 'Allow once',
              kind: 'allow_once',
            ),
          ],
        ),
        const SubagentEventPayload.permissionResolved(
          subagentId: 'sub-2',
          requestId: 'req-1',
          optionId: 'allow',
        ),
      ];

      for (final event in events) {
        expect(SubagentEventPayload.fromJson(event.toJson()), equals(event));
      }
    });

    test('ChatBlock.subagentStarted round-trips through JSON', () {
      final block = ChatBlock.subagentStarted(
        id: 'blk-sub',
        sequence: 3,
        createdAt: now,
        subagentId: 'sub-1',
        name: 'codex-helper',
        harnessId: HarnessId.codex,
        model: 'gpt-5.4',
        effort: 'medium',
        agentId: 'coder',
        branch: 'subagent/codex-helper-1234',
      );
      expect(ChatBlock.fromJson(block.toJson()), equals(block));
    });
  });
}
