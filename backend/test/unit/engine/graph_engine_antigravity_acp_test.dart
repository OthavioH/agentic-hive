@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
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

  Future<(EngineHarness, List<NodeExecutionContext>)> prepare(
    Map<String, Object?> scenario,
  ) async {
    final fallbackRuns = <NodeExecutionContext>[];
    final launcher = RedirectingDuplexLauncher(
      writeScenario(workspace, scenario),
    );
    final h = EngineHarness(
      // Longer than the node's own cancel grace, as in production.
      cancelGracePeriod: const Duration(seconds: 10),
      registerNodes: (registry) => registry
        ..register(
          NodeDescriptors.antigravity,
          () => AntigravityNode(
            sessionGate: AcpSessionGate(),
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
    return (h, fallbackRuns);
  }

  Future<(EngineHarness, Run, List<NodeExecutionContext>)> start(
    List<Map<String, Object?>> steps,
  ) async {
    final (h, fallbackRuns) = await prepare({'steps': steps});
    final run = (await h.engine.start(runId)).valueOrNull!;
    return (h, run, fallbackRuns);
  }

  File recorded(String name) => File(p.join(workspace.path, name));

  Object? decoded(String name) => jsonDecode(recorded(name).readAsStringSync());

  /// Waits until the fake agent wrote [name].
  Future<void> waitFor(String name) async {
    for (var i = 0; !recorded(name).existsSync(); i++) {
      if (i == 200) fail('The agent never wrote $name.');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Starts a run whose agent spawns a child and then runs the [turn] step.
  Future<(EngineHarness, Future<Object?>, List<NodeExecutionContext>)>
  startHanging(String turn) async {
    final (h, fallbackRuns) = await prepare({
      'steps': [
        {'spawnChild': true},
        {turn: true},
      ],
    });
    final started = h.engine.start(runId);
    await waitFor('child.pid');
    return (h, started, fallbackRuns);
  }

  /// The node can still be killing its tree when the run ends.
  Future<void> expectChildExit() async {
    final pid = decoded('child.pid')! as int;
    for (var i = 0; isProcessAlive(pid) && i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(isProcessAlive(pid), isFalse);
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

  test('cancelling mid-turn sends session/cancel and ends cancelled', () async {
    final (h, started, fallbackRuns) = await startHanging('hangUntilCancel');

    await h.engine.cancel(runId);
    await started;

    expect(h.run.status, RunStatus.cancelled);
    expect(decoded('cancel.json'), {'sessionId': 'sess-1'});
    expect(h.killer.kills, isNotEmpty);
    expect(fallbackRuns, isEmpty);
    expect(h.events.ofType(runId, RunEventType.nodeFallback), isEmpty);
    expect(
      h.eventTypes,
      containsAllInOrder([
        RunEventType.runCancelling,
        RunEventType.runCancelled,
      ]),
    );
    await expectChildExit();
  });

  test('an agent that ignores session/cancel is killed', () async {
    final (h, started, _) = await startHanging('ignoreCancel');
    final watch = Stopwatch()..start();

    await h.engine.cancel(runId);
    await started;

    expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
    expect(h.run.status, RunStatus.cancelled);
    expect(decoded('cancel.json'), {'sessionId': 'sess-1'});
    await expectChildExit();
  });

  test('an unconfirmed kill is cancellationUncertain and a retry '
      'cancels', () async {
    final (h, started, _) = await startHanging('hangUntilCancel');
    h.killer.failure = const NodeExecutionFailure('x');

    await h.engine.cancel(runId);
    await started;
    expect(h.run.status, RunStatus.cancellationUncertain);

    h.killer.failure = null;
    await h.engine.cancel(runId);
    expect(h.run.status, RunStatus.cancelled);
    await expectChildExit();
  });

  test('cancelling during the handshake ends cancelled without a '
      'prompt', () async {
    final (h, _) = await prepare({
      'hangOnSessionNew': true,
      'steps': <Object?>[],
    });
    final started = h.engine.start(runId);
    await waitFor('session_new.json');
    final watch = Stopwatch()..start();

    await h.engine.cancel(runId);
    await started;

    expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
    expect(h.run.status, RunStatus.cancelled);
    expect(recorded('prompt.json').existsSync(), isFalse);
    expect(recorded('cancel.json').existsSync(), isFalse);
  });
}
