@Timeout(Duration(seconds: 90))
library;

import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/child_run_port.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/engine/support/engine_harness.dart';
import 'support/slow_hook_repo.dart';

final class _FakeActiveRunLookup implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success({});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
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

void main() {
  late Directory root;
  late Directory repo;
  late Directory worktreesDir;
  late EngineHarness harness;
  late Workflow workflow;
  late RunService service;
  late String baseCommit;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('child_wt_test_');
    repo = Directory(p.join(root.path, 'repo'))..createSync();
    worktreesDir = Directory(p.join(root.path, 'worktrees'))..createSync();
    addTearDown(() async {
      try {
        await root.delete(recursive: true);
      } on FileSystemException {
        // Best effort cleanup of temp folders.
      }
    });

    await _git(repo.path, ['init']);
    await File(p.join(repo.path, 'README.md')).writeAsString('init\n');
    await _git(repo.path, ['add', '.']);
    await _git(repo.path, ['commit', '-m', 'init']);
    final rev = await Process.run('git', [
      '-C',
      repo.path,
      'rev-parse',
      'HEAD',
    ]);
    baseCommit = (rev.stdout as String).trim();

    const git = GitClient(IoProcessRunner());
    final workspace = Workspace(
      id: 'ws-1',
      name: 'Repo',
      rootPath: repo.path,
      isGit: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    harness = EngineHarness();
    workflow = Workflow(
      id: 'wf-1',
      name: 'Child Flow',
      entryNodeId: 'n1',
      edges: const [],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      nodes: const [
        WorkflowNode(
          id: 'n1',
          type: NodeTypeId.command,
          label: 'Run',
          position: WorkflowPosition(x: 0, y: 0),
        ),
      ],
    );
    service = RunService(
      runs: harness.runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(workspace),
        capabilities: const WorkspaceCapabilitiesService(git),
      ),
      workflows: _SingleWorkflowRepository(workflow),
      engine: harness.engine,
      worktrees: WorktreeService(
        git: git,
        activeRuns: _FakeActiveRunLookup(),
        worktreesDir: worktreesDir.path,
      ),
    );
  });

  tearDown(() async {
    await service.waitForActiveExecutions();
  });

  test('worktree child gets worktree from commit with hive/<id>', () async {
    final res = await service.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 0,
        name: 'Item 1',
        workflow: workflow,
        workspaceId: 'ws-1',
        placement: ChildRunPlacement.worktree,
        fullPermissions: false,
        worktreeName: 'Item-1',
        baseCommit: baseCommit,
      ),
    );

    final run = res.valueOrNull!;
    expect(run.status, RunStatus.preparing);
    expect(run.isolationMode, WorkspaceIsolationMode.worktree);
    expect(run.worktreeBranch, 'hive/${run.id}');

    await service.waitForActiveExecutions();
    expect(Directory(run.worktreePath!).existsSync(), isTrue);

    final head = await Process.run('git', [
      '-C',
      run.worktreePath!,
      'rev-parse',
      'HEAD',
    ]);
    expect((head.stdout as String).trim(), baseCommit);
  });

  test('second child with same worktree name fails', () async {
    final first = await service.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 0,
        name: 'Item 1',
        workflow: workflow,
        workspaceId: 'ws-1',
        placement: ChildRunPlacement.worktree,
        fullPermissions: false,
        worktreeName: 'dup-wt',
        baseCommit: baseCommit,
      ),
    );
    expect(first.isSuccess, isTrue);

    final second = await service.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 1,
        name: 'Item 2',
        workflow: workflow,
        workspaceId: 'ws-1',
        placement: ChildRunPlacement.worktree,
        fullPermissions: false,
        worktreeName: 'dup-wt',
        baseCommit: baseCommit,
      ),
    );
    expect(second.failureOrNull, isA<ConflictFailure>());
  });

  test(
    'inspectParentWorkspace returns the HEAD commit and dirty state',
    () async {
      await harness.runs.create(
        Run(
          id: 'parent-1',
          workflowId: 'wf-1',
          workflowName: 'Parent',
          workflowDefinition: workflow,
          workspaceRoot: repo.path,
          workspaceId: 'ws-1',
          status: RunStatus.running,
          startedAt: DateTime.utc(2026),
        ),
      );

      final clean = (await service.inspectParentWorkspace(runId: 'parent-1'))
          .valueOrNull!;
      expect(clean.isGit, isTrue);
      expect(clean.headCommit, baseCommit);
      expect(clean.hasUncommittedChanges, isFalse);

      await File(p.join(repo.path, 'dirty.txt')).writeAsString('dirty');
      final dirty = (await service.inspectParentWorkspace(runId: 'parent-1'))
          .valueOrNull!;
      expect(dirty.hasUncommittedChanges, isTrue);
    },
  );

  test('startChildRun returns preparing while slow hook blocks and succeeds '
      'after release (two children in parallel)', () async {
    final slow = await SlowHookRepo.create();
    final slowHead = (await Process.run('git', [
      '-C',
      slow.dir.path,
      'rev-parse',
      'HEAD',
    ])).stdout.toString().trim();
    final slowWorkspace = Workspace(
      id: 'ws-slow',
      name: 'slow',
      rootPath: slow.dir.path,
      isGit: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final slowHarness = EngineHarness();
    const git = GitClient(IoProcessRunner());
    final slowService = RunService(
      runs: slowHarness.runs,
      checkpoints: slowHarness.checkpoints,
      events: slowHarness.events,
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(slowWorkspace),
        capabilities: const WorkspaceCapabilitiesService(git),
      ),
      workflows: _SingleWorkflowRepository(workflow),
      engine: slowHarness.engine,
      worktrees: WorktreeService(
        git: git,
        activeRuns: _FakeActiveRunLookup(),
        worktreesDir: worktreesDir.path,
      ),
    );
    addTearDown(slowService.waitForActiveExecutions);

    final first = (await slowService.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 0,
        name: 'Child 1',
        workflow: workflow,
        workspaceId: 'ws-slow',
        placement: ChildRunPlacement.worktree,
        fullPermissions: false,
        worktreeName: 'child-1',
        baseCommit: slowHead,
      ),
    )).valueOrNull!;
    final second = (await slowService.startChildRun(
      ChildRunRequest(
        parentRunId: 'parent-1',
        parentNodeId: 'fan-1',
        index: 1,
        name: 'Child 2',
        workflow: workflow,
        workspaceId: 'ws-slow',
        placement: ChildRunPlacement.worktree,
        fullPermissions: false,
        worktreeName: 'child-2',
        baseCommit: slowHead,
      ),
    )).valueOrNull!;

    expect(first.status, RunStatus.preparing);
    expect(second.status, RunStatus.preparing);
    await slow.waitUntilHookEntered();

    slow.release();
    await slowService.waitForActiveExecutions();

    expect(slowHarness.runs.runs[first.id]!.status, RunStatus.succeeded);
    expect(slowHarness.runs.runs[second.id]!.status, RunStatus.succeeded);
  });

  test(
    'startChildRun with failing hook fails the child with git stderr',
    () async {
      final slow =
          await SlowHookRepo.create(
              hookExitCode: 1,
              beforeExit: const ['echo "child hook boom" >&2'],
            )
            ..release();
      final slowHead = (await Process.run('git', [
        '-C',
        slow.dir.path,
        'rev-parse',
        'HEAD',
      ])).stdout.toString().trim();
      final slowWorkspace = Workspace(
        id: 'ws-fail',
        name: 'fail',
        rootPath: slow.dir.path,
        isGit: true,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final slowHarness = EngineHarness();
      const git = GitClient(IoProcessRunner());
      final slowService = RunService(
        runs: slowHarness.runs,
        checkpoints: slowHarness.checkpoints,
        events: slowHarness.events,
        workspaces: WorkspaceService(
          workspaces: _FakeWorkspaceRepository(slowWorkspace),
          capabilities: const WorkspaceCapabilitiesService(git),
        ),
        workflows: _SingleWorkflowRepository(workflow),
        engine: slowHarness.engine,
        worktrees: WorktreeService(
          git: git,
          activeRuns: _FakeActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
      );
      addTearDown(slowService.waitForActiveExecutions);

      final child = (await slowService.startChildRun(
        ChildRunRequest(
          parentRunId: 'parent-1',
          parentNodeId: 'fan-1',
          index: 0,
          name: 'Failing child',
          workflow: workflow,
          workspaceId: 'ws-fail',
          placement: ChildRunPlacement.worktree,
          fullPermissions: false,
          worktreeName: 'child-fail',
          baseCommit: slowHead,
        ),
      )).valueOrNull!;

      expect(child.status, RunStatus.preparing);
      await slowService.waitForActiveExecutions();

      final settled = slowHarness.runs.runs[child.id]!;
      expect(settled.status, RunStatus.failed);
      expect(settled.errorMessage, contains('child hook boom'));
      expect(Directory(child.worktreePath!).existsSync(), isFalse);
    },
  );
}
