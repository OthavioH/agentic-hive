@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_process_runner.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/process_tree_killer_factory.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_preparation_registry.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/engine/support/engine_harness.dart';
import '../http/support/harness.dart';
import 'support/slow_hook_repo.dart';

Future<ProcessResult> _git(String dir, List<String> args) =>
    Process.run('git', ['-C', dir, ...args]);

Future<bool> _branchExists(String repoDir, String branch) async {
  final res = await _git(repoDir, [
    'rev-parse',
    '--verify',
    '--quiet',
    'refs/heads/$branch',
  ]);
  return res.exitCode == 0;
}

Future<String> _branchSha(String repoDir, String branch) async {
  final res = await _git(repoDir, ['rev-parse', 'refs/heads/$branch']);
  expect(res.exitCode, 0, reason: 'git rev-parse failed: ${res.stderr}');
  return (res.stdout as String).trim();
}

Future<String> _worktreeList(String repoDir) async {
  final res = await _git(repoDir, ['worktree', 'list']);
  expect(res.exitCode, 0, reason: 'git worktree list failed: ${res.stderr}');
  return res.stdout as String;
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
  new(this.workspace);

  final Workspace workspace;

  @override
  Future<Result<Workspace>> getById(String id) async => id == workspace.id
      ? Success(workspace)
      : FailureResult(NotFoundFailure('Workspace "$id" not found.'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SingleWorkflowRepository implements WorkflowRepository {
  new(this.workflow);

  final Workflow workflow;

  @override
  Future<Result<Workflow>> getById(String id) async => id == workflow.id
      ? Success(workflow)
      : FailureResult(NotFoundFailure('Workflow "$id" not found.'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeActiveRunLookup implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceRoot,
  ) async => const Success(<({String path, String? branch})>[]);
}

void main() {
  Future<String> registerWorkspace(SocketHttpClient http, Directory dir) async {
    final res = await http.post(
      '/api/v1/workspaces',
      body: jsonEncode(CreateWorkspaceRequest(rootPath: dir.path).toJson()),
    );
    expect(res.statusCode, 201);
    return Workspace.fromJson(res.json).id;
  }

  Future<String> createCommandWorkflow(SocketHttpClient http) async {
    final res = await http.post(
      '/api/v1/workflows',
      body: jsonEncode(
        const CreateWorkflowRequest(
          name: 'QuickCommand',
          entryNodeId: 'n1',
          nodes: <WorkflowNode>[
            WorkflowNode(
              id: 'n1',
              type: NodeTypeId.command,
              label: 'Echo',
              position: WorkflowPosition(x: 0, y: 0),
              config: <String, Object?>{
                'command': 'echo',
                'args': <String>['ok'],
              },
            ),
          ],
        ).toJson(),
      ),
    );
    expect(res.statusCode, 201);
    return WorkflowResponse.fromJson(res.json).workflow.id;
  }

  test('1. cancel during blocked hook kills tree, ends cancelled, removes '
      'worktree and created branch, keeps main', () async {
    final dataDir = (await createTempDir()).path;
    final backend = await startBackend(dataDir);
    final http = SocketHttpClient(backend.socketPath);
    addTearDown(http.close);

    final repo = await SlowHookRepo.create();
    final wsId = await registerWorkspace(http, repo.dir);
    final wfId = await createCommandWorkflow(http);

    final startRes = await http.post(
      '/api/v1/runs',
      body: jsonEncode(
        StartRunRequest(
          workflowId: wfId,
          workspaceId: wsId,
          target: const RunTarget.newWorktree(name: 'prep-cancel'),
        ).toJson(),
      ),
    );
    expect(startRes.statusCode, 201);
    final run = Run.fromJson(startRes.json);
    expect(run.status, RunStatus.preparing);

    await repo.waitUntilHookEntered();

    final cancelRes = await http.post('/api/v1/runs/${run.id}/cancel');
    expect(cancelRes.statusCode, 200);
    final cancelled = Run.fromJson(cancelRes.json);
    expect(cancelled.status, RunStatus.cancelled);

    repo.release();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(repo.hookSurvived, isFalse);

    expect(Directory(run.worktreePath!).existsSync(), isFalse);
    expect(await _worktreeList(repo.dir.path), isNot(contains('prep-cancel')));
    expect(await _branchExists(repo.dir.path, run.worktreeBranch!), isFalse);
    expect(await _branchExists(repo.dir.path, 'main'), isTrue);

    final eventsRes = await http.get('/api/v1/runs/${run.id}/events');
    final items = (eventsRes.json['items']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final types = items.map((e) => e['type']).toList();
    expect(
      types,
      containsAllInOrder(<String>[
        'run.preparing',
        'run.cancelling',
        'run.cancelled',
      ]),
    );
    expect(types, isNot(contains('run.started')));
    final cancelling = items.firstWhere((e) => e['type'] == 'run.cancelling');
    expect(
      (cancelling['payload']! as Map<String, Object?>)['from'],
      'preparing',
    );
  });

  test('2. forced workflow delete during preparation kills hook and cleans '
      'worktree and branch', () async {
    final dataDir = (await createTempDir()).path;
    final backend = await startBackend(dataDir);
    final http = SocketHttpClient(backend.socketPath);
    addTearDown(http.close);

    final repo = await SlowHookRepo.create();
    final wsId = await registerWorkspace(http, repo.dir);
    final wfId = await createCommandWorkflow(http);

    final startRes = await http.post(
      '/api/v1/runs',
      body: jsonEncode(
        StartRunRequest(
          workflowId: wfId,
          workspaceId: wsId,
          target: const RunTarget.newWorktree(name: 'prep-force-del'),
        ).toJson(),
      ),
    );
    expect(startRes.statusCode, 201);
    final run = Run.fromJson(startRes.json);

    await repo.waitUntilHookEntered();

    final delRes = await http.delete('/api/v1/workflows/$wfId?force=true');
    expect(delRes.statusCode, 202);
    final accepted = WorkflowDeletionAccepted.fromJson(delRes.json);

    for (var i = 0; i < 300; i++) {
      final statusRes = await http.get(
        '/api/v1/workflow-deletions/${accepted.operationId}',
      );
      expect(statusRes.statusCode, 200);
      final status = WorkflowDeletionStatus.fromJson(statusRes.json);
      if (status.phase == WorkflowDeletionPhase.done) {
        expect(status.outcome, WorkflowDeletionOutcome.deleted);
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    repo.release();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(repo.hookSurvived, isFalse);
    expect(Directory(run.worktreePath!).existsSync(), isFalse);
    expect(await _branchExists(repo.dir.path, run.worktreeBranch!), isFalse);
    expect(await _branchExists(repo.dir.path, 'main'), isTrue);
  });

  test('3. backend shutdown during preparation kills hook, cleans up, and '
      'persists cancelled', () async {
    final dataDir = (await createTempDir()).path;
    final backend = await startBackend(dataDir, stopOnTearDown: false);
    final http = SocketHttpClient(backend.socketPath);
    addTearDown(http.close);

    final repo = await SlowHookRepo.create();
    final wsId = await registerWorkspace(http, repo.dir);
    final wfId = await createCommandWorkflow(http);

    final startRes = await http.post(
      '/api/v1/runs',
      body: jsonEncode(
        StartRunRequest(
          workflowId: wfId,
          workspaceId: wsId,
          target: const RunTarget.newWorktree(name: 'prep-shutdown'),
        ).toJson(),
      ),
    );
    expect(startRes.statusCode, 201);
    final run = Run.fromJson(startRes.json);

    await repo.waitUntilHookEntered();
    await backend.stop();

    repo.release();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(repo.hookSurvived, isFalse);
    expect(Directory(run.worktreePath!).existsSync(), isFalse);
    expect(await _branchExists(repo.dir.path, run.worktreeBranch!), isFalse);
    expect(await _branchExists(repo.dir.path, 'main'), isTrue);

    final reopened = await startBackend(dataDir);
    final http2 = SocketHttpClient(reopened.socketPath);
    addTearDown(http2.close);
    final getRes = await http2.get('/api/v1/runs/${run.id}');
    expect(getRes.statusCode, 200);
    expect(Run.fromJson(getRes.json).status, RunStatus.cancelled);
  });

  test('4. fan-out parent cancel while child prepares cancels child, kills '
      'hook, and cleans child worktree and branch', () async {
    final repo = await SlowHookRepo.create();
    final head = await _branchSha(repo.dir.path, 'main');
    final worktreesDir = await createTempDir();
    final managed = currentProcessTreeKiller();
    addTearDown(() => managed.killer.killTree(runId: 'child-prep'));

    final preparations = RunPreparationRegistry();
    final childWorkflow = Workflow(
      id: 'child-wf',
      name: 'Child',
      entryNodeId: 'c1',
      nodes: <WorkflowNode>[
        const WorkflowNode(
          id: 'c1',
          type: NodeTypeId.command,
          label: 'c1',
          position: WorkflowPosition(x: 0, y: 0),
        ),
      ],
      edges: const <WorkflowEdge>[],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final parentWorkflow = Workflow(
      id: 'parent-wf',
      name: 'Parent',
      entryNodeId: 'prep',
      nodes: <WorkflowNode>[
        const WorkflowNode(
          id: 'prep',
          type: NodeTypeId.command,
          label: 'Prep',
          position: WorkflowPosition(x: 0, y: 0),
        ),
        WorkflowNode(
          id: 'fan',
          type: NodeTypeId.fanOut,
          label: 'Fan',
          position: const WorkflowPosition(x: 100, y: 0),
          config: <String, Object?>{
            'workflowId': childWorkflow.id,
            'itemsNodeId': 'prep',
            'itemsPath': 'items',
            'placement': 'worktree',
          },
        ),
      ],
      edges: <WorkflowEdge>[edge('prep', 'onSuccess', 'fan')],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    final workspace = Workspace(
      id: 'ws-slow',
      name: 'Slow',
      rootPath: repo.dir.path,
      isGit: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final git = GitClient(
      const IoProcessRunner(),
      tracked: DartProcessRunner(processTracker: managed.tracker),
    );

    late RunService runService;
    final harness = EngineHarness(
      preparations: preparations,
      childRuns: () => runService,
    );
    harness.script.on('prep', [
      (_) async => const Success(
        NodeOutcome(
          outputLabel: 'onSuccess',
          data: <String, Object?>{
            'items': <String>['Child 1'],
          },
        ),
      ),
    ]);
    runService = RunService(
      runs: harness.runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workflows: _SingleWorkflowRepository(childWorkflow),
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(workspace),
        capabilities: WorkspaceCapabilitiesService(git),
      ),
      worktrees: WorktreeService(
        git: git,
        activeRuns: _FakeActiveRunLookup(),
        worktreesDir: worktreesDir.path,
      ),
      engine: harness.engine,
      attachments: harness.attachments,
      processTreeKiller: managed.killer,
      preparations: preparations,
    );
    addTearDown(runService.waitForActiveExecutions);

    final parent = Run(
      id: 'parent-run',
      workflowId: parentWorkflow.id,
      workflowName: parentWorkflow.name,
      workflowDefinition: parentWorkflow,
      workspaceId: workspace.id,
      workspaceRoot: workspace.rootPath,
      status: RunStatus.running,
      startedAt: DateTime.utc(2026),
    );
    await harness.runs.create(parent);
    final startFuture = harness.engine.start(parent.id);

    await repo.waitUntilHookEntered();

    final children = (await harness.runs.listChildren(parent.id)).valueOrNull!;
    expect(children, hasLength(1));
    final child = children.single;
    expect(child.status, RunStatus.preparing);

    final parentCancel = await runService.cancelRun(parent.id);
    expect(parentCancel, isA<Success<Run>>());
    expect(parentCancel.valueOrNull!.status, RunStatus.cancelled);
    await startFuture;
    await runService.waitForActiveExecutions();

    final updatedChild = (await harness.runs.getById(child.id)).valueOrNull!;
    expect(updatedChild.status, RunStatus.cancelled);

    repo.release();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(repo.hookSurvived, isFalse);
    expect(Directory(child.worktreePath!).existsSync(), isFalse);
    expect(await _branchExists(repo.dir.path, child.worktreeBranch!), isFalse);
    expect(head, isNotEmpty);
  });

  test('5. startup recovery fails preparing runs, cleans worktree and branch, '
      'and survives missing workspaceRoot', () async {
    final dataDir = (await createTempDir()).path;
    final repoDir = await createTempDir();
    await _git(repoDir.path, ['init', '-b', 'main']);
    await _git(repoDir.path, ['config', 'user.email', 't@example.com']);
    await _git(repoDir.path, ['config', 'user.name', 'Test']);
    File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('a');
    await _git(repoDir.path, ['add', '.']);
    await _git(repoDir.path, ['commit', '-m', 'init']);
    final mainSha = await _branchSha(repoDir.path, 'main');

    final wtPath = p.join(configFor(dataDir).worktreesDir, 'wt-recover');
    await Directory(p.dirname(wtPath)).create(recursive: true);
    expect(
      (await _git(repoDir.path, ['branch', 'hive/x', 'main'])).exitCode,
      0,
    );
    expect(
      (await _git(repoDir.path, [
        'worktree',
        'add',
        wtPath,
        'hive/x',
      ])).exitCode,
      0,
    );

    final wf = buildWorkflow(nodeIds: ['n1'], edges: []);
    final db = AppDatabase.open(File(configFor(dataDir).databasePath));
    try {
      final runs = DriftRunRepository(db);
      await runs.create(
        Run(
          id: 'prep-real',
          workflowName: wf.name,
          workflowDefinition: wf,
          workspaceRoot: repoDir.path,
          status: RunStatus.preparing,
          startedAt: DateTime.utc(2026),
          isolationMode: WorkspaceIsolationMode.worktree,
          worktreePath: wtPath,
          worktreeBranch: 'hive/x',
        ),
        reservation: WorktreeReservation(
          createdBranch: true,
          baseCommit: mainSha,
        ),
      );
      await runs.create(
        Run(
          id: 'prep-missing-ws',
          workflowName: wf.name,
          workflowDefinition: wf,
          workspaceRoot: p.join(dataDir, 'does-not-exist'),
          status: RunStatus.preparing,
          startedAt: DateTime.utc(2026),
          isolationMode: WorkspaceIsolationMode.worktree,
          worktreePath: p.join(dataDir, 'does-not-exist-wt'),
          worktreeBranch: 'hive/missing',
        ),
      );
    } finally {
      await db.close();
    }

    final backend = await startBackend(dataDir);
    final http = SocketHttpClient(backend.socketPath);
    addTearDown(http.close);

    final r1 = Run.fromJson((await http.get('/api/v1/runs/prep-real')).json);
    expect(r1.status, RunStatus.failed);
    expect(r1.errorMessage, 'preparation interrupted by a backend restart');
    expect(Directory(wtPath).existsSync(), isFalse);
    expect(await _branchExists(repoDir.path, 'hive/x'), isFalse);

    final eventsRes = await http.get('/api/v1/runs/prep-real/events');
    final types = (eventsRes.json['items']! as List<Object?>)
        .map((e) => (e! as Map<String, Object?>)['type'])
        .toList();
    expect(types, contains('run.failed'));

    final r2 = Run.fromJson(
      (await http.get('/api/v1/runs/prep-missing-ws')).json,
    );
    expect(r2.status, RunStatus.failed);
    expect(r2.errorMessage, 'preparation interrupted by a backend restart');
  });

  test('6. startup recovery never deletes a pre-existing branch', () async {
    final dataDir = (await createTempDir()).path;
    final repoDir = await createTempDir();
    await _git(repoDir.path, ['init', '-b', 'main']);
    await _git(repoDir.path, ['config', 'user.email', 't@example.com']);
    await _git(repoDir.path, ['config', 'user.name', 'Test']);
    File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('a');
    await _git(repoDir.path, ['add', '.']);
    await _git(repoDir.path, ['commit', '-m', 'init']);
    final mainSha = await _branchSha(repoDir.path, 'main');
    expect(
      (await _git(repoDir.path, ['branch', 'existing-feat', 'main'])).exitCode,
      0,
    );

    final wtPath = p.join(configFor(dataDir).worktreesDir, 'wt-existing');
    await Directory(p.dirname(wtPath)).create(recursive: true);
    expect(
      (await _git(repoDir.path, [
        'worktree',
        'add',
        wtPath,
        'existing-feat',
      ])).exitCode,
      0,
    );

    final wf = buildWorkflow(nodeIds: ['n1'], edges: []);
    final db = AppDatabase.open(File(configFor(dataDir).databasePath));
    try {
      final runs = DriftRunRepository(db);
      await runs.create(
        Run(
          id: 'prep-existing-br',
          workflowName: wf.name,
          workflowDefinition: wf,
          workspaceRoot: repoDir.path,
          status: RunStatus.preparing,
          startedAt: DateTime.utc(2026),
          isolationMode: WorkspaceIsolationMode.worktree,
          worktreePath: wtPath,
          worktreeBranch: 'existing-feat',
        ),
        reservation: WorktreeReservation(
          createdBranch: false,
          baseCommit: mainSha,
        ),
      );
    } finally {
      await db.close();
    }

    final backend = await startBackend(dataDir);
    final http = SocketHttpClient(backend.socketPath);
    addTearDown(http.close);

    final r = Run.fromJson(
      (await http.get('/api/v1/runs/prep-existing-br')).json,
    );
    expect(r.status, RunStatus.failed);
    expect(Directory(wtPath).existsSync(), isFalse);
    expect(await _branchExists(repoDir.path, 'existing-feat'), isTrue);
  });
}
