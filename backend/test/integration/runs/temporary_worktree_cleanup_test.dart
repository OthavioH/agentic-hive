@Timeout(Duration(seconds: 90))
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/temporary_worktree_cleanup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../unit/engine/support/engine_harness.dart';
import '../../unit/engine/support/fake_ports.dart';

final class _FakeActiveRunLookup implements ActiveRunLookup {
  Set<String> folders = {};
  List<({String path, String? branch})> preparing = [];

  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      Success(folders);

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => Success(preparing);
}

final class _FakeWorkspaceRepository implements WorkspaceRepository {
  new(this.workspace);

  final Workspace workspace;

  @override
  Future<Result<Workspace>> getById(String id) async => Success(workspace);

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
  late _FakeActiveRunLookup activeLookup;
  late WorktreeService worktreeService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tmp_wt_cleanup_');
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
    activeLookup = _FakeActiveRunLookup();
    worktreeService = WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: activeLookup,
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

  EngineHarness createHarness() => EngineHarness(
    worktreeCleanup: (h) => TemporaryWorktreeCleanup(
      runs: h.runs,
      events: h.events,
      workspaces: _FakeWorkspaceRepository(workspace),
      worktrees: worktreeService,
      activeRuns: activeLookup,
      generateId: h.nextId,
      now: h.tick,
    ),
  );

  List<RunEvent> eventsFor(EngineHarness h, String runId) =>
      h.events.events.where((e) => e.runId == runId).toList();

  Future<({Run run, Worktree wt})> seedRun(
    EngineHarness h, {
    required String runId,
    bool removeWorktreeOnFinish = true,
    bool worktreeTemporary = true,
    String? parentRunId,
    RunStatus status = RunStatus.running,
    DateTime? finishedAt,
  }) async {
    final wt = (await worktreeService.create(
      workspace,
      CreateWorktreeRequest(name: runId, branch: 'hive/$runId'),
    )).valueOrNull!;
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
      parentRunId: parentRunId,
      removeWorktreeOnFinish: removeWorktreeOnFinish,
      worktreeTemporary: worktreeTemporary,
    );
    await h.runs.create(run);
    return (run: run, wt: wt);
  }

  test('succeeded run removes worktree, keeps branch, and appends event after '
      'run.succeeded', () async {
    final h = createHarness();
    final seeded = await seedRun(h, runId: 'run-ok');

    final res = await h.engine.start('run-ok');
    expect(res.isSuccess, isTrue);
    expect(res.valueOrNull!.status, RunStatus.succeeded);

    final stored = (await h.runs.getById('run-ok')).valueOrNull!;
    expect(stored.status, RunStatus.succeeded);
    expect(stored.finishedAt, res.valueOrNull!.finishedAt);
    expect(stored.worktreeCleanup, WorktreeCleanupState.removed);
    expect(Directory(seeded.wt.path).existsSync(), isFalse);
    expect(await _branchExists(repoDir.path, seeded.wt.branch!), isTrue);

    final events = eventsFor(h, 'run-ok');
    final types = [for (final e in events) e.type];
    expect(
      types.indexOf(RunEventType.worktreeRemoved),
      greaterThan(types.indexOf(RunEventType.runSucceeded)),
    );
    final removedEvent = events.firstWhere(
      (e) => e.type == RunEventType.worktreeRemoved,
    );
    expect(removedEvent.payload, {
      'worktreePath': seeded.wt.path,
      'worktreeBranch': seeded.wt.branch,
    });
  });

  test(
    'cancelled run without children removes worktree and keeps branch',
    () async {
      final h = createHarness();
      final started = Completer<void>();
      final gate = Completer<void>();
      h.script.on('n1', [
        (_) async {
          started.complete();
          await gate.future;
          return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
        },
      ]);
      final seeded = await seedRun(h, runId: 'run-cancel');

      final execFuture = h.engine.start('run-cancel');
      await started.future;
      final cancelFuture = h.engine.cancel('run-cancel');
      gate.complete();
      final cancelRes = await cancelFuture;
      expect(cancelRes.valueOrNull!.status, RunStatus.cancelled);
      await execFuture;

      final stored = (await h.runs.getById('run-cancel')).valueOrNull!;
      expect(stored.status, RunStatus.cancelled);
      expect(stored.worktreeCleanup, WorktreeCleanupState.removed);
      expect(Directory(seeded.wt.path).existsSync(), isFalse);
      expect(await _branchExists(repoDir.path, seeded.wt.branch!), isTrue);
    },
  );

  test('failed run keeps worktree with no events and state none', () async {
    final h = createHarness();
    h.script.on('n1', [infraFailure('boom')]);
    final seeded = await seedRun(h, runId: 'run-fail');

    final res = await h.engine.start('run-fail');
    expect(res.valueOrNull!.status, RunStatus.failed);

    final stored = (await h.runs.getById('run-fail')).valueOrNull!;
    expect(stored.status, RunStatus.failed);
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
    expect(
      eventsFor(h, 'run-fail').where(
        (e) =>
            e.type == RunEventType.worktreeRemoved ||
            e.type == RunEventType.worktreeRemovalSkipped,
      ),
      isEmpty,
    );
  });

  test('cancellationUncertain run keeps worktree with state none', () async {
    final h = createHarness();
    final started = Completer<void>();
    final gate = Completer<void>();
    h.script.on('n1', [
      (_) async {
        started.complete();
        await gate.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);
    h.killer.failure = const NodeExecutionFailure('cannot kill');
    final seeded = await seedRun(h, runId: 'run-uncertain');

    final execFuture = h.engine.start('run-uncertain');
    await started.future;
    final cancelRes = await h.engine.cancel('run-uncertain');
    expect(cancelRes.valueOrNull!.status, RunStatus.cancellationUncertain);
    gate.complete();
    await execFuture;

    final stored = (await h.runs.getById('run-uncertain')).valueOrNull!;
    expect(stored.status, RunStatus.cancellationUncertain);
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
  });

  test('interrupted run keeps worktree with state none', () async {
    final h = EngineHarness();
    final seeded = await seedRun(
      h,
      runId: 'run-int',
      status: RunStatus.interrupted,
      finishedAt: DateTime.utc(2026, 1, 2),
    );
    final cleanup = TemporaryWorktreeCleanup(
      runs: h.runs,
      events: h.events,
      workspaces: _FakeWorkspaceRepository(workspace),
      worktrees: worktreeService,
      activeRuns: activeLookup,
      generateId: h.nextId,
      now: h.tick,
    );

    await cleanup.cleanUp('run-int');

    final stored = (await h.runs.getById('run-int')).valueOrNull!;
    expect(stored.status, RunStatus.interrupted);
    expect(stored.finishedAt, DateTime.utc(2026, 1, 2));
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
    expect(eventsFor(h, 'run-int'), isEmpty);
  });

  test('decision false keeps worktree with state none', () async {
    final h = createHarness();
    final seeded = await seedRun(
      h,
      runId: 'run-keep',
      removeWorktreeOnFinish: false,
    );

    final res = await h.engine.start('run-keep');
    expect(res.valueOrNull!.status, RunStatus.succeeded);
    final stored = (await h.runs.getById('run-keep')).valueOrNull!;
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
  });

  test('child run keeps worktree with state none', () async {
    final h = createHarness();
    final seeded = await seedRun(
      h,
      runId: 'run-child',
      parentRunId: 'parent-1',
    );

    final res = await h.engine.start('run-child');
    expect(res.valueOrNull!.status, RunStatus.succeeded);
    final stored = (await h.runs.getById('run-child')).valueOrNull!;
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
  });

  test('cancelled root run with a child keeps worktree', () async {
    final h = createHarness();
    final started = Completer<void>();
    final gate = Completer<void>();
    h.script.on('n1', [
      (_) async {
        started.complete();
        await gate.future;
        return const Success(NodeOutcome(outputLabel: NodeOutput.onSuccess));
      },
    ]);
    final seeded = await seedRun(h, runId: 'run-parent');
    await h.runs.create(
      Run(
        id: 'child-1',
        workflowId: 'wf-1',
        workflowName: 'Child',
        workflowDefinition: buildWorkflow(nodeIds: ['n1'], edges: const []),
        workspaceRoot: repoDir.path,
        workspaceId: workspace.id,
        status: RunStatus.succeeded,
        startedAt: DateTime.utc(2026),
        parentRunId: 'run-parent',
      ),
    );

    final execFuture = h.engine.start('run-parent');
    await started.future;
    final cancelFuture = h.engine.cancel('run-parent');
    gate.complete();
    await cancelFuture;
    await execFuture;

    final stored = (await h.runs.getById('run-parent')).valueOrNull!;
    expect(stored.status, RunStatus.cancelled);
    expect(stored.worktreeCleanup, WorktreeCleanupState.none);
    expect(Directory(seeded.wt.path).existsSync(), isTrue);
  });

  group('skip guards', () {
    void expectSkipped(
      EngineHarness h,
      String runId,
      Worktree wt,
      WorktreeRemovalSkipReason reason, {
      bool expectError = false,
      bool folderExists = true,
    }) {
      expect(Directory(wt.path).existsSync(), folderExists);
      final skipped = eventsFor(
        h,
        runId,
      ).where((e) => e.type == RunEventType.worktreeRemovalSkipped).toList();
      expect(skipped, hasLength(1));
      final payload = skipped.single.payload;
      expect(payload['worktreePath'], wt.path);
      expect(payload['worktreeBranch'], wt.branch);
      expect(payload['reason'], reason.name);
      if (expectError) {
        expect(
          payload['error'],
          isA<String>().having((s) => s, 'non-empty', isNotEmpty),
        );
      }
    }

    test('untracked file skips with uncommittedChanges', () async {
      final h = createHarness();
      final seeded = await seedRun(h, runId: 'run-untracked');
      File(p.join(seeded.wt.path, 'new.txt')).writeAsStringSync('dirty');

      await h.engine.start('run-untracked');

      final stored = (await h.runs.getById('run-untracked')).valueOrNull!;
      expect(stored.status, RunStatus.succeeded);
      expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
      expectSkipped(
        h,
        'run-untracked',
        seeded.wt,
        WorktreeRemovalSkipReason.uncommittedChanges,
      );
    });

    test('modified tracked file skips with uncommittedChanges', () async {
      final h = createHarness();
      final seeded = await seedRun(h, runId: 'run-modified');
      File(p.join(seeded.wt.path, 'a.txt')).writeAsStringSync('changed\n');

      await h.engine.start('run-modified');

      final stored = (await h.runs.getById('run-modified')).valueOrNull!;
      expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
      expectSkipped(
        h,
        'run-modified',
        seeded.wt,
        WorktreeRemovalSkipReason.uncommittedChanges,
      );
    });

    test('worktreeTemporary false skips with reusedByAnotherRun even when '
        'dirty', () async {
      final h = createHarness();
      final seeded = await seedRun(
        h,
        runId: 'run-reused',
        worktreeTemporary: false,
      );
      File(p.join(seeded.wt.path, 'new.txt')).writeAsStringSync('dirty');

      await h.engine.start('run-reused');

      final stored = (await h.runs.getById('run-reused')).valueOrNull!;
      expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
      expectSkipped(
        h,
        'run-reused',
        seeded.wt,
        WorktreeRemovalSkipReason.reusedByAnotherRun,
      );
    });

    test('active run in folder skips with runActive', () async {
      final h = createHarness();
      final seeded = await seedRun(h, runId: 'run-active');
      activeLookup.folders = {seeded.wt.path};

      await h.engine.start('run-active');

      final stored = (await h.runs.getById('run-active')).valueOrNull!;
      expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
      expectSkipped(
        h,
        'run-active',
        seeded.wt,
        WorktreeRemovalSkipReason.runActive,
      );
    });

    test('locked worktree skips with removalFailed and error', () async {
      final h = createHarness();
      final seeded = await seedRun(h, runId: 'run-locked');
      await _git(repoDir.path, ['worktree', 'lock', seeded.wt.path]);

      final res = await h.engine.start('run-locked');
      expect(res.valueOrNull!.status, RunStatus.succeeded);

      final stored = (await h.runs.getById('run-locked')).valueOrNull!;
      expect(stored.status, RunStatus.succeeded);
      expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
      expectSkipped(
        h,
        'run-locked',
        seeded.wt,
        WorktreeRemovalSkipReason.removalFailed,
        expectError: true,
      );

      await _git(repoDir.path, ['worktree', 'unlock', seeded.wt.path]);
    });

    test(
      'missing worktree folder skips with removalFailed without crashing',
      () async {
        final h = createHarness();
        final seeded = await seedRun(h, runId: 'run-gone');
        await Directory(seeded.wt.path).delete(recursive: true);

        final res = await h.engine.start('run-gone');
        expect(res.valueOrNull!.status, RunStatus.succeeded);

        final stored = (await h.runs.getById('run-gone')).valueOrNull!;
        expect(stored.status, RunStatus.succeeded);
        expect(stored.worktreeCleanup, WorktreeCleanupState.skipped);
        expectSkipped(
          h,
          'run-gone',
          seeded.wt,
          WorktreeRemovalSkipReason.removalFailed,
          expectError: true,
          folderExists: false,
        );
      },
    );
  });
}
