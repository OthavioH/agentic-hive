import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_event_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_service.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_deletion_operation.dart';
import 'package:agentic_hive_backend/src/domain/workflows/workflow_deletion_registry.dart';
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

import '../engine/support/engine_harness.dart';
import '../engine/support/in_memory_repositories.dart';

final class _FakeProcessRunner implements ProcessRunner {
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
      createdAt: DateTime.utc(2026, 11, 23, 10),
      updatedAt: DateTime.utc(2026, 11, 23, 10),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SingleWorkflowRepository implements WorkflowRepository {
  new(this.workflow, {required this.onGet});

  final Workflow workflow;
  final void Function() onGet;

  @override
  Future<Result<Workflow>> getById(String id) async {
    onGet();
    return Success(workflow);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WorkflowDeletionOperation op(
  String id,
  String workflowId, {
  String? workspaceId,
}) => WorkflowDeletionOperation(
  id: id,
  workflowId: workflowId,
  scope: DefinitionScope.ofWorkspaceId(workspaceId),
  phase: WorkflowDeletionPhase.deletingRuns,
  startedAt: DateTime.utc(2026, 11, 23, 10),
);

void main() {
  late WorkflowDeletionRegistry registry;
  late RunService service;

  setUp(() {
    registry = WorkflowDeletionRegistry();
    service = RunService(
      runs: InMemoryRunRepository(),
      checkpoints: InMemoryCheckpointRepository(),
      events: InMemoryRunEventRepository(),
      deletions: registry,
    );
  });

  StartRunRequest request({
    String workflowId = 'wf-1',
    String workspaceId = 'ws-1',
  }) => StartRunRequest(workflowId: workflowId, workspaceId: workspaceId);

  test('startRun refuses with WorkflowDeletingFailure while the workflow is '
      'being deleted', () async {
    registry.start(op('op-1', 'wf-1', workspaceId: 'ws-1'));

    final result = await service.startRun(request());

    final failure = result.failureOrNull! as WorkflowDeletingFailure;
    expect(failure.operationId, 'op-1');
    expect(failure.message, 'Workflow "wf-1" is being deleted.');
  });

  test('startRun refuses while the global workflow with that id is being '
      'deleted', () async {
    registry.start(op('op-2', 'wf-1'));

    final result = await service.startRun(request());

    final failure = result.failureOrNull! as WorkflowDeletingFailure;
    expect(failure.operationId, 'op-2');
  });

  test('startRun passes the guard when nothing is being deleted', () async {
    final result = await service.startRun(request());

    final failure = result.failureOrNull!;
    expect(failure, isA<UnexpectedFailure>());
    expect(failure.message, 'Workspace registry is not configured.');
  });

  test('startRun passes the guard after the operation finished', () async {
    registry
      ..start(op('op-1', 'wf-1', workspaceId: 'ws-1'))
      ..update(
        'op-1',
        (current) => current.copyWith(
          phase: WorkflowDeletionPhase.done,
          outcome: WorkflowDeletionOutcome.deleted,
        ),
      );

    final result = await service.startRun(request());

    expect(result.failureOrNull, isNot(isA<WorkflowDeletingFailure>()));
  });

  test('startRun refuses with WorkflowDeletingFailure when deletion starts '
      'between initial check and run creation', () async {
    final harness = EngineHarness();
    final runs = harness.runs;
    final gatedService = RunService(
      runs: runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workspaces: WorkspaceService(
        workspaces: _FakeWorkspaceRepository(),
        capabilities: const WorkspaceCapabilitiesService(
          GitClient(_FakeProcessRunner()),
        ),
      ),
      workflows: _SingleWorkflowRepository(
        Workflow(
          id: 'wf-1',
          name: 'Deploy',
          nodes: const [
            WorkflowNode(
              id: 'n1',
              type: 'start',
              label: 'Start',
              position: WorkflowPosition(x: 0, y: 0),
            ),
          ],
          edges: const [],
          createdAt: DateTime.utc(2026, 11, 23, 10),
          updatedAt: DateTime.utc(2026, 11, 23, 10),
        ),
        onGet: () => registry.start(op('op-race', 'wf-1', workspaceId: 'ws-1')),
      ),
      engine: harness.engine,
      deletions: registry,
    );

    final result = await gatedService.startRun(request());

    final failure = result.failureOrNull! as WorkflowDeletingFailure;
    expect(failure.operationId, 'op-race');
    expect((await runs.list()).valueOrNull!.items, isEmpty);
  });

  group('preparing rollback', () {
    late Directory tempRoot;
    late Directory repoDir;
    late Directory worktreesDir;

    Future<void> git(List<String> args) async {
      final res = await Process.run('git', [
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.com',
        ...args,
      ], workingDirectory: repoDir.path);
      if (res.exitCode != 0) fail('git ${args.join(' ')}: ${res.stderr}');
    }

    Future<bool> branchExists(String name) async {
      final res = await Process.run('git', [
        '-C',
        repoDir.path,
        'rev-parse',
        '--verify',
        '--quiet',
        'refs/heads/$name',
      ]);
      return res.exitCode == 0;
    }

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('hive_prep_rollback_');
      repoDir = Directory(p.join(tempRoot.path, 'repo'))..createSync();
      worktreesDir = Directory(p.join(tempRoot.path, 'worktrees'))
        ..createSync();
      await git(['init', '-b', 'main']);
      File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('a');
      await git(['add', '.']);
      await git(['commit', '-m', 'init']);
    });

    tearDown(() async {
      try {
        await tempRoot.delete(recursive: true);
      } on FileSystemException {
        // Best effort cleanup.
      }
    });

    Workflow sampleWorkflow() => Workflow(
      id: 'wf-1',
      name: 'Deploy',
      nodes: const [
        WorkflowNode(
          id: 'n1',
          type: 'start',
          label: 'Start',
          position: WorkflowPosition(x: 0, y: 0),
        ),
      ],
      edges: const [],
      createdAt: DateTime.utc(2026, 11, 23, 10),
      updatedAt: DateTime.utc(2026, 11, 23, 10),
    );

    test('deletion starting during preparing row creation rolls back row and '
        'branch', () async {
      final harness = EngineHarness();
      final hookedRuns = _HookedRunRepository(
        harness.runs,
        onCreate: () =>
            registry.start(op('op-mid', 'wf-1', workspaceId: 'ws-1')),
      );
      const gitClient = GitClient(IoProcessRunner());
      final svc = RunService(
        runs: hookedRuns,
        checkpoints: harness.checkpoints,
        events: harness.events,
        workspaces: WorkspaceService(
          workspaces: _GitWorkspaceRepository(repoDir.path),
          capabilities: const WorkspaceCapabilitiesService(gitClient),
        ),
        workflows: _SingleWorkflowRepository(sampleWorkflow(), onGet: () {}),
        worktrees: WorktreeService(
          git: gitClient,
          activeRuns: _EmptyActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
        engine: harness.engine,
        deletions: registry,
      );

      final res = await svc.startRun(
        const StartRunRequest(
          workflowId: 'wf-1',
          workspaceId: 'ws-1',
          target: RunTarget.newWorktree(name: 'del-wt', branch: 'del-br'),
        ),
      );

      expect(res.failureOrNull, isA<WorkflowDeletingFailure>());
      expect(harness.runs.runs, isEmpty);
      expect(await branchExists('del-br'), isFalse);
    });

    test('event append failure rolls back preparing row and branch', () async {
      final harness = EngineHarness();
      const gitClient = GitClient(IoProcessRunner());
      final svc = RunService(
        runs: harness.runs,
        checkpoints: harness.checkpoints,
        events: _FailingEventRepository(),
        workspaces: WorkspaceService(
          workspaces: _GitWorkspaceRepository(repoDir.path),
          capabilities: const WorkspaceCapabilitiesService(gitClient),
        ),
        workflows: _SingleWorkflowRepository(sampleWorkflow(), onGet: () {}),
        worktrees: WorktreeService(
          git: gitClient,
          activeRuns: _EmptyActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
        engine: harness.engine,
        deletions: registry,
      );

      final res = await svc.startRun(
        const StartRunRequest(
          workflowId: 'wf-1',
          workspaceId: 'ws-1',
          target: RunTarget.newWorktree(name: 'evt-wt', branch: 'evt-br'),
        ),
      );

      expect(res.failureOrNull, isA<PersistenceFailure>());
      expect(harness.runs.runs, isEmpty);
      expect(await branchExists('evt-br'), isFalse);
    });

    test('exception between reserve and launch rolls back preparing row and '
        'branch', () async {
      final harness = EngineHarness();
      const gitClient = GitClient(IoProcessRunner());
      final svc = RunService(
        runs: harness.runs,
        checkpoints: harness.checkpoints,
        events: _ThrowingEventRepository(),
        workspaces: WorkspaceService(
          workspaces: _GitWorkspaceRepository(repoDir.path),
          capabilities: const WorkspaceCapabilitiesService(gitClient),
        ),
        workflows: _SingleWorkflowRepository(sampleWorkflow(), onGet: () {}),
        worktrees: WorktreeService(
          git: gitClient,
          activeRuns: _EmptyActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
        engine: harness.engine,
        deletions: registry,
      );

      await expectLater(
        svc.startRun(
          const StartRunRequest(
            workflowId: 'wf-1',
            workspaceId: 'ws-1',
            target: RunTarget.newWorktree(name: 'exc-wt', branch: 'exc-br'),
          ),
        ),
        throwsA(isA<StateError>()),
      );
      expect(harness.runs.runs, isEmpty);
      expect(await branchExists('exc-br'), isFalse);
    });

    bool directoryExists(String path) {
      try {
        return Directory(path).existsSync();
      } on FileSystemException {
        // Windows throws access denied while a directory is delete-pending.
        return true;
      }
    }

    Future<void> pollUntil(Future<bool> Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (DateTime.now().isBefore(deadline)) {
        if (await condition()) return;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      fail('Timed out waiting for condition.');
    }

    test('failed updateStatus(running) after worktree add fails the run and '
        'cleans up worktree and branch', () async {
      final harness = EngineHarness();
      harness.runs.failingStatuses.add(RunStatus.running);
      const gitClient = GitClient(IoProcessRunner());
      final svc = RunService(
        runs: harness.runs,
        checkpoints: harness.checkpoints,
        events: harness.events,
        workspaces: WorkspaceService(
          workspaces: _GitWorkspaceRepository(repoDir.path),
          capabilities: const WorkspaceCapabilitiesService(gitClient),
        ),
        workflows: _SingleWorkflowRepository(sampleWorkflow(), onGet: () {}),
        worktrees: WorktreeService(
          git: gitClient,
          activeRuns: _EmptyActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
        engine: harness.engine,
        deletions: registry,
      );

      final res = await svc.startRun(
        const StartRunRequest(
          workflowId: 'wf-1',
          workspaceId: 'ws-1',
          target: RunTarget.newWorktree(name: 'upd-wt', branch: 'upd-br'),
        ),
      );

      expect(res.isSuccess, isTrue);
      final run = res.valueOrNull!;
      expect(run.status, RunStatus.preparing);
      final worktreePath = run.worktreePath!;

      await pollUntil(
        () async => harness.runs.runs[run.id]?.status == RunStatus.failed,
      );
      await pollUntil(
        () async =>
            !directoryExists(worktreePath) && !(await branchExists('upd-br')),
      );

      final finalRun = harness.runs.runs[run.id]!;
      expect(finalRun.status, RunStatus.failed);
      expect(finalRun.errorMessage, 'disk full');

      final events = harness.events.events
          .where((e) => e.runId == run.id)
          .toList();
      final types = events.map((e) => e.type).toList();
      expect(types, contains(RunEventType.runPreparing));
      expect(types, contains(RunEventType.runFailed));
      expect(types, isNot(contains(RunEventType.runStarted)));
      final failedEvent = events.firstWhere(
        (e) => e.type == RunEventType.runFailed,
      );
      expect(failedEvent.payload['reason'], 'disk full');
      expect(Directory(worktreePath).existsSync(), isFalse);
      expect(await branchExists('upd-br'), isFalse);
    });

    test('exception during preparation completion fails the run and cleans up '
        'worktree and branch', () async {
      final harness = EngineHarness();
      final throwingRuns = _ThrowingOnRunningRunRepository(harness.runs);
      const gitClient = GitClient(IoProcessRunner());
      final svc = RunService(
        runs: throwingRuns,
        checkpoints: harness.checkpoints,
        events: harness.events,
        workspaces: WorkspaceService(
          workspaces: _GitWorkspaceRepository(repoDir.path),
          capabilities: const WorkspaceCapabilitiesService(gitClient),
        ),
        workflows: _SingleWorkflowRepository(sampleWorkflow(), onGet: () {}),
        worktrees: WorktreeService(
          git: gitClient,
          activeRuns: _EmptyActiveRunLookup(),
          worktreesDir: worktreesDir.path,
        ),
        engine: harness.engine,
        deletions: registry,
      );

      final res = await svc.startRun(
        const StartRunRequest(
          workflowId: 'wf-1',
          workspaceId: 'ws-1',
          target: RunTarget.newWorktree(name: 'crash-wt', branch: 'crash-br'),
        ),
      );

      expect(res.isSuccess, isTrue);
      final run = res.valueOrNull!;
      expect(run.status, RunStatus.preparing);
      final worktreePath = run.worktreePath!;

      await pollUntil(
        () async => harness.runs.runs[run.id]?.status == RunStatus.failed,
      );
      await pollUntil(
        () async =>
            !directoryExists(worktreePath) && !(await branchExists('crash-br')),
      );

      final finalRun = harness.runs.runs[run.id]!;
      expect(finalRun.status, RunStatus.failed);
      expect(finalRun.errorMessage, contains('db connection lost'));

      final events = harness.events.events
          .where((e) => e.runId == run.id)
          .toList();
      final types = events.map((e) => e.type).toList();
      expect(types, contains(RunEventType.runPreparing));
      expect(types, contains(RunEventType.runFailed));
      expect(types, isNot(contains(RunEventType.runStarted)));
      final failedEvent = events.firstWhere(
        (e) => e.type == RunEventType.runFailed,
      );
      expect(failedEvent.payload['reason'], contains('db connection lost'));
      expect(Directory(worktreePath).existsSync(), isFalse);
      expect(await branchExists('crash-br'), isFalse);
    });
  });
}

final class _EmptyActiveRunLookup implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success({});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}

final class _GitWorkspaceRepository implements WorkspaceRepository {
  new(this.rootPath);

  final String rootPath;

  @override
  Future<Result<Workspace>> getById(String id) async => Success(
    Workspace(
      id: id,
      name: 'Repo',
      rootPath: rootPath,
      isGit: true,
      createdAt: DateTime.utc(2026, 11, 23, 10),
      updatedAt: DateTime.utc(2026, 11, 23, 10),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _HookedRunRepository implements RunRepository {
  new(this._inner, {required this.onCreate});

  final InMemoryRunRepository _inner;
  final void Function() onCreate;

  @override
  Future<Result<Run>> create(
    Run run, {
    WorktreeReservation? reservation,
  }) async {
    final res = await _inner.create(run, reservation: reservation);
    onCreate();
    return res;
  }

  @override
  Future<Result<Run>> updateStatus(
    String id, {
    required RunStatus status,
    required DateTime changedAt,
    DateTime? finishedAt,
    String? errorMessage,
    bool clearFinishedAt = false,
    bool clearErrorMessage = false,
  }) => _inner.updateStatus(
    id,
    status: status,
    changedAt: changedAt,
    finishedAt: finishedAt,
    errorMessage: errorMessage,
    clearFinishedAt: clearFinishedAt,
    clearErrorMessage: clearErrorMessage,
  );

  @override
  Future<Result<List<String>>> delete(String id) => _inner.delete(id);

  @override
  Future<Result<List<Run>>> listByStatus(RunStatus status) =>
      _inner.listByStatus(status);

  @override
  Future<Result<void>> clearWorktreeTemporary({
    required String workspaceId,
    required String worktreePath,
    required String exceptRunId,
  }) => _inner.clearWorktreeTemporary(
    workspaceId: workspaceId,
    worktreePath: worktreePath,
    exceptRunId: exceptRunId,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FailingEventRepository implements RunEventRepository {
  @override
  Future<Result<RunEvent>> append({
    required String id,
    required String runId,
    required RunEventType type,
    required DateTime createdAt,
    int? sequence,
    String? nodeId,
    String? edgeId,
    JsonMap payload = const {},
  }) async => const FailureResult(PersistenceFailure('append failed'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ThrowingEventRepository implements RunEventRepository {
  @override
  Future<Result<RunEvent>> append({
    required String id,
    required String runId,
    required RunEventType type,
    required DateTime createdAt,
    int? sequence,
    String? nodeId,
    String? edgeId,
    JsonMap payload = const {},
  }) async => throw StateError('event store crashed');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ThrowingOnRunningRunRepository implements RunRepository {
  new(this._inner);

  final InMemoryRunRepository _inner;

  @override
  Future<Result<Run>> create(Run run, {WorktreeReservation? reservation}) =>
      _inner.create(run, reservation: reservation);

  @override
  Future<Result<Run>> getById(String id) => _inner.getById(id);

  @override
  Future<Result<Run>> updateStatus(
    String id, {
    required RunStatus status,
    required DateTime changedAt,
    DateTime? finishedAt,
    String? errorMessage,
    bool clearFinishedAt = false,
    bool clearErrorMessage = false,
  }) {
    if (status == RunStatus.running) {
      throw StateError('db connection lost');
    }
    return _inner.updateStatus(
      id,
      status: status,
      changedAt: changedAt,
      finishedAt: finishedAt,
      errorMessage: errorMessage,
      clearFinishedAt: clearFinishedAt,
      clearErrorMessage: clearErrorMessage,
    );
  }

  @override
  Future<Result<List<String>>> delete(String id) => _inner.delete(id);

  @override
  Future<Result<List<Run>>> listByStatus(RunStatus status) =>
      _inner.listByStatus(status);

  @override
  Future<Result<void>> clearWorktreeTemporary({
    required String workspaceId,
    required String worktreePath,
    required String exceptRunId,
  }) => _inner.clearWorktreeTemporary(
    workspaceId: workspaceId,
    worktreePath: worktreePath,
    exceptRunId: exceptRunId,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
