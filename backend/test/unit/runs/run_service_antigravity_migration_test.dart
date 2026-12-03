import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_normalizer.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../engine/support/engine_harness.dart';

final class _FakeProcessRunner implements ProcessRunner {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeProcessLauncher implements DuplexProcessLauncher {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeResultContract implements ResultContract {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentPromptResolver implements AgentPromptResolver {
  const new();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
  @override
  Future<Result<Workspace>> getById(String id) async => Success(
    Workspace(
      id: id,
      name: 'Workspace',
      rootPath: '.',
      isGit: false,
      createdAt: DateTime.utc(2026, 12, 2, 12),
      updatedAt: DateTime.utc(2026, 12, 2, 12),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SingleWorkflowRepository implements WorkflowRepository {
  new(this.workflow);

  final Workflow workflow;

  @override
  Future<Result<Workflow>> getById(String id) async => Success(workflow);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late EngineHarness harness;
  late Workflow savedWorkflow;
  late RunService service;

  setUp(() {
    harness = EngineHarness();
    savedWorkflow = Workflow(
      id: 'wf-1',
      name: 'Antigravity Migration Run Test',
      entryNodeId: 'c',
      edges: const <WorkflowEdge>[],
      createdAt: DateTime.utc(2026, 12, 2, 12),
      updatedAt: DateTime.utc(2026, 12, 2, 12),
      nodes: const <WorkflowNode>[
        WorkflowNode(
          id: 'a',
          type: NodeTypeId.antigravity,
          label: 'Antigravity',
          position: WorkflowPosition(x: 0, y: 0),
          config: <String, Object?>{'model': 'gemini-4-neon-medium'},
        ),
        WorkflowNode(
          id: 'c',
          type: NodeTypeId.command,
          label: 'Command',
          position: WorkflowPosition(x: 100, y: 0),
          config: <String, Object?>{'command': 'echo hi'},
        ),
      ],
    );
    final registry = NodeRegistry()
      ..register(
        NodeDescriptors.antigravity,
        () => AntigravityNode(
          sessionGate: AcpSessionGate(),
          processLauncher: const _FakeProcessLauncher(),
          resultContract: const _FakeResultContract(),
          agentPromptResolver: const _FakeAgentPromptResolver(),
        ),
      );
    service = RunService(
      runs: harness.runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(),
        capabilities: const WorkspaceCapabilitiesService(
          GitClient(_FakeProcessRunner()),
        ),
      ),
      workflows: _SingleWorkflowRepository(savedWorkflow),
      engine: harness.engine,
      normalizer: WorkflowNormalizer(registry),
    );
  });

  StartRunRequest makeRequest({Map<String, NodeOverride>? nodeOverrides}) =>
      StartRunRequest(
        workflowId: 'wf-1',
        workspaceId: 'ws-1',
        nodeOverrides: nodeOverrides,
      );

  test(
    'migrates saved Antigravity node config in frozen workflowDefinition',
    () async {
      final result = await service.startRun(makeRequest());
      expect(result, isA<Success<Run>>());
      final run = result.valueOrNull!;
      final agy = run.workflowDefinition.nodes.firstWhere((n) => n.id == 'a');
      expect(agy.config, {'model': 'gemini-4-neon', 'effort': 'medium'});
      await service.waitForActiveExecutions();
    },
  );

  test('does not migrate NodeOverride model value', () async {
    final result = await service.startRun(
      makeRequest(
        nodeOverrides: const {'a': NodeOverride(model: 'gemini-4-neon-high')},
      ),
    );
    expect(result, isA<Success<Run>>());
    final run = result.valueOrNull!;
    final agy = run.workflowDefinition.nodes.firstWhere((n) => n.id == 'a');
    expect(agy.config, {'model': 'gemini-4-neon-high', 'effort': 'medium'});
    await service.waitForActiveExecutions();
  });
}
