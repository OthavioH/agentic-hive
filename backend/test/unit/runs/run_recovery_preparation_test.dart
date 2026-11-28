import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_recovery_service.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../engine/support/engine_harness.dart';
import '../engine/support/fake_ports.dart';
import '../engine/support/in_memory_repositories.dart';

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
  });
}
