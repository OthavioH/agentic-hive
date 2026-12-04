@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/temporary_worktree_cleanup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/engine/support/engine_harness.dart';

final class _FakeActiveRunLookup implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success(<({String path, String? branch})>[]);
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
  new(this.workspace);

  final Workspace workspace;

  @override
  Future<Result<Workspace>> getById(String id) async => Success(workspace);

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

final class _FakeExecutionSettings implements ExecutionSettingsService {
  new(this.removeOnFinish);

  bool removeOnFinish;

  @override
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async => Success(
    EffectiveExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.worktree,
      ignorePatterns: const [],
      defaultShell: 'sh',
      removeTemporaryWorktreesOnFinish: removeOnFinish,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _git(String dir, List<String> args) async {
  final res = await Process.run('git', [
    '-c',
    'user.name=Test',
    '-c',
    'user.email=test@example.com',
    ...args,
  ], workingDirectory: dir);
  if (res.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${res.stderr}');
  }
}

Future<bool> _branchExists(String repoDir, String branch) async {
  final res = await Process.run('git', [
    '-C',
    repoDir,
    'rev-parse',
    '--verify',
    'refs/heads/$branch',
  ]);
  return res.exitCode == 0;
}

void main() {
  late Directory tempDir;
  late Directory repoDir;
  late Directory worktreesDir;
  late Workspace workspace;
  late WorktreeService worktreeService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fan_out_wt_cleanup_');
    repoDir = Directory(p.join(tempDir.path, 'repo'))..createSync();
    worktreesDir = Directory(p.join(tempDir.path, 'worktrees'))..createSync();
    await _git(repoDir.path, ['init', '-b', 'main']);
    await File(p.join(repoDir.path, 'a.txt')).writeAsString('a\n');
    await _git(repoDir.path, ['add', '.']);
    await _git(repoDir.path, ['commit', '-m', 'init']);

    workspace = Workspace(
      id: 'ws-1',
      name: 'Repo',
      rootPath: repoDir.path,
      isGit: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    worktreeService = WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: _FakeActiveRunLookup(),
      worktreesDir: worktreesDir.path,
    );
  });

  tearDown(() async {
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of temp folders.
    }
  });

  ({EngineHarness harness, RunService service, _FakeExecutionSettings settings})
  createStack({bool removeOnFinish = false}) {
    late final RunService svc;
    final wsRepo = _FakeWorkspaceRepository(workspace);
    final activeLookup = _FakeActiveRunLookup();
    final settings = _FakeExecutionSettings(removeOnFinish);
    final h = EngineHarness(
      childRuns: () => svc,
      worktreeCleanup: (h) => TemporaryWorktreeCleanup(
        runs: h.runs,
        events: h.events,
        workspaces: wsRepo,
        worktrees: worktreeService,
        activeRuns: activeLookup,
        generateId: h.nextId,
        now: h.tick,
      ),
    );
    final childWorkflow = Workflow(
      id: 'child-wf',
      name: 'Child Flow',
      entryNodeId: 'work',
      edges: const [],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      nodes: [fakeNode('work')],
    );
    svc = RunService(
      runs: h.runs,
      checkpoints: h.checkpoints,
      events: h.events,
      workspaces: WorkspaceService(
        workspaces: wsRepo,
        capabilities: const WorkspaceCapabilitiesService(
          GitClient(IoProcessRunner()),
        ),
      ),
      workflows: _SingleWorkflowRepository(childWorkflow),
      worktrees: worktreeService,
      executionSettings: settings,
      engine: h.engine,
    );
    return (harness: h, service: svc, settings: settings);
  }

  Workflow parentWorkflow({
    Object? childWorktrees,
    bool withOnFailureEdge = false,
    bool withAfterNode = false,
    String label = 'Fan',
  }) => Workflow(
    id: 'parent-wf',
    name: 'Parent Flow',
    entryNodeId: 'seed',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    nodes: [
      fakeNode('seed'),
      WorkflowNode(
        id: 'fan',
        type: NodeTypeId.fanOut,
        label: label,
        position: const WorkflowPosition(x: 200, y: 0),
        config: {
          'workflowId': 'child-wf',
          'itemsNodeId': 'seed',
          'itemsPath': 'items',
          'concurrency': 1,
          'childWorktrees': ?childWorktrees,
        },
      ),
      if (withAfterNode) fakeNode('after'),
      if (withOnFailureEdge) fakeNode('recover'),
    ],
    edges: [
      edge('seed', NodeOutput.onSuccess, 'fan'),
      if (withAfterNode) edge('fan', NodeOutput.onSuccess, 'after'),
      if (withOnFailureEdge) edge('fan', NodeOutput.onFailure, 'recover'),
    ],
  );

  Future<({Run run, Worktree wt})> seedParent(
    EngineHarness h,
    Workflow workflow, {
    String runId = 'parent-1',
    bool removeWorktreeOnFinish = true,
  }) async {
    final wt = (await worktreeService.create(
      workspace,
      CreateWorktreeRequest(name: runId, branch: 'hive/$runId'),
    )).valueOrNull!;
    final run = Run(
      id: runId,
      workflowId: workflow.id,
      workflowName: workflow.name,
      workflowDefinition: workflow,
      workspaceRoot: wt.path,
      workspaceId: workspace.id,
      status: RunStatus.running,
      startedAt: DateTime.utc(2026),
      isolationMode: WorkspaceIsolationMode.worktree,
      worktreePath: wt.path,
      worktreeBranch: wt.branch,
      removeWorktreeOnFinish: removeWorktreeOnFinish,
      worktreeTemporary: true,
    );
    await h.runs.create(run);
    return (run: run, wt: wt);
  }

  List<Run> childrenOf(EngineHarness h, String parentId) =>
      h.runs.runs.values.where((r) => r.parentRunId == parentId).toList()
        ..sort((a, b) => (a.childIndex ?? 0).compareTo(b.childIndex ?? 0));

  List<RunEvent> eventsFor(EngineHarness h, String runId) =>
      h.events.events.where((e) => e.runId == runId).toList();

  test('parent succeeded removes the parent and every child '
      '(succeeded, failed, cancelled)', () async {
    final stack = createStack();
    final h = stack.harness;
    addTearDown(stack.service.waitForActiveExecutions);

    h.script.on('seed', [
      (_) async => const Success(
        NodeOutcome(
          outputLabel: NodeOutput.onSuccess,
          data: {
            'items': ['ok', 'fail', 'cancel'],
          },
        ),
      ),
    ]);
    final cancelStarted = Completer<void>();
    final cancelGate = Completer<void>();
    h.script.on('work', [
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onFailure)),
      (_) async {
        cancelStarted.complete();
        await cancelGate.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);
    h.script.on('recover', [
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
    ]);

    final seeded = await seedParent(
      h,
      parentWorkflow(
        childWorktrees: ChildWorktreePolicy.delete.name,
        withOnFailureEdge: true,
      ),
    );

    final exec = h.engine.start('parent-1');
    await cancelStarted.future;
    final cancelChild = childrenOf(h, 'parent-1')[2];
    final cancelFuture = h.engine.cancel(cancelChild.id);
    cancelGate.complete();
    await cancelFuture;
    await exec;
    await stack.service.waitForActiveExecutions();

    final parent = (await h.runs.getById('parent-1')).valueOrNull!;
    expect(parent.status, RunStatus.succeeded);
    expect(parent.worktreeCleanup, WorktreeCleanupState.removed);
    expect(Directory(seeded.wt.path).existsSync(), isFalse);
    expect(await _branchExists(repoDir.path, seeded.wt.branch!), isTrue);

    final children = childrenOf(h, 'parent-1');
    expect(children.map((c) => c.status), [
      RunStatus.succeeded,
      RunStatus.failed,
      RunStatus.cancelled,
    ]);
    for (final child in children) {
      expect(child.worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(child.worktreePath!).existsSync(), isFalse);
      expect(await _branchExists(repoDir.path, child.worktreeBranch!), isTrue);
      expect(
        eventsFor(h, child.id).map((e) => e.type),
        contains(RunEventType.worktreeRemoved),
      );
    }
  });

  test(
    'parent failed removes succeeded and cancelled children, keeps parent and '
    'failed child',
    () async {
      final stack = createStack();
      final h = stack.harness;
      addTearDown(stack.service.waitForActiveExecutions);

      h.script.on('seed', [
        (_) async => const Success(
          NodeOutcome(
            outputLabel: NodeOutput.onSuccess,
            data: {
              'items': ['ok', 'fail', 'cancel'],
            },
          ),
        ),
      ]);
      final cancelStarted = Completer<void>();
      final cancelGate = Completer<void>();
      h.script.on('work', [
        (_) async =>
            const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
        (_) async =>
            const Success(NodeOutcome(outputLabel: NodeOutput.onFailure)),
        (_) async {
          cancelStarted.complete();
          await cancelGate.future;
          return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
        },
      ]);

      final seeded = await seedParent(
        h,
        parentWorkflow(childWorktrees: ChildWorktreePolicy.delete.name),
      );

      final exec = h.engine.start('parent-1');
      await cancelStarted.future;
      final cancelChild = childrenOf(h, 'parent-1')[2];
      final cancelFuture = h.engine.cancel(cancelChild.id);
      cancelGate.complete();
      await cancelFuture;
      await exec;
      await stack.service.waitForActiveExecutions();

      final parent = (await h.runs.getById('parent-1')).valueOrNull!;
      expect(parent.status, RunStatus.failed);
      expect(parent.worktreeCleanup, WorktreeCleanupState.none);
      expect(Directory(seeded.wt.path).existsSync(), isTrue);

      final children = childrenOf(h, 'parent-1');
      expect(children.map((c) => c.status), [
        RunStatus.succeeded,
        RunStatus.failed,
        RunStatus.cancelled,
      ]);

      expect(children[0].worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(children[0].worktreePath!).existsSync(), isFalse);

      expect(children[1].worktreeCleanup, WorktreeCleanupState.none);
      expect(Directory(children[1].worktreePath!).existsSync(), isTrue);

      expect(children[2].worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(children[2].worktreePath!).existsSync(), isFalse);
    },
  );

  test('parent cancelled removes only succeeded children', () async {
    final stack = createStack();
    final h = stack.harness;
    addTearDown(stack.service.waitForActiveExecutions);

    h.script.on('seed', [
      (_) async => const Success(
        NodeOutcome(
          outputLabel: NodeOutput.onSuccess,
          data: {
            'items': ['ok', 'fail', 'running'],
          },
        ),
      ),
    ]);
    final thirdStarted = Completer<void>();
    final thirdGate = Completer<void>();
    h.script.on('work', [
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onFailure)),
      (_) async {
        thirdStarted.complete();
        await thirdGate.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);

    final seeded = await seedParent(
      h,
      parentWorkflow(childWorktrees: ChildWorktreePolicy.delete.name),
    );

    final exec = h.engine.start('parent-1');
    await thirdStarted.future;
    final cancelFuture = h.engine.cancel('parent-1');
    thirdGate.complete();
    await Future.wait([exec, cancelFuture]);
    await stack.service.waitForActiveExecutions();

    final parent = (await h.runs.getById('parent-1')).valueOrNull!;
    expect(parent.status, RunStatus.cancelled);
    expect(parent.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);

    final children = childrenOf(h, 'parent-1');
    expect(children.map((c) => c.status), [
      RunStatus.succeeded,
      RunStatus.failed,
      RunStatus.cancelled,
    ]);

    expect(children[0].worktreeCleanup, WorktreeCleanupState.removed);
    expect(Directory(children[0].worktreePath!).existsSync(), isFalse);

    expect(children[1].worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(children[1].worktreePath!).existsSync(), isTrue);
    expect(
      eventsFor(h, children[1].id).where(
        (e) =>
            e.type == RunEventType.worktreeRemoved ||
            e.type == RunEventType.worktreeRemovalSkipped,
      ),
      isEmpty,
    );

    expect(children[2].worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(children[2].worktreePath!).existsSync(), isTrue);
    expect(
      eventsFor(h, children[2].id).where(
        (e) =>
            e.type == RunEventType.worktreeRemoved ||
            e.type == RunEventType.worktreeRemovalSkipped,
      ),
      isEmpty,
    );
  });

  test('a child worktree stays on disk while the parent is running after the '
      'child finished', () async {
    final stack = createStack();
    final h = stack.harness;
    addTearDown(stack.service.waitForActiveExecutions);

    h.script.on('seed', [
      (_) async => const Success(
        NodeOutcome(
          outputLabel: NodeOutput.onSuccess,
          data: {
            'items': ['one'],
          },
        ),
      ),
    ]);
    h.script.on('work', [
      (_) async =>
          const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
    ]);
    final afterStarted = Completer<void>();
    final afterGate = Completer<void>();
    h.script.on('after', [
      (_) async {
        afterStarted.complete();
        await afterGate.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);

    await seedParent(
      h,
      parentWorkflow(
        childWorktrees: ChildWorktreePolicy.delete.name,
        withAfterNode: true,
      ),
    );

    final exec = h.engine.start('parent-1');
    await afterStarted.future;

    final childWhileRunning = childrenOf(h, 'parent-1').single;
    expect(childWhileRunning.status, RunStatus.succeeded);
    expect(childWhileRunning.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(childWhileRunning.worktreePath!).existsSync(), isTrue);

    afterGate.complete();
    await exec;
    await stack.service.waitForActiveExecutions();

    final childAfterParent = childrenOf(h, 'parent-1').single;
    expect(childAfterParent.worktreeCleanup, WorktreeCleanupState.removed);
    expect(Directory(childAfterParent.worktreePath!).existsSync(), isFalse);
  });

  test(
    'resolves removeWorktreeOnFinish from childWorktrees and global setting',
    () async {
      Future<Run> runCase({
        required String runId,
        required bool globalSetting,
        Object? childWorktrees,
      }) async {
        final stack = createStack(removeOnFinish: globalSetting);
        final h = stack.harness;
        h.script.on('seed', [
          (_) async => Success(
            NodeOutcome(
              outputLabel: NodeOutput.onSuccess,
              data: {
                'items': [runId],
              },
            ),
          ),
        ]);
        h.script.on('work', [
          (_) async =>
              const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
        ]);
        await seedParent(
          h,
          parentWorkflow(childWorktrees: childWorktrees, label: runId),
          runId: runId,
        );
        await h.engine.start(runId);
        await stack.service.waitForActiveExecutions();
        final parent = (await h.runs.getById(runId)).valueOrNull!;
        expect(parent.status, RunStatus.succeeded, reason: parent.errorMessage);
        return childrenOf(h, runId).single;
      }

      final deleteOff = await runCase(
        runId: 'p-del-off',
        globalSetting: false,
        childWorktrees: ChildWorktreePolicy.delete.name,
      );
      expect(deleteOff.worktreeTemporary, isTrue);
      expect(deleteOff.removeWorktreeOnFinish, isTrue);
      expect(deleteOff.worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(deleteOff.worktreePath!).existsSync(), isFalse);

      final keepOn = await runCase(
        runId: 'p-keep-on',
        globalSetting: true,
        childWorktrees: ChildWorktreePolicy.keep.name,
      );
      expect(keepOn.worktreeTemporary, isTrue);
      expect(keepOn.removeWorktreeOnFinish, isFalse);
      expect(keepOn.worktreeCleanup, WorktreeCleanupState.none);
      expect(Directory(keepOn.worktreePath!).existsSync(), isTrue);

      final useSettingOn = await runCase(
        runId: 'p-use-on',
        globalSetting: true,
        childWorktrees: ChildWorktreePolicy.useAppSetting.name,
      );
      expect(useSettingOn.removeWorktreeOnFinish, isTrue);
      expect(useSettingOn.worktreeCleanup, WorktreeCleanupState.removed);

      final useSettingOff = await runCase(
        runId: 'p-use-off',
        globalSetting: false,
        childWorktrees: ChildWorktreePolicy.useAppSetting.name,
      );
      expect(useSettingOff.removeWorktreeOnFinish, isFalse);
      expect(useSettingOff.worktreeCleanup, WorktreeCleanupState.none);

      final absentOn = await runCase(runId: 'p-abs-on', globalSetting: true);
      expect(absentOn.removeWorktreeOnFinish, isTrue);

      final absentOff = await runCase(runId: 'p-abs-off', globalSetting: false);
      expect(absentOff.removeWorktreeOnFinish, isFalse);
    },
  );

  test(
    'the parent own decision false keeps the parent but still cleans children '
    'with delete',
    () async {
      final stack = createStack();
      final h = stack.harness;
      addTearDown(stack.service.waitForActiveExecutions);

      h.script.on('seed', [
        (_) async => const Success(
          NodeOutcome(
            outputLabel: NodeOutput.onSuccess,
            data: {
              'items': ['one'],
            },
          ),
        ),
      ]);
      h.script.on('work', [
        (_) async =>
            const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess)),
      ]);

      final seeded = await seedParent(
        h,
        parentWorkflow(childWorktrees: ChildWorktreePolicy.delete.name),
        removeWorktreeOnFinish: false,
      );

      await h.engine.start('parent-1');
      await stack.service.waitForActiveExecutions();

      final parent = (await h.runs.getById('parent-1')).valueOrNull!;
      expect(parent.status, RunStatus.succeeded);
      expect(parent.worktreeCleanup, WorktreeCleanupState.none);
      expect(Directory(seeded.wt.path).existsSync(), isTrue);

      final child = childrenOf(h, 'parent-1').single;
      expect(child.worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(child.worktreePath!).existsSync(), isFalse);
    },
  );

  test(
    'a guard on a child records worktreeRemovalSkipped on the child and keeps '
    'its worktree',
    () async {
      final stack = createStack();
      final h = stack.harness;
      addTearDown(stack.service.waitForActiveExecutions);

      h.script.on('seed', [
        (_) async => const Success(
          NodeOutcome(
            outputLabel: NodeOutput.onSuccess,
            data: {
              'items': ['dirty'],
            },
          ),
        ),
      ]);
      h.script.on('work', [
        (ctx) async {
          final worktreePath = h.runs.runs[ctx.runId]!.worktreePath!;
          await File(p.join(worktreePath, 'untracked.txt'))
              .writeAsString('dirty\n');
          return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
        },
      ]);

      await seedParent(
        h,
        parentWorkflow(childWorktrees: ChildWorktreePolicy.delete.name),
      );

      await h.engine.start('parent-1');
      await stack.service.waitForActiveExecutions();

      final child = childrenOf(h, 'parent-1').single;
      expect(child.status, RunStatus.succeeded);
      expect(child.worktreeCleanup, WorktreeCleanupState.skipped);
      expect(Directory(child.worktreePath!).existsSync(), isTrue);

      final skipped = eventsFor(
        h,
        child.id,
      ).firstWhere((e) => e.type == RunEventType.worktreeRemovalSkipped);
      expect(
        skipped.payload['reason'],
        WorktreeRemovalSkipReason.uncommittedChanges.name,
      );
      expect(
        eventsFor(
          h,
          'parent-1',
        ).where((e) => e.type == RunEventType.worktreeRemovalSkipped),
        isEmpty,
      );
    },
  );
}
