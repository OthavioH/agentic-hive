import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/headless_harness_nodes.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_normalizer.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_validator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

final class _FakeProcessRunner implements NodeProcessRunner {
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

final class _InMemoryWorkflowRepository implements WorkflowRepository {
  final store = <String, Workflow>{};

  @override
  Future<Result<Workflow>> create(Workflow workflow) async {
    store[workflow.id] = workflow;
    return Success(workflow);
  }

  @override
  Future<Result<void>> delete(String id) async => store.remove(id) == null
      ? FailureResult(NotFoundFailure('Workflow "$id" not found.'))
      : const Success<void>(null);

  @override
  Future<Result<Workflow>> getById(String id) async => store[id] == null
      ? FailureResult(NotFoundFailure('Workflow "$id" not found.'))
      : Success(store[id]!);

  @override
  Future<Result<List<Workflow>>> listAll() async => Success(
    store.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  );

  @override
  Future<Result<Workflow>> update(Workflow workflow) async {
    store[workflow.id] = workflow;
    return Success(workflow);
  }
}

void main() {
  late _InMemoryWorkflowRepository repository;
  late WorkflowService service;
  late DateTime now;

  setUp(() {
    now = DateTime.utc(2026, 12, 2, 12);
    repository = _InMemoryWorkflowRepository();
    final registry = NodeRegistry()
      ..register(
        NodeDescriptors.antigravity,
        () => AntigravityNode(
          sessionGate: AcpSessionGate(),
          processLauncher: const _FakeProcessLauncher(),
          resultContract: const _FakeResultContract(),
          agentPromptResolver: const _FakeAgentPromptResolver(),
        ),
      )
      ..register(
        NodeDescriptors.claudeCode,
        () => const ClaudeCodeNode(
          processRunner: _FakeProcessRunner(),
          resultContract: _FakeResultContract(),
          agentPromptResolver: _FakeAgentPromptResolver(),
        ),
      )
      ..register(
        NodeDescriptors.codex,
        () => const CodexNode(
          processRunner: _FakeProcessRunner(),
          resultContract: _FakeResultContract(),
          agentPromptResolver: _FakeAgentPromptResolver(),
        ),
      );
    service = WorkflowService(
      repository: repository,
      validator: WorkflowValidator(nodeRegistry: registry),
      normalizer: WorkflowNormalizer(registry),
      now: () => now,
    );
  });

  Workflow makeWorkflow(List<WorkflowNode> nodes, {String id = 'wf-1'}) =>
      Workflow(
        id: id,
        name: 'Test Workflow',
        nodes: nodes,
        edges: const [],
        entryNodeId: nodes.first.id,
        createdAt: now,
        updatedAt: now,
      );

  WorkflowNode agyNode(String id, JsonMap config) => WorkflowNode(
    id: id,
    type: NodeTypeId.antigravity,
    label: 'Agy $id',
    position: const WorkflowPosition(x: 0, y: 0),
    config: config,
  );

  group('Antigravity model suffix migration on workflow read', () {
    for (final level in ['low', 'medium', 'high', 'xhigh']) {
      test('splits -$level suffix into model and effort', () async {
        final stored = makeWorkflow([
          agyNode('n1', {'model': 'gemini-4-neon-$level'}),
        ]);
        repository.store[stored.id] = stored;

        final response = (await service.getWorkflow(stored.id)).valueOrNull!;
        expect(response.workflow.nodes.single.config, {
          'model': 'gemini-4-neon',
          'effort': level,
        });
      });
    }

    test('trims surrounding whitespace on model before matching', () async {
      final stored = makeWorkflow([
        agyNode('n1', {'model': '  gemini-4-neon-xhigh  '}),
      ]);
      repository.store[stored.id] = stored;

      final response = (await service.getWorkflow(stored.id)).valueOrNull!;
      expect(response.workflow.nodes.single.config, {
        'model': 'gemini-4-neon',
        'effort': 'xhigh',
      });
    });

    test('replaces blank effort with suffix level', () async {
      final stored = makeWorkflow([
        agyNode('n1', {'model': 'gemini-4-neon-medium', 'effort': '   '}),
      ]);
      repository.store[stored.id] = stored;

      final response = (await service.getWorkflow(stored.id)).valueOrNull!;
      expect(response.workflow.nodes.single.config, {
        'model': 'gemini-4-neon',
        'effort': 'medium',
      });
    });

    test('keeps explicit non-blank effort and strips suffix', () async {
      final stored = makeWorkflow([
        agyNode('n1', {'model': 'gemini-4-neon-medium', 'effort': 'high'}),
      ]);
      repository.store[stored.id] = stored;

      final response = (await service.getWorkflow(stored.id)).valueOrNull!;
      expect(response.workflow.nodes.single.config, {
        'model': 'gemini-4-neon',
        'effort': 'high',
      });
    });

    test(
      'leaves non-matching models and missing/non-string models untouched',
      () async {
        final configs = <JsonMap>[
          {'model': 'gemini-pro-orchestrator'},
          {'model': 'gemini-4-neon'},
          {'model': 'x-max'},
          {'model': '-medium'},
          {'model': 'gemini-4-neon-HIGH'},
          {},
          {'model': 123},
        ];
        final stored = makeWorkflow([
          for (var i = 0; i < configs.length; i++) agyNode('n$i', configs[i]),
        ]);
        repository.store[stored.id] = stored;

        final response = (await service.getWorkflow(stored.id)).valueOrNull!;
        for (var i = 0; i < configs.length; i++) {
          expect(response.workflow.nodes[i].config, configs[i]);
        }
      },
    );

    test('leaves non-Antigravity and unknown nodes untouched', () async {
      final stored = makeWorkflow([
        const WorkflowNode(
          id: 'c1',
          type: NodeTypeId.claudeCode,
          label: 'Claude',
          position: WorkflowPosition(x: 0, y: 0),
          config: {'model': 'foo-high'},
        ),
        const WorkflowNode(
          id: 'u1',
          type: 'custom.unknown',
          label: 'Unknown',
          position: WorkflowPosition(x: 10, y: 0),
          config: {'model': 'bar-high'},
        ),
      ]);
      repository.store[stored.id] = stored;

      final response = (await service.getWorkflow(stored.id)).valueOrNull!;
      expect(response.workflow.nodes[0].config, {'model': 'foo-high'});
      expect(response.workflow.nodes[1].config, {'model': 'bar-high'});
    });

    test(
      'migrates Antigravity fallback entries regardless of parent node type',
      () async {
        final stored = makeWorkflow([
          const WorkflowNode(
            id: 'c1',
            type: NodeTypeId.claudeCode,
            label: 'Claude',
            position: WorkflowPosition(x: 0, y: 0),
            config: {
              'model': 'claude-high',
              'fallback': [
                {
                  'harness': NodeTypeId.antigravity,
                  'model': 'gemini-4-neon-low',
                },
                {'harness': NodeTypeId.codex, 'model': 'gpt-high'},
              ],
            },
          ),
          agyNode('a1', {
            'model': 'gemini-4-neon-medium',
            'fallback': [
              {'harness': NodeTypeId.claudeCode, 'model': 'claude-high'},
              'not-a-map',
            ],
          }),
          agyNode('a2', {'model': 'gemini-4-neon', 'fallback': 'not-a-list'}),
        ]);
        repository.store[stored.id] = stored;

        final response = (await service.getWorkflow(stored.id)).valueOrNull!;
        expect(response.workflow.nodes[0].config, {
          'model': 'claude-high',
          'fallback': [
            {
              'harness': NodeTypeId.antigravity,
              'model': 'gemini-4-neon',
              'effort': 'low',
            },
            {'harness': NodeTypeId.codex, 'model': 'gpt-high'},
          ],
        });
        expect(response.workflow.nodes[1].config, {
          'model': 'gemini-4-neon',
          'effort': 'medium',
          'fallback': [
            {'harness': NodeTypeId.claudeCode, 'model': 'claude-high'},
            'not-a-map',
          ],
        });
        expect(response.workflow.nodes[2].config, {
          'model': 'gemini-4-neon',
          'fallback': 'not-a-list',
        });
      },
    );

    test(
      'does not mutate stored workflow on getWorkflow or listWorkflows',
      () async {
        final stored = makeWorkflow([
          agyNode('n1', {'model': 'gemini-4-neon-medium'}),
        ]);
        repository.store[stored.id] = stored;

        await service.getWorkflow(stored.id);
        await service.listWorkflows();

        expect(repository.store[stored.id]!.nodes.single.config, {
          'model': 'gemini-4-neon-medium',
        });
      },
    );

    test(
      'listWorkflows revision matches getWorkflow revision and update/delete '
      'succeed with that revision',
      () async {
        final stored = makeWorkflow([
          agyNode('n1', {'model': 'gemini-4-neon-medium'}),
        ]);
        repository.store[stored.id] = stored;

        final listResp = (await service.listWorkflows()).valueOrNull!;
        final getResp = (await service.getWorkflow(stored.id)).valueOrNull!;
        expect(listResp.workflows.single.revision, getResp.revision);

        final updated = await service.updateWorkflow(
          stored.id,
          UpdateWorkflowRequest(
            name: stored.name,
            nodes: getResp.workflow.nodes,
            edges: stored.edges,
            entryNodeId: stored.entryNodeId,
            revision: listResp.workflows.single.revision,
          ),
        );
        expect(updated, isA<Success<WorkflowResponse>>());
        expect(repository.store[stored.id]!.nodes.single.config, {
          'model': 'gemini-4-neon',
          'effort': 'medium',
        });

        final afterUpdateList = (await service.listWorkflows()).valueOrNull!;
        final deleted = await service.deleteWorkflow(
          stored.id,
          expectedRevision: afterUpdateList.workflows.single.revision,
        );
        expect(deleted, isA<Success<WorkflowDeletionAccepted>>());
      },
    );
  });
}
