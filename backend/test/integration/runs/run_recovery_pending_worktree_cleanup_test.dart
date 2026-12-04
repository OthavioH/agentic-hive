@Timeout(Duration(seconds: 90))
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_recovery_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/temporary_worktree_cleanup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/engine/support/engine_harness.dart';
import '../../unit/engine/support/in_memory_repositories.dart';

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

final class _FailingRunRepository implements RunRepository {
  new(this._inner, {this.failListStatus, this.throwOnGetById});

  final InMemoryRunRepository _inner;
  final RunStatus? failListStatus;
  final String? throwOnGetById;

  @override
  Future<Result<List<Run>>> listByStatus(RunStatus status) {
    if (status == failListStatus) {
      return Future.value(
        const FailureResult(PersistenceFailure('listByStatus failed')),
      );
    }
    return _inner.listByStatus(status);
  }

  @override
  Future<Result<Run>> getById(String id) {
    if (id == throwOnGetById) {
      return Future.error(StateError('boom'));
    }
    return _inner.getById(id);
  }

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
  late InMemoryRunRepository runs;
  late InMemoryCheckpointRepository checkpoints;
  late InMemoryRunEventRepository events;
  late TemporaryWorktreeCleanup cleanup;
  late RunRecoveryService recovery;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('run_recovery_wt_');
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
    runs = InMemoryRunRepository();
    checkpoints = InMemoryCheckpointRepository();
    events = InMemoryRunEventRepository();
    cleanup = TemporaryWorktreeCleanup(
      runs: runs,
      events: events,
      workspaces: _FakeWorkspaceRepository(workspace),
      worktrees: worktreeService,
      activeRuns: _FakeActiveRunLookup(),
    );
    recovery = RunRecoveryService(
      runs: runs,
      checkpoints: checkpoints,
      events: events,
      worktrees: worktreeService,
      worktreeCleanup: cleanup,
    );
  });

  tearDown(() async {
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup of temp folders.
    }
  });

  Future<({Run run, Worktree wt})> seedRun({
    required String runId,
    required RunStatus status,
    required WorktreeCleanupState worktreeCleanup,
  }) async {
    final wt = (await worktreeService.create(
      workspace,
      CreateWorktreeRequest(name: runId, branch: 'hive/$runId'),
    )).valueOrNull!;
    final finishedAt = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final run = Run(
      id: runId,
      workflowId: 'wf-1',
      workflowName: 'Test workflow',
      workflowDefinition: buildWorkflow(nodeIds: ['n1'], edges: const []),
      workspaceRoot: repoDir.path,
      workspaceId: workspace.id,
      status: status,
      startedAt: DateTime.utc(2026),
      finishedAt: finishedAt,
      isolationMode: WorkspaceIsolationMode.worktree,
      worktreePath: wt.path,
      worktreeBranch: wt.branch,
      removeWorktreeOnFinish: true,
      worktreeTemporary: true,
      worktreeCleanup: worktreeCleanup,
    );
    await runs.create(run);
    return (run: run, wt: wt);
  }

  List<RunEvent> eventsFor(String runId) =>
      events.events.where((e) => e.runId == runId).toList();

  test(
    'succeeded run with pending cleanup has its worktree removed on recovery',
    () async {
      final seeded = await seedRun(
        runId: 'run-ok',
        status: RunStatus.succeeded,
        worktreeCleanup: WorktreeCleanupState.pending,
      );

      final res = await recovery.recoverOrphanedRuns();
      expect(res.isSuccess, isTrue);

      expect(Directory(seeded.wt.path).existsSync(), isFalse);
      expect(await _branchExists(repoDir.path, seeded.wt.branch!), isTrue);

      final stored = (await runs.getById('run-ok')).valueOrNull!;
      expect(stored.worktreeCleanup, WorktreeCleanupState.removed);
      expect(stored.status, RunStatus.succeeded);
      expect(stored.finishedAt, seeded.run.finishedAt);

      final runEvents = eventsFor('run-ok');
      expect(runEvents, hasLength(1));
      expect(runEvents.single.type, RunEventType.worktreeRemoved);
    },
  );

  test('pending cleanup with uncommitted changes ends skipped', () async {
    final seeded = await seedRun(
      runId: 'run-dirty',
      status: RunStatus.succeeded,
      worktreeCleanup: WorktreeCleanupState.pending,
    );
    await File(p.join(seeded.wt.path, 'dirty.txt')).writeAsString('dirty\n');

    final res = await recovery.recoverOrphanedRuns();
    expect(res.isSuccess, isTrue);

    expect(Directory(seeded.wt.path).existsSync(), isTrue);
    final stored = (await runs.getById('run-dirty')).valueOrNull!;
    expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);

    final runEvents = eventsFor('run-dirty');
    expect(runEvents, hasLength(1));
    expect(runEvents.single.type, RunEventType.worktreeRemovalSkipped);
    expect(runEvents.single.payload['reason'], 'uncommittedChanges');
  });

  test('runs with cleanup none, removed or skipped are untouched', () async {
    final noneRun = await seedRun(
      runId: 'run-none',
      status: RunStatus.succeeded,
      worktreeCleanup: WorktreeCleanupState.none,
    );
    final removedRun = await seedRun(
      runId: 'run-removed',
      status: RunStatus.succeeded,
      worktreeCleanup: WorktreeCleanupState.removed,
    );
    final skippedRun = await seedRun(
      runId: 'run-skipped',
      status: RunStatus.succeeded,
      worktreeCleanup: WorktreeCleanupState.skipped,
    );

    final res = await recovery.recoverOrphanedRuns();
    expect(res.isSuccess, isTrue);

    expect(Directory(noneRun.wt.path).existsSync(), isTrue);
    expect(Directory(removedRun.wt.path).existsSync(), isTrue);
    expect(Directory(skippedRun.wt.path).existsSync(), isTrue);

    expect(
      (await runs.getById('run-none')).valueOrNull!.worktreeCleanup,
      WorktreeCleanupState.none,
    );
    expect(
      (await runs.getById('run-removed')).valueOrNull!.worktreeCleanup,
      WorktreeCleanupState.removed,
    );
    expect(
      (await runs.getById('run-skipped')).valueOrNull!.worktreeCleanup,
      WorktreeCleanupState.skipped,
    );

    expect(eventsFor('run-none'), isEmpty);
    expect(eventsFor('run-removed'), isEmpty);
    expect(eventsFor('run-skipped'), isEmpty);
  });

  test(
    'cancelled root run without children and pending cleanup is removed',
    () async {
      final seeded = await seedRun(
        runId: 'run-cancelled',
        status: RunStatus.cancelled,
        worktreeCleanup: WorktreeCleanupState.pending,
      );

      final res = await recovery.recoverOrphanedRuns();
      expect(res.isSuccess, isTrue);

      expect(Directory(seeded.wt.path).existsSync(), isFalse);
      expect(await _branchExists(repoDir.path, seeded.wt.branch!), isTrue);
      expect(
        (await runs.getById('run-cancelled')).valueOrNull!.worktreeCleanup,
        WorktreeCleanupState.removed,
      );
    },
  );

  test('recovery without worktreeCleanup leaves pending runs alone', () async {
    final seeded = await seedRun(
      runId: 'run-no-cleanup',
      status: RunStatus.succeeded,
      worktreeCleanup: WorktreeCleanupState.pending,
    );
    final recoveryWithoutCleanup = RunRecoveryService(
      runs: runs,
      checkpoints: checkpoints,
      events: events,
      worktrees: worktreeService,
    );

    final res = await recoveryWithoutCleanup.recoverOrphanedRuns();
    expect(res.isSuccess, isTrue);

    expect(Directory(seeded.wt.path).existsSync(), isTrue);
    expect(
      (await runs.getById('run-no-cleanup')).valueOrNull!.worktreeCleanup,
      WorktreeCleanupState.pending,
    );
  });

  test('startup succeeds when listing or cleaning a run fails', () async {
    final seeded = await seedRun(
      runId: 'run-throw',
      status: RunStatus.cancelled,
      worktreeCleanup: WorktreeCleanupState.pending,
    );
    final failingRuns = _FailingRunRepository(
      runs,
      failListStatus: RunStatus.succeeded,
      throwOnGetById: 'run-throw',
    );
    final failingCleanup = TemporaryWorktreeCleanup(
      runs: failingRuns,
      events: events,
      workspaces: _FakeWorkspaceRepository(workspace),
      worktrees: worktreeService,
      activeRuns: _FakeActiveRunLookup(),
    );
    final failingRecovery = RunRecoveryService(
      runs: failingRuns,
      checkpoints: checkpoints,
      events: events,
      worktrees: worktreeService,
      worktreeCleanup: failingCleanup,
    );

    final res = await failingRecovery.recoverOrphanedRuns();
    expect(res.isSuccess, isTrue);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
  });
}
