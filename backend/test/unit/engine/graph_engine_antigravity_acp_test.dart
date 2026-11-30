@Timeout(Duration(seconds: 60))
library;

import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import 'support/engine_harness.dart';

/// Succeeds at once; stands in for the fallback harness.
final class _SucceedingNode extends Node {
  const new(this.runs);

  final List<NodeExecutionContext> runs;

  @override
  NodeDescriptor get descriptor => NodeDescriptors.codex;

  @override
  String get typeId => NodeTypeId.codex;

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) async {
    runs.add(context);
    return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
  }
}

void main() {
  late Directory workspace;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('hive_acp_engine_');
  });

  tearDown(() => deleteFolder(workspace));

  Future<(EngineHarness, Run, List<NodeExecutionContext>)> start(
    List<Map<String, Object?>> steps,
  ) async {
    final fallbackRuns = <NodeExecutionContext>[];
    final launcher = RedirectingDuplexLauncher(
      writeScenario(workspace, {'steps': steps}),
    );
    final h = EngineHarness(
      registerNodes: (registry) => registry
        ..register(
          NodeDescriptors.antigravity,
          () => AntigravityNode(
            processLauncher: launcher,
            resultContract: const FileResultContract(),
            agentPromptResolver: const ToolAgentResolver(),
          ),
        )
        ..register(NodeDescriptors.codex, () => _SucceedingNode(fallbackRuns)),
    );
    final workflow = Workflow(
      id: 'wf-1',
      name: 'ACP flow',
      nodes: const [
        WorkflowNode(
          id: 'a',
          type: NodeTypeId.antigravity,
          label: 'a',
          position: WorkflowPosition(x: 0, y: 0),
          config: {
            'additionalInstructions': 'x',
            'fallback': [
              {'harness': NodeTypeId.codex},
            ],
          },
        ),
      ],
      edges: const [],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      entryNodeId: 'a',
    );
    await h.runs.create(
      Run(
        id: runId,
        workflowName: workflow.name,
        workflowDefinition: workflow,
        workspaceRoot: workspace.path,
        status: RunStatus.running,
        startedAt: DateTime.utc(2026),
      ),
    );
    final run = (await h.engine.start(runId)).valueOrNull!;
    return (h, run, fallbackRuns);
  }

  test('an Antigravity run succeeds over ACP', () async {
    final (_, run, fallbackRuns) = await start([
      {
        'report': {'status': 'success'},
      },
      {
        'respond': {'stopReason': 'end_turn'},
      },
    ]);

    expect(run.status, RunStatus.succeeded);
    expect(fallbackRuns, isEmpty);
  });

  test('an ACP rate limit falls back to the next harness', () async {
    final (h, run, fallbackRuns) = await start([
      {
        'errorResponse': {'code': -32603, 'message': 'quota exceeded'},
      },
    ]);

    expect(run.status, RunStatus.succeeded);
    expect(fallbackRuns, hasLength(1));
    expect(h.events.ofType(runId, RunEventType.nodeFallback), hasLength(1));
  });
}
