import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_recovery_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../engine/support/engine_harness.dart';
import '../engine/support/fake_ports.dart';
import '../engine/support/in_memory_repositories.dart';
import '../worktrees/recording_workspace_events.dart';

final class _EmptyActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success({});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}

final class _FailingPreparingRuns implements RunRepository {
  final _inner = InMemoryRunRepository();

  @override
  Future<Result<List<Run>>> listByStatus(RunStatus status) async {
    if (status == RunStatus.preparing) {
      return const FailureResult(PersistenceFailure('db read error'));
    }
    return await _inner.listByStatus(status);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('RunRecoveryService preparing recovery', () {
    late InMemoryCheckpointRepository checkpoints;
    late InMemoryRunEventRepository events;
    late FakeRunAttachmentStore attachments;
    late Workflow wf;

    setUp(() {
      checkpoints = InMemoryCheckpointRepository();
      events = InMemoryRunEventRepository();
      attachments = FakeRunAttachmentStore();
      wf = buildWorkflow(nodeIds: ['a'], edges: []);
    });

    test(
      'logs listByStatus(preparing) failure and still returns Success',
      () async {
        final runs = _FailingPreparingRuns();
        final recovery = RunRecoveryService(
          runs: runs,
          checkpoints: checkpoints,
          events: events,
          attachments: attachments,
        );

        final result = await recovery.recoverOrphanedRuns();
        expect(result, isA<Success<int>>());
        expect(result.valueOrNull, 0);
      },
    );

    test('marks preparing run as failed, appends run.failed, and sweeps '
        'attachments', () async {
      final runs = InMemoryRunRepository();
      await runs.create(
        Run(
          id: 'run-prep',
          workflowId: wf.id,
          workflowName: wf.name,
          workflowDefinition: wf,
          workspaceId: 'ws-1',
          workspaceRoot: '/nonexistent-ws',
          status: RunStatus.preparing,
          startedAt: DateTime.utc(2026),
        ),
      );
      attachments.folders.add('run-prep');

      final recovery = RunRecoveryService(
        runs: runs,
        checkpoints: checkpoints,
        events: events,
        attachments: attachments,
      );

      final result = await recovery.recoverOrphanedRuns();
      expect(result, isA<Success<int>>());
      expect(result.valueOrNull, 1);

      final updated = (await runs.getById('run-prep')).valueOrNull!;
      expect(updated.status, RunStatus.failed);
      expect(
        updated.errorMessage,
        'preparation interrupted by a backend restart',
      );
      expect(updated.finishedAt, isNotNull);

      final runEvents = events.events.where((e) => e.runId == 'run-prep');
      expect(runEvents.map((e) => e.type), contains(RunEventType.runFailed));
      expect(attachments.folders, isNot(contains('run-prep')));
    });

    test(
      'cleans up preparing worktree and emits worktrees.changed removed',
      () async {
        final worktreesDir = await Directory.systemTemp.createTemp(
          'hive_recovery_prep_',
        );
        addTearDown(() async {
          try {
            await worktreesDir.delete(recursive: true);
          } on FileSystemException {
            // Best effort cleanup of temp folders.
          }
        });
        final prepPath = p.join(worktreesDir.path, 'ws-1', 'run-prep');
        Directory(prepPath).createSync(recursive: true);

        final runs = InMemoryRunRepository();
        await runs.create(
          Run(
            id: 'run-prep',
            workflowId: wf.id,
            workflowName: wf.name,
            workflowDefinition: wf,
            workspaceId: 'ws-1',
            workspaceRoot: p.join(worktreesDir.path, 'nonexistent-ws'),
            status: RunStatus.preparing,
            startedAt: DateTime.utc(2026),
            worktreePath: prepPath,
            worktreeBranch: 'hive/run-prep',
          ),
        );

        final workspaceEvents = RecordingWorkspaceEvents();
        final worktrees = WorktreeService(
          git: const GitClient(IoProcessRunner()),
          activeRuns: _EmptyActiveRuns(),
          worktreesDir: worktreesDir.path,
          events: workspaceEvents,
        );
        final recovery = RunRecoveryService(
          runs: runs,
          checkpoints: checkpoints,
          events: events,
          worktrees: worktrees,
          attachments: attachments,
        );

        final result = await recovery.recoverOrphanedRuns();

        expect(result.valueOrNull, 1);
        expect(Directory(prepPath).existsSync(), isFalse);
        expect(workspaceEvents.worktrees, hasLength(1));
        expect(
          workspaceEvents.worktrees.single.kind,
          WorktreeChangeKind.removed,
        );
        expect(workspaceEvents.worktrees.single.workspaceId, 'ws-1');
        expect(workspaceEvents.worktrees.single.worktreeId, 'run-prep');
        expect(workspaceEvents.worktrees.single.worktree, isNull);
      },
    );
  });
}
