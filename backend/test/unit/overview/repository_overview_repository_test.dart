import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/overview/repository_overview_repository.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../engine/support/in_memory_repositories.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 10);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  Workflow makeWorkflow(List<WorkflowNode> nodes) => Workflow(
    id: 'wf-1',
    name: 'Flow',
    nodes: nodes,
    edges: const [],
    entryNodeId: nodes.first.id,
    createdAt: t0,
    updatedAt: t0,
  );

  WorkflowNode node(String id, {String type = NodeTypeId.claudeCode}) =>
      WorkflowNode(
        id: id,
        type: type,
        label: id,
        position: const WorkflowPosition(x: 0, y: 0),
      );

  group('RepositoryOverviewRepository pause accounting', () {
    late InMemoryRunRepository runs;
    late InMemoryRunEventRepository events;
    late InMemoryPauseRepository pauses;
    late RepositoryOverviewRepository overview;

    setUp(() {
      runs = InMemoryRunRepository();
      events = InMemoryRunEventRepository();
      pauses = InMemoryPauseRepository();
      overview = RepositoryOverviewRepository(
        runs: runs,
        events: events,
        pauses: pauses,
        agents: _EmptyAgentRepository(),
      );
    });

    test('ActiveRunSummary carries pausedDurationMs and pausedSince', () async {
      await runs.create(
        Run(
          id: 'run-1',
          workflowName: 'Flow',
          workflowDefinition: makeWorkflow([node('n1')]),
          workspaceRoot: '/ws',
          status: RunStatus.paused,
          startedAt: t0,
          pausedDurationMs: 12000,
          pausedSince: at(40),
        ),
      );

      final snapshot = (await overview.getSnapshot(now: at(60))).valueOrNull!;
      expect(snapshot.activeRuns, hasLength(1));
      expect(snapshot.activeRuns.single.pausedDurationMs, 12000);
      expect(snapshot.activeRuns.single.pausedSince, at(40));
    });

    test('running node excludes answered pauses, merges overlaps, and ignores '
        'pauses from earlier attempts', () async {
      await runs.create(
        Run(
          id: 'run-1',
          workflowName: 'Flow',
          workflowDefinition: makeWorkflow([node('n1')]),
          workspaceRoot: '/ws',
          status: RunStatus.running,
          startedAt: t0,
        ),
      );

      // Attempt 1 started at 0s, had a pause at 5s..8s (should be ignored).
      await events.append(
        id: 'ev-1',
        runId: 'run-1',
        type: RunEventType.nodeStarted,
        nodeId: 'n1',
        createdAt: at(0),
      );
      await pauses.create(
        Pause(
          id: 'p-old',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.askHuman,
          status: PauseStatus.answered,
          createdAt: at(5),
          answeredAt: at(8),
        ),
      );

      // Attempt 2 started at 10s.
      await events.append(
        id: 'ev-2',
        runId: 'run-1',
        type: RunEventType.nodeStarted,
        nodeId: 'n1',
        createdAt: at(10),
      );
      // Overlapping answered pauses: [20s, 40s] and [30s, 55s] -> 35s total.
      await pauses.create(
        Pause(
          id: 'p-1',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.askHuman,
          status: PauseStatus.answered,
          createdAt: at(20),
          answeredAt: at(40),
        ),
      );
      await pauses.create(
        Pause(
          id: 'p-2',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.permissionRequest,
          status: PauseStatus.answered,
          createdAt: at(30),
          answeredAt: at(55),
        ),
      );

      final snapshot = (await overview.getSnapshot(now: at(70))).valueOrNull!;
      final active = snapshot.activeNodes.single;
      expect(active.status, ActiveNodeStatus.running);
      expect(active.startedAt, at(10));
      expect(active.pausedDurationMs, 35000);
      expect(active.pausedSince, isNull);
    });

    test('paused ask_human node sets pausedSince to open group start and keeps '
        'prior closed pausedDurationMs', () async {
      await runs.create(
        Run(
          id: 'run-1',
          workflowName: 'Flow',
          workflowDefinition: makeWorkflow([node('n1')]),
          workspaceRoot: '/ws',
          status: RunStatus.paused,
          startedAt: t0,
        ),
      );
      await events.append(
        id: 'ev-1',
        runId: 'run-1',
        type: RunEventType.nodeStarted,
        nodeId: 'n1',
        createdAt: at(10),
      );
      await pauses.create(
        Pause(
          id: 'p-closed',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.askHuman,
          status: PauseStatus.answered,
          createdAt: at(15),
          answeredAt: at(25), // 10s
        ),
      );
      await pauses.create(
        Pause(
          id: 'p-open-1',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.askHuman,
          status: PauseStatus.pending,
          createdAt: at(40),
        ),
      );
      await pauses.create(
        Pause(
          id: 'p-open-2',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'n1',
          nodeLabel: 'n1',
          kind: PauseKind.permissionRequest,
          status: PauseStatus.pending,
          createdAt: at(45),
        ),
      );

      final snapshot = (await overview.getSnapshot(now: at(90))).valueOrNull!;
      final active = snapshot.activeNodes.single;
      expect(active.status, ActiveNodeStatus.paused);
      expect(active.startedAt, at(10));
      expect(active.pausedDurationMs, 10000);
      expect(active.pausedSince, at(40));
    });

    test('humanApproval without node.started has startedAt == pausedSince and '
        'pausedDurationMs == 0', () async {
      await runs.create(
        Run(
          id: 'run-1',
          workflowName: 'Flow',
          workflowDefinition: makeWorkflow([
            node('gate', type: NodeTypeId.humanApproval),
          ]),
          workspaceRoot: '/ws',
          status: RunStatus.paused,
          startedAt: t0,
        ),
      );
      await pauses.create(
        Pause(
          id: 'p-gate',
          runId: 'run-1',
          workflowName: 'Flow',
          nodeId: 'gate',
          nodeLabel: 'gate',
          kind: PauseKind.humanApproval,
          status: PauseStatus.pending,
          createdAt: at(20),
        ),
      );

      final snapshot = (await overview.getSnapshot(now: at(80))).valueOrNull!;
      final active = snapshot.activeNodes.single;
      expect(active.status, ActiveNodeStatus.paused);
      expect(active.startedAt, at(20));
      expect(active.pausedSince, at(20));
      expect(active.pausedDurationMs, 0);
    });
  });
}

final class _EmptyAgentRepository implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> list() async => const Success([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
