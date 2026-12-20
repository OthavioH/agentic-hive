import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_preparation_registry.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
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

import '../engine/support/engine_harness.dart';
import '../engine/support/in_memory_repositories.dart';

final class _BlockingNodeProcessRunner implements NodeProcessRunner {
  int calls = 0;
  Completer<Result<ProcessExecutionResult>>? _pending;
  final entered = Completer<void>();

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) {
    calls++;
    final completer = _pending = Completer<Result<ProcessExecutionResult>>();
    if (!entered.isCompleted) {
      entered.complete();
    }
    return completer.future;
  }

  void complete([
    ProcessExecutionResult result = const ProcessExecutionResult(
      exitCode: 1,
      stderr: 'killed',
    ),
  ]) {
    final c = _pending;
    if (c != null && !c.isCompleted) {
      c.complete(Success(result));
    }
  }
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

final class _HookedRunRepository implements RunRepository {
  new(this.inner, {required this.holdStatus, this.failStatusWith});

  final InMemoryRunRepository inner;
  final RunStatus holdStatus;
  final Failure? failStatusWith;
  final statusEntered = Completer<void>();
  final releaseStatus = Completer<void>();

  @override
  Future<Result<Run>> create(Run run, {WorktreeReservation? reservation}) =>
      inner.create(run, reservation: reservation);

  @override
  Future<Result<Run>> getById(String id) => inner.getById(id);

  @override
  Future<Result<Map<String, Run>>> getByIds(Iterable<String> ids) =>
      inner.getByIds(ids);

  @override
  Future<Result<WorktreeReservation?>> getReservation(String runId) =>
      inner.getReservation(runId);

  @override
  Future<Result<void>> updateWorktreeCleanup(
    String runId,
    WorktreeCleanupState state,
  ) => inner.updateWorktreeCleanup(runId, state);

  @override
  Future<Result<void>> clearWorktreeTemporary({
    required String workspaceId,
    required String worktreePath,
    required String exceptRunId,
  }) => inner.clearWorktreeTemporary(
    workspaceId: workspaceId,
    worktreePath: worktreePath,
    exceptRunId: exceptRunId,
  );

  @override
  Future<Result<List<Run>>> listByStatus(RunStatus status) =>
      inner.listByStatus(status);

  @override
  Future<Result<List<Run>>> listChildren(
    String parentRunId, {
    String? parentNodeId,
  }) => inner.listChildren(parentRunId, parentNodeId: parentNodeId);

  @override
  Future<Result<Run>> updateStatus(
    String id, {
    required RunStatus status,
    required DateTime changedAt,
    DateTime? finishedAt,
    String? errorMessage,
    bool clearFinishedAt = false,
    bool clearErrorMessage = false,
  }) async {
    if (status == holdStatus) {
      if (!statusEntered.isCompleted) {
        statusEntered.complete();
      }
      await releaseStatus.future;
      if (failStatusWith case final failure?) {
        return FailureResult(failure);
      }
    }
    return await inner.updateStatus(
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _git(String dir, List<String> args) async {
  final res = await Process.run('git', ['-C', dir, ...args]);
  if (res.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${res.stderr}');
  }
}

Future<bool> _branchExists(String dir, String branch) async {
  final res = await Process.run('git', [
    '-C',
    dir,
    'rev-parse',
    '--verify',
    '--quiet',
    'refs/heads/$branch',
  ]);
  return res.exitCode == 0;
}

void main() {
  late Directory tempRoot;
  late Directory repoDir;
  late Directory worktreesDir;
  late Workspace workspace;
  late Workflow workflow;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('prep_cancel_unit_');
    repoDir = Directory(p.join(tempRoot.path, 'repo'))..createSync();
    worktreesDir = Directory(p.join(tempRoot.path, 'worktrees'))..createSync();
    addTearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    await _git(repoDir.path, ['init', '-b', 'main']);
    await _git(repoDir.path, ['config', 'user.email', 't@example.com']);
    await _git(repoDir.path, ['config', 'user.name', 'Test']);
    File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('a');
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
    workflow = buildWorkflow(nodeIds: ['n1'], edges: []);
  });

  ({
    EngineHarness harness,
    RunService service,
    _BlockingNodeProcessRunner runner,
    RunPreparationRegistry preparations,
  })
  buildFixture({
    Duration cancelGracePeriod = const Duration(seconds: 10),
    RunRepository? overrideRuns,
  }) {
    final preparations = RunPreparationRegistry();
    final harness = EngineHarness(
      runsOverride: overrideRuns,
      cancelGracePeriod: cancelGracePeriod,
      preparations: preparations,
    );
    final runner = _BlockingNodeProcessRunner();
    final git = GitClient(const IoProcessRunner(), tracked: runner);
    final service = RunService(
      runs: overrideRuns ?? harness.runs,
      checkpoints: harness.checkpoints,
      events: harness.events,
      workflows: _SingleWorkflowRepository(workflow),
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
      processTreeKiller: harness.killer,
      preparations: preparations,
    );
    return (
      harness: harness,
      service: service,
      runner: runner,
      preparations: preparations,
    );
  }

  StartRunRequest startReq({String name = 'wt-1'}) => StartRunRequest(
    workflowId: workflow.id,
    workspaceId: workspace.id,
    target: RunTarget.newWorktree(name: name),
  );

  test('unconfirmed exit enters cancellationUncertain without cleanup, '
      'and Retry Cancel resolves to cancelled and cleans up', () async {
    final f = buildFixture();
    f.harness.killer.failure = const UnexpectedFailure('boom');

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    await f.runner.entered.future;

    final firstCancel = await f.service.cancelRun(started.id);
    expect(firstCancel, isA<Success<Run>>());
    final uncertain = firstCancel.valueOrNull!;
    expect(uncertain.status, RunStatus.cancellationUncertain);
    expect(uncertain.errorMessage, contains('boom'));
    expect(
      f.harness.events.events.map((e) => e.type),
      isNot(contains(RunEventType.runCancelled)),
    );
    expect(await _branchExists(repoDir.path, started.worktreeBranch!), isTrue);

    // Retry Cancel succeeds.
    f.harness.killer.failure = null;
    f.harness.killer.onKill = (_, _) => f.runner.complete();

    final retry = await f.service.cancelRun(started.id);
    expect(retry, isA<Success<Run>>());
    expect(retry.valueOrNull!.status, RunStatus.cancelled);
    await f.service.waitForActiveExecutions();

    final cancellingEvents = f.harness.events.events
        .where((e) => e.type == RunEventType.runCancelling)
        .toList();
    expect(cancellingEvents, hasLength(2));
    expect(cancellingEvents.last.payload['from'], 'cancellationUncertain');
    expect(cancellingEvents.last.payload['retry'], isTrue);
    expect(
      f.harness.events.events.map((e) => e.type),
      contains(RunEventType.runCancelled),
    );
    expect(await _branchExists(repoDir.path, started.worktreeBranch!), isFalse);
    expect(Directory(started.worktreePath!).existsSync(), isFalse);
  });

  test(
    'grace timeout when git does not exit yields cancellationUncertain',
    () async {
      final f = buildFixture(
        cancelGracePeriod: const Duration(milliseconds: 50),
      );

      final started = (await f.service.startRun(startReq())).valueOrNull!;
      await f.runner.entered.future;

      final cancelled = await f.service.cancelRun(started.id);
      expect(cancelled, isA<Success<Run>>());
      expect(cancelled.valueOrNull!.status, RunStatus.cancellationUncertain);

      // Let background settle on tearDown.
      f.runner.complete();
      await f.service.waitForActiveExecutions();
    },
  );

  test('cancel before git spawns skips complete and cleans up', () async {
    final f = buildFixture();
    f.harness.killer.onKill = (_, _) => f.runner.complete();

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    final cancelled = await f.service.cancelRun(started.id);
    await f.service.waitForActiveExecutions();

    expect(cancelled, isA<Success<Run>>());
    expect(cancelled.valueOrNull!.status, RunStatus.cancelled);
    expect(f.runner.calls, 0);
    expect(await _branchExists(repoDir.path, started.worktreeBranch!), isFalse);
  });

  test('race: git exits 0 just before cancel in same microtask turn', () async {
    final f = buildFixture();

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    await f.runner.entered.future;

    // Complete git with exit 0 and immediately issue cancel in the same turn.
    f.runner.complete(const ProcessExecutionResult(exitCode: 0));
    final cancelled = await f.service.cancelRun(started.id);
    await f.service.waitForActiveExecutions();

    expect(cancelled, isA<Success<Run>>());
    expect(cancelled.valueOrNull!.status, RunStatus.cancelled);
    expect(f.harness.script.runsOf('n1'), 0);
    expect(
      f.harness.events.events.map((e) => e.type),
      isNot(contains(RunEventType.runStarted)),
    );
  });

  test('race: cancel during pending updateStatus(running) hands off to engine '
      'with no ConflictFailure and no node execution', () async {
    final innerRuns = InMemoryRunRepository();
    final hookedRuns = _HookedRunRepository(
      innerRuns,
      holdStatus: RunStatus.running,
    );
    final f = buildFixture(overrideRuns: hookedRuns);

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    await f.runner.entered.future;
    f.runner.complete(const ProcessExecutionResult(exitCode: 0));
    await hookedRuns.statusEntered.future;

    final cancelFuture = f.service.cancelRun(started.id);
    hookedRuns.releaseStatus.complete();
    final cancelResult = await cancelFuture;
    await f.service.waitForActiveExecutions();

    expect(cancelResult, isA<Success<Run>>());
    expect(cancelResult.valueOrNull!.status, RunStatus.cancelled);
    expect(f.harness.script.runsOf('n1'), 0);
  });

  test(
    'cancel repeats killTree when git is tracked only after the first kill',
    () async {
      final f = buildFixture(
        cancelGracePeriod: const Duration(milliseconds: 500),
      );
      addTearDown(f.runner.complete);
      var killCount = 0;
      f.harness.killer.onKill = (_, _) {
        killCount++;
        if (killCount >= 2) {
          f.runner.complete();
        }
      };

      final started = (await f.service.startRun(startReq())).valueOrNull!;
      await f.runner.entered.future;

      final cancelled = await f.service.cancelRun(started.id);
      expect(killCount, greaterThanOrEqualTo(2));
      expect(cancelled, isA<Success<Run>>());
      expect(cancelled.valueOrNull!.status, RunStatus.cancelled);

      await f.service.waitForActiveExecutions();
      expect(
        await _branchExists(repoDir.path, started.worktreeBranch!),
        isFalse,
      );
      expect(Directory(started.worktreePath!).existsSync(), isFalse);
    },
  );

  test(
    'race: cancel during failed-preparation cleanup returns ConflictFailure',
    () async {
      final innerRuns = InMemoryRunRepository();
      final hookedRuns = _HookedRunRepository(
        innerRuns,
        holdStatus: RunStatus.failed,
      );
      final f = buildFixture(overrideRuns: hookedRuns);

      final started = (await f.service.startRun(startReq())).valueOrNull!;
      await f.runner.entered.future;
      f.runner.complete(
        const ProcessExecutionResult(exitCode: 128, stderr: 'fatal: hook'),
      );
      await hookedRuns.statusEntered.future;

      final cancelFuture = f.service.cancelRun(started.id);
      hookedRuns.releaseStatus.complete();
      final cancelResult = await cancelFuture;
      await f.service.waitForActiveExecutions();

      expect(cancelResult, isA<FailureResult<Run>>());
      final failure = (cancelResult as FailureResult<Run>).failure;
      expect(failure, isA<ConflictFailure>());
      expect(failure.message, contains('finished as failed'));

      final stored = (await innerRuns.getById(started.id)).valueOrNull!;
      expect(stored.status, RunStatus.failed);
      expect(
        await _branchExists(repoDir.path, started.worktreeBranch!),
        isFalse,
      );
      expect(Directory(started.worktreePath!).existsSync(), isFalse);
    },
  );

  test('updateStatus(running) failure during hand-off fails run, discards '
      'worktree and unblocks waiting cancel', () async {
    final innerRuns = InMemoryRunRepository();
    final hookedRuns = _HookedRunRepository(
      innerRuns,
      holdStatus: RunStatus.running,
      failStatusWith: const PersistenceFailure('db down'),
    );
    final f = buildFixture(overrideRuns: hookedRuns);

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    await f.runner.entered.future;
    f.runner.complete(const ProcessExecutionResult(exitCode: 0));
    await hookedRuns.statusEntered.future;

    final cancelFuture = f.service.cancelRun(started.id);
    hookedRuns.releaseStatus.complete();
    final cancelResult = await cancelFuture;
    await f.service.waitForActiveExecutions();

    expect(cancelResult, isA<FailureResult<Run>>());
    expect(
      (cancelResult as FailureResult<Run>).failure,
      isA<ConflictFailure>(),
    );

    final stored = (await innerRuns.getById(started.id)).valueOrNull!;
    expect(stored.status, RunStatus.failed);
    expect(stored.errorMessage, contains('db down'));
    expect(f.harness.script.runsOf('n1'), 0);
    expect(await _branchExists(repoDir.path, started.worktreeBranch!), isFalse);
    expect(Directory(started.worktreePath!).existsSync(), isFalse);
  });

  test('concurrent duplicate cancels return the same cancelled run', () async {
    final f = buildFixture();
    f.harness.killer.onKill = (_, _) => f.runner.complete();

    final started = (await f.service.startRun(startReq())).valueOrNull!;
    await f.runner.entered.future;

    final results = await Future.wait([
      f.service.cancelRun(started.id),
      f.service.cancelRun(started.id),
    ]);
    await f.service.waitForActiveExecutions();

    expect(results[0], isA<Success<Run>>());
    expect(results[1], isA<Success<Run>>());
    expect(results[0].valueOrNull!.status, RunStatus.cancelled);
    expect(results[1].valueOrNull!.status, RunStatus.cancelled);
  });
}
