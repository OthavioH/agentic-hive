import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 23 to 24 and backfills paused durations from '
      'run events', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);

    final fresh = AppDatabase.open(dbFile);
    final workflow = Workflow(
      id: 'wf-1',
      name: 'Flow',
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
    await fresh
        .into(fresh.workspaces)
        .insert(
          WorkspacesCompanion.insert(
            id: 'ws-1',
            name: 'Workspace',
            rootPath: dir.path,
            isGit: false,
            createdAt: '2026-11-29T00:00:00.000Z',
            updatedAt: '2026-11-29T00:00:00.000Z',
          ),
        );

    final t0 = DateTime.utc(2026, 11, 29, 12);
    DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

    final repo = DriftRunRepository(fresh);
    Future<void> insertRun(
      String id,
      RunStatus status, {
      DateTime? finishedAt,
    }) async {
      final result = await repo.create(
        Run(
          id: id,
          workflowId: 'wf-1',
          workflowName: 'Flow',
          workflowDefinition: workflow,
          workspaceRoot: dir.path,
          workspaceId: 'ws-1',
          status: status,
          startedAt: t0,
          finishedAt: finishedAt,
        ),
      );
      expect(result.isSuccess, isTrue);
    }

    var eventCounter = 0;
    Future<void> insertEvent(
      String runId,
      int sequence,
      String type,
      DateTime createdAt,
    ) async {
      eventCounter++;
      await fresh
          .into(fresh.runEvents)
          .insert(
            RunEventsCompanion.insert(
              id: 'ev-$eventCounter',
              runId: runId,
              sequence: sequence,
              type: type,
              payloadJson: '{}',
              createdAt: createdAt.toUtc().toIso8601String(),
            ),
          );
    }

    // 1. Single pause -> resume -> succeeded
    await insertRun('run-single', RunStatus.succeeded, finishedAt: at(100));
    await insertEvent('run-single', 1, 'run.paused', at(10));
    await insertEvent('run-single', 2, 'run.resumed', at(35));

    // 2. Several pauses + interrupted -> resumed
    await insertRun('run-multi', RunStatus.succeeded, finishedAt: at(200));
    await insertEvent('run-multi', 1, 'run.paused', at(10));
    await insertEvent('run-multi', 2, 'run.paused', at(20)); // repeated
    await insertEvent('run-multi', 3, 'run.resumed', at(40)); // +30s
    await insertEvent('run-multi', 4, 'run.interrupted', at(60));
    await insertEvent('run-multi', 5, 'run.resumed', at(75)); // +15s => 45s

    // 3. Trailing pause closed at finished_at (cancelled without resumed)
    await insertRun('run-trailing', RunStatus.cancelled, finishedAt: at(90));
    await insertEvent('run-trailing', 1, 'run.paused', at(50));

    // 4. Currently paused -> keeps pausedSince
    await insertRun('run-paused', RunStatus.paused);
    await insertEvent('run-paused', 1, 'run.paused', at(15));
    await insertEvent('run-paused', 2, 'run.resumed', at(25)); // +10s
    await insertEvent('run-paused', 3, 'run.paused', at(40));

    // 5. Currently interrupted -> keeps pausedSince
    await insertRun('run-interrupted', RunStatus.interrupted);
    await insertEvent('run-interrupted', 1, 'run.interrupted', at(30));

    // 6. No events -> 0 / null
    await insertRun('run-none', RunStatus.succeeded, finishedAt: at(50));

    // Simulate v23 database before closing.
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN paused_duration_ms',
    );
    await fresh.customStatement('ALTER TABLE runs DROP COLUMN paused_since');
    await fresh.customStatement(
      'ALTER TABLE chats DROP COLUMN context_usage_json',
    );
    await dropMessageQueue(fresh);
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 23');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final migratedRepo = DriftRunRepository(reopened);

    final rSingle = (await migratedRepo.getById('run-single')).valueOrNull!;
    expect(rSingle.pausedDurationMs, 25000);
    expect(rSingle.pausedSince, isNull);

    final rMulti = (await migratedRepo.getById('run-multi')).valueOrNull!;
    expect(rMulti.pausedDurationMs, 45000);
    expect(rMulti.pausedSince, isNull);

    final rTrailing = (await migratedRepo.getById('run-trailing')).valueOrNull!;
    expect(rTrailing.pausedDurationMs, 40000);
    expect(rTrailing.pausedSince, isNull);

    final rPaused = (await migratedRepo.getById('run-paused')).valueOrNull!;
    expect(rPaused.pausedDurationMs, 10000);
    expect(rPaused.pausedSince, at(40));

    final rInterrupted = (await migratedRepo.getById('run-interrupted'))
        .valueOrNull!;
    expect(rInterrupted.pausedDurationMs, 0);
    expect(rInterrupted.pausedSince, at(30));

    final rNone = (await migratedRepo.getById('run-none')).valueOrNull!;
    expect(rNone.pausedDurationMs, 0);
    expect(rNone.pausedSince, isNull);

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
