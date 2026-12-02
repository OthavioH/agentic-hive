@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/engine/resume_input.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import 'support/engine_harness.dart';

Map<String, Object?> _permission(String title, [String kind = 'edit']) => {
  'method': 'session/request_permission',
  'params': {
    'sessionId': 'sess-1',
    'toolCall': {
      'toolCallId': 'c',
      'title': title,
      'kind': kind,
      'rawInput': {'path': 'a.txt'},
    },
    'options': [
      {'optionId': 'opt-yes', 'name': 'Yes', 'kind': 'allow_once'},
      {'optionId': 'opt-no', 'name': 'No', 'kind': 'reject_once'},
    ],
  },
};

const List<Map<String, Object?>> _finish = [
  {
    'report': {'status': 'success'},
  },
  {
    'respond': {'stopReason': 'end_turn'},
  },
];

List<Map<String, Object?>> _asking(int requests) => [
  {
    'requests': [for (var i = 0; i < requests; i++) _permission('Edit $i.txt')],
  },
  ..._finish,
];

const PermissionRequest _request = PermissionRequest(
  harness: HarnessId.antigravity,
  toolTitle: 'Edit a.txt',
  toolKind: 'edit',
  options: [PermissionOption(id: 'opt-yes', label: 'Yes', kind: 'allow_once')],
);

WorkflowNode _agent(String id, {JsonMap config = const {}}) => WorkflowNode(
  id: id,
  type: NodeTypeId.antigravity,
  label: id,
  position: const WorkflowPosition(x: 0, y: 0),
  config: {'agentId': 'dev', 'additionalInstructions': 'x', ...config},
);

void main() {
  late Directory workspace;
  late RedirectingDuplexLauncher launcher;
  late EngineHarness h;
  late PauseService service;
  late List<Future<Result<Run>>> resumed;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('hive_permission_');
    resumed = [];
  });

  tearDown(() => deleteFolder(workspace));

  /// Builds the engine around a fake agent running [steps].
  void build(
    List<Map<String, Object?>> steps, {
    List<String> denied = const [],
    List<String> allowed = const [],
  }) {
    launcher = RedirectingDuplexLauncher(
      writeScenario(workspace, {'steps': steps}),
    );
    h = EngineHarness(
      cancelGracePeriod: const Duration(seconds: 10),
      registerNodes: (registry) => registry.register(
        NodeDescriptors.antigravity,
        () => AntigravityNode(
          sessionGate: AcpSessionGate(),
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: ToolAgentResolver(
            allowed: allowed,
            denied: denied,
          ),
        ),
      ),
    );
    service = PauseService(
      pauses: h.pauses,
      pauseGateway: h.gateway,
      resumePausedRun: (id, {required input}) async {
        final started = await h.engine.beginPausedResume(id, input: input);
        return started.map((value) {
          resumed.add(value.done);
          return value.run;
        });
      },
      now: h.tick,
    );
  }

  Future<void> createRun(
    List<WorkflowNode> nodes, {
    List<WorkflowEdge> edges = const [],
    bool fullPermissions = false,
    RunStatus status = RunStatus.running,
  }) async {
    final workflow = Workflow(
      id: 'wf-1',
      name: 'Permission flow',
      nodes: nodes,
      edges: edges,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      entryNodeId: nodes.first.id,
    );
    await h.runs.create(
      Run(
        id: runId,
        workflowName: workflow.name,
        workflowDefinition: workflow,
        workspaceRoot: workspace.path,
        status: status,
        startedAt: DateTime.utc(2026),
        fullPermissions: fullPermissions,
      ),
    );
  }

  Future<void> waitFor(bool Function() condition, String what) async {
    for (var i = 0; !condition(); i++) {
      if (i == 400) fail('Never happened: $what.');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  List<Pause> pausesIn(PauseStatus status) =>
      h.pauses.pauses.values.where((x) => x.status == status).toList();

  Future<List<Pause>> waitForPending(int count) async {
    await waitFor(
      () =>
          pausesIn(PauseStatus.pending).length == count &&
          h.run.status == RunStatus.paused,
      '$count pending pauses',
    );
    return pausesIn(PauseStatus.pending);
  }

  Future<void> answer(Pause pause, [String optionId = 'opt-yes']) async {
    final result = await service.answerPause(
      pause.id,
      AnswerPauseRequest(optionId: optionId),
    );
    expect(result.failureOrNull, isNull);
  }

  File recorded(String name) => File(p.join(workspace.path, name));

  List<Object?> outcomes() => [
    for (final line in recorded('replies.jsonl').readAsLinesSync())
      ((jsonDecode(line) as Map)['result'] as Map)['outcome'],
  ];

  const chosen = {'outcome': 'selected', 'optionId': 'opt-yes'};

  test('pauses the run and sends the choice back to the same '
      'process', () async {
    build(_asking(1));
    await createRun([_agent('a')]);
    final started = h.engine.start(runId);

    final pause = (await waitForPending(1)).single;

    expect(pause.kind, PauseKind.permissionRequest);
    expect(pause.nodeId, 'a');
    expect(pause.questions, isEmpty);
    final request = pause.permissionRequest!;
    expect(request.harness, HarnessId.antigravity);
    expect(request.toolTitle, 'Edit 0.txt');
    expect(request.toolKind, 'edit');
    expect(request.details, contains('"path": "a.txt"'));
    expect(request.options.map((o) => o.id), ['opt-yes', 'opt-no']);
    await waitFor(
      () => h.eventTypes.contains(RunEventType.runPaused),
      'run.paused',
    );

    await answer(pause);
    final run = (await started).valueOrNull!;

    expect(run.status, RunStatus.succeeded);
    expect(outcomes(), [chosen]);
    expect(launcher.invocations, hasLength(1));
    expect(h.eventTypes, contains(RunEventType.runResumed));
    expect(h.pauses.pauses[pause.id]!.answer, 'opt-yes');
  });

  for (final full in [false, true]) {
    test('refuses a denied tool without asking, Full permissions '
        '$full', () async {
      build(_asking(1), denied: ['edit']);
      await createRun([_agent('a')], fullPermissions: full);

      final run = (await h.engine.start(runId)).valueOrNull!;

      expect(run.status, RunStatus.succeeded);
      expect(h.pauses.pauses, isEmpty);
      expect(outcomes(), [
        {'outcome': 'selected', 'optionId': 'opt-no'},
      ]);
    });
  }

  test('allows listed and Hive tools without asking', () async {
    build(
      [
        {'request': _permission('report_result', 'other')},
        {'request': _permission('Read it', 'read')},
        ..._finish,
      ],
      allowed: ['read'],
    );
    await createRun([_agent('a')]);

    final run = (await h.engine.start(runId)).valueOrNull!;

    expect(run.status, RunStatus.succeeded);
    expect(h.pauses.pauses, isEmpty);
    expect(outcomes(), [chosen, chosen]);
  });

  test('Full permissions never pauses', () async {
    build(_asking(1));
    await createRun([_agent('a')], fullPermissions: true);

    final run = (await h.engine.start(runId)).valueOrNull!;

    expect(run.status, RunStatus.succeeded);
    expect(h.pauses.pauses, isEmpty);
    expect(outcomes(), [chosen]);
  });

  test('two requests of one node are answered independently', () async {
    build(_asking(2));
    await createRun([_agent('a')]);
    final started = h.engine.start(runId);
    final pending = await waitForPending(2);

    await answer(pending.first);
    await h.settle();

    expect(h.run.status, RunStatus.paused);
    expect(pausesIn(PauseStatus.pending), hasLength(1));

    await answer(pending.last);
    expect((await started).valueOrNull!.status, RunStatus.succeeded);
    expect(outcomes(), [chosen, chosen]);
    expect(pausesIn(PauseStatus.answered), hasLength(2));
  });

  test('a request answered while another is being persisted stays '
      'answered', () async {
    build(const []);
    final answeredFirst = Completer<void>();
    h.script.on('n', [
      (context) async {
        final first = context.requestPermission!(_request);
        await waitFor(() => h.pauses.pauses.isNotEmpty, 'the first pause');
        await h.settle();
        h.pauses.beforeListPending = () async {
          h.pauses.beforeListPending = null;
          await answer(h.pauses.pauses.values.first);
          answeredFirst.complete();
        };
        final second = context.requestPermission!(_request);
        await first;
        await second;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);
    await createRun([fakeNode('n')]);
    final started = h.engine.start(runId);
    await answeredFirst.future;
    await waitFor(() => h.pauses.pauses.length == 2, 'the second pause');

    await answer(pausesIn(PauseStatus.pending).single);

    expect((await started).valueOrNull!.status, RunStatus.succeeded);
    expect(pausesIn(PauseStatus.answered), hasLength(2));
  });

  test('a node that ends closes only its unanswered requests', () async {
    build(const []);
    final end = Completer<void>();
    h.script.on('n', [
      (context) async {
        unawaited(context.requestPermission!(_request));
        unawaited(context.requestPermission!(_request));
        await end.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);
    await createRun([fakeNode('n')]);
    final started = h.engine.start(runId);
    final pending = await waitForPending(2);

    await answer(pending.first);
    end.complete();

    expect((await started).valueOrNull!.status, RunStatus.succeeded);
    expect(h.pauses.pauses[pending.first.id]!.status, PauseStatus.answered);
    expect(h.pauses.pauses[pending.last.id]!.status, PauseStatus.cancelled);
    expect(h.gateway.allPending, isEmpty);
  });

  test('parallel nodes are answered independently', () async {
    build(_asking(1));
    await createRun(
      [fakeNode('start'), _agent('a'), _agent('b')],
      edges: [
        edge('start', NodeOutput.onSuccess, 'a'),
        edge('start', NodeOutput.onSuccess, 'b'),
      ],
    );
    final started = h.engine.start(runId);
    final pending = await waitForPending(2);

    expect(pending.map((x) => x.nodeId), unorderedEquals(['a', 'b']));
    await answer(pending.first);
    await h.settle();
    expect(h.run.status, RunStatus.paused);

    await answer(pending.last);

    expect((await started).valueOrNull!.status, RunStatus.succeeded);
    expect(launcher.invocations, hasLength(2));
  });

  test('the wait does not count toward the node timeout', () async {
    build(_asking(1));
    await createRun([
      _agent('a', config: {'timeoutSeconds': 3}),
    ]);
    final started = h.engine.start(runId);
    final pause = (await waitForPending(1)).single;

    await Future<void>.delayed(const Duration(seconds: 4));
    await answer(pause);

    expect((await started).valueOrNull!.status, RunStatus.succeeded);
    expect(launcher.invocations, hasLength(1));
  });

  test('cancel closes the pause, answers cancelled and kills the '
      'tree', () async {
    build([
      {'spawnChild': true},
      {
        'requests': [_permission('Edit a.txt')],
      },
      {'hang': true},
    ]);
    await createRun([_agent('a')]);
    final started = h.engine.start(runId);
    final pause = (await waitForPending(1)).single;

    await h.engine.cancel(runId);
    await started;

    expect(h.run.status, RunStatus.cancelled);
    expect(h.pauses.pauses[pause.id]!.status, PauseStatus.cancelled);
    expect(outcomes(), [
      {'outcome': 'cancelled'},
    ]);
    expect(recorded('cancel.json').existsSync(), isTrue);
    final pid = jsonDecode(recorded('child.pid').readAsStringSync()) as int;
    await waitFor(() => !isProcessAlive(pid), 'the child exit');
  });

  test('a process that dies while pending closes the pause and the node is '
      'retried', () async {
    build([
      {'unansweredRequest': _permission('Edit a.txt')},
      {'sleep': 1000},
      {'crash': true},
    ]);
    await createRun([_agent('a')]);

    final run = (await h.engine.start(runId)).valueOrNull!;

    // Every attempt crashes, so the circuit breaker ends the run.
    expect(run.status, RunStatus.failed);
    expect(launcher.invocations.length, greaterThan(1));
    expect(h.pauses.pauses, hasLength(launcher.invocations.length));
    expect(pausesIn(PauseStatus.cancelled), hasLength(h.pauses.pauses.length));
    expect(
      h.events
          .ofType(runId, RunEventType.nodeFailed)
          .first
          .payload['infrastructure'],
      isTrue,
    );
  });

  group('after a backend restart', () {
    /// A run left `paused` by a previous backend: no process, no waiter.
    Future<void> seed({
      bool askToo = false,
      int circuitBreakerCount = 0,
    }) async {
      await createRun([_agent('a'), _agent('q')], status: RunStatus.paused);
      await h.snapshots.captureSnapshot(
        runId: runId,
        targetFolder: workspace.path,
        nodeId: 'a',
      );
      await h.checkpoints.append(
        id: 'cp-pause',
        runId: runId,
        pendingNodeIds: ['a', if (askToo) 'q'],
        attemptsByEdge: const {},
        circuitBreakerCount: circuitBreakerCount,
        nodeOutputs: const {},
        createdAt: h.tick(),
      );
      Pause pause(String id, String nodeId, PauseKind kind) => Pause(
        id: id,
        runId: runId,
        nodeId: nodeId,
        kind: kind,
        status: PauseStatus.pending,
        workflowName: 'Permission flow',
        nodeLabel: nodeId,
        permissionRequest: kind == PauseKind.permissionRequest
            ? _request
            : null,
        createdAt: h.tick(),
      );
      await h.pauses.create(pause('old', 'a', PauseKind.permissionRequest));
      if (askToo) {
        await h.pauses.create(pause('ask', 'q', PauseKind.askHuman));
      }
    }

    test('fails the attempt, rolls back and runs the node in a new process; '
        'the old request cannot be answered', () async {
      build(_asking(1));
      await seed();

      expect((await service.expirePermissionRequests()).valueOrNull, 1);

      final pause = (await waitForPending(1)).single;
      expect(pause.id, isNot('old'));
      expect(h.pauses.pauses['old']!.status, PauseStatus.cancelled);
      expect(h.snapshots.restored, hasLength(1));
      final failed = h.events.ofType(runId, RunEventType.nodeFailed).single;
      expect(failed.payload['infrastructure'], isTrue);
      expect(failed.payload['circuitBreakerCount'], 1);
      final late = await service.answerPause(
        'old',
        const AnswerPauseRequest(optionId: 'opt-yes'),
      );
      expect(late.failureOrNull, isA<ConflictFailure>());

      await answer(pause);
      expect((await resumed.single).valueOrNull!.status, RunStatus.succeeded);
      expect(launcher.invocations, hasLength(1));
      expect(outcomes(), [chosen]);
    });

    test('keeps waiting for the other pauses of the run', () async {
      build(_asking(1));
      await seed(askToo: true);

      await service.expirePermissionRequests();
      final run = (await resumed.single).valueOrNull!;

      // New work, the retry included, waits until the human answered.
      expect(run.status, RunStatus.paused);
      expect(launcher.invocations, isEmpty);
      expect(h.pauses.pauses['ask']!.status, PauseStatus.pending);
      final paused = h.events.ofType(runId, RunEventType.runPaused).last;
      expect(
        (paused.payload['pausedNodes']! as List).map(
          (n) => (n as Map)['nodeId'],
        ),
        ['q'],
      );
      expect(h.checkpoints.checkpoints.last.pendingNodeIds, ['q', 'a']);
    });

    test('fails the run when the circuit breaker trips', () async {
      build(_asking(1));
      await seed(circuitBreakerCount: 2);

      await service.expirePermissionRequests();
      final run = (await resumed.single).valueOrNull!;

      expect(run.status, RunStatus.failed);
      expect(launcher.invocations, isEmpty);
    });

    for (final MapEntry(key: what, value: breakIt) in {
      'the rollback fails': (EngineHarness h) =>
          h.snapshots.restoreFailure = const PersistenceFailure('broken'),
      'the pending pauses cannot be read': (EngineHarness h) =>
          h.pauses.listPendingFailure = const PersistenceFailure('broken'),
    }.entries) {
      test('leaves the run paused when $what', () async {
        build(const []);
        await seed();
        breakIt(h);

        final expiry = h.engine.resume(
          runId,
          input: const PermissionRequestsExpiredInput(nodeIds: {'a'}),
        );

        expect((await expiry).isFailure, isTrue);
        expect(h.run.status, RunStatus.paused);
        expect(launcher.invocations, isEmpty);
      });
    }

    test('refuses to expire a node that is not pending', () async {
      build(const []);
      await seed();

      final result = await h.engine.resume(
        runId,
        input: const PermissionRequestsExpiredInput(nodeIds: {'zzz'}),
      );

      expect(result.failureOrNull, isA<ValidationFailure>());
      expect(h.run.status, RunStatus.paused);
    });

    test('a paused permission request takes no other input', () async {
      build(const []);
      await seed();

      final result = await h.engine.resume(
        runId,
        input: const HumanAnswerInput(answer: 'yes'),
      );

      expect(
        result.failureOrNull?.message,
        contains('a permission request choice'),
      );
    });

    test('ignores an already-answered permission pause on a parallel node '
        'when answering ask_human', () async {
      build(_finish);
      await createRun([_agent('a'), _agent('q')], status: RunStatus.paused);
      await h.checkpoints.append(
        id: 'cp-pause',
        runId: runId,
        pendingNodeIds: const ['a', 'q'],
        attemptsByEdge: const {},
        circuitBreakerCount: 0,
        nodeOutputs: const {},
        createdAt: h.tick(),
      );
      await h.events.append(
        id: 'ev-pause',
        runId: runId,
        type: RunEventType.runPaused,
        createdAt: h.tick(),
        payload: const <String, Object?>{
          'pausedNodes': <Object?>[
            <String, Object?>{
              'nodeId': 'q',
              'kind': 'askHuman',
              'question': 'Which way?',
              'pauseId': 'ask',
            },
            <String, Object?>{
              'nodeId': 'a',
              'kind': 'permissionRequest',
              'pauseId': 'perm',
            },
          ],
        },
      );
      await h.pauses.create(
        Pause(
          id: 'perm',
          runId: runId,
          nodeId: 'a',
          kind: PauseKind.permissionRequest,
          status: PauseStatus.answered,
          workflowName: 'Permission flow',
          nodeLabel: 'a',
          permissionRequest: _request,
          answer: 'opt-yes',
          createdAt: h.tick(),
          answeredAt: h.tick(),
        ),
      );
      await h.pauses.create(
        Pause(
          id: 'ask',
          runId: runId,
          nodeId: 'q',
          kind: PauseKind.askHuman,
          status: PauseStatus.pending,
          workflowName: 'Permission flow',
          nodeLabel: 'q',
          questions: const [Question(question: 'Which way?')],
          createdAt: h.tick(),
        ),
      );

      expect((await service.expirePermissionRequests()).valueOrNull, 0);
      final answered = await service.answerPause(
        'ask',
        const AnswerPauseRequest(answers: ['left']),
      );
      expect(answered.isSuccess, isTrue);

      final run = (await resumed.single).valueOrNull!;
      expect(run.status, RunStatus.succeeded);
      expect(launcher.invocations, hasLength(2));
      expect(h.pauses.pauses['ask']!.status, PauseStatus.answered);
    });

    test('answers a pending ask_human pause on a node whose earlier permission '
        'pause was answered', () async {
      build(_finish);
      await createRun([_agent('a')], status: RunStatus.paused);
      await h.checkpoints.append(
        id: 'cp-pause',
        runId: runId,
        pendingNodeIds: const ['a'],
        attemptsByEdge: const {},
        circuitBreakerCount: 0,
        nodeOutputs: const {},
        createdAt: h.tick(),
      );
      await h.events.append(
        id: 'ev-pause',
        runId: runId,
        type: RunEventType.runPaused,
        createdAt: h.tick(),
        payload: const <String, Object?>{
          'pausedNodes': <Object?>[
            <String, Object?>{
              'nodeId': 'a',
              'kind': 'permissionRequest',
              'pauseId': 'perm',
            },
            <String, Object?>{
              'nodeId': 'a',
              'kind': 'askHuman',
              'question': 'Which way?',
              'pauseId': 'ask',
            },
          ],
        },
      );
      await h.pauses.create(
        Pause(
          id: 'perm',
          runId: runId,
          nodeId: 'a',
          kind: PauseKind.permissionRequest,
          status: PauseStatus.answered,
          workflowName: 'Permission flow',
          nodeLabel: 'a',
          permissionRequest: _request,
          answer: 'opt-yes',
          createdAt: h.tick(),
          answeredAt: h.tick(),
        ),
      );
      await h.pauses.create(
        Pause(
          id: 'ask',
          runId: runId,
          nodeId: 'a',
          kind: PauseKind.askHuman,
          status: PauseStatus.pending,
          workflowName: 'Permission flow',
          nodeLabel: 'a',
          questions: const [Question(question: 'Which way?')],
          createdAt: h.tick(),
        ),
      );

      final answered = await service.answerPause(
        'ask',
        const AnswerPauseRequest(answers: ['left']),
      );
      expect(answered.isSuccess, isTrue);

      final run = (await resumed.single).valueOrNull!;
      expect(run.status, RunStatus.succeeded);
      expect(launcher.invocations, hasLength(1));
      expect(h.pauses.pauses['ask']!.status, PauseStatus.answered);
    });

    test('fails resume when pending pauses cannot be read while filtering '
        'paused event entries', () async {
      build(const []);
      await createRun([_agent('a')], status: RunStatus.paused);
      await h.checkpoints.append(
        id: 'cp-pause',
        runId: runId,
        pendingNodeIds: const ['a'],
        attemptsByEdge: const {},
        circuitBreakerCount: 0,
        nodeOutputs: const {},
        createdAt: h.tick(),
      );
      await h.events.append(
        id: 'ev-pause',
        runId: runId,
        type: RunEventType.runPaused,
        createdAt: h.tick(),
        payload: const <String, Object?>{
          'pausedNodes': <Object?>[
            <String, Object?>{
              'nodeId': 'a',
              'kind': 'askHuman',
              'question': 'Which way?',
              'pauseId': 'ask',
            },
          ],
        },
      );
      h.pauses.listPendingFailure = const PersistenceFailure('broken');

      final result = await h.engine.resume(
        runId,
        input: const HumanAnswerInput(nodeId: 'a', answer: 'left'),
      );

      expect(result.failureOrNull, isA<PersistenceFailure>());
      expect(h.run.status, RunStatus.paused);
    });
  });
}
