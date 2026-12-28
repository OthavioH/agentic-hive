import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 13 to 14 adding worktree reservation columns '
      'and persisting WorktreeReservation on create', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);

    final fresh = AppDatabase.open(dbFile);
    final repo = DriftRunRepository(fresh);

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
            isGit: true,
            createdAt: '2026-11-28T00:00:00.000Z',
            updatedAt: '2026-11-28T00:00:00.000Z',
          ),
        );

    final created = await repo.create(
      Run(
        id: 'run-v13',
        workflowId: 'wf-1',
        workflowName: 'Flow',
        workflowDefinition: workflow,
        workspaceRoot: dir.path,
        workspaceId: 'ws-1',
        status: RunStatus.succeeded,
        startedAt: DateTime.utc(2026, 11, 28),
      ),
    );
    expect(created.isSuccess, isTrue);

    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN worktree_branch_created',
    );
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN worktree_base_commit',
    );
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN full_permissions',
    );
    await fresh.customStatement(
      'ALTER TABLE pauses DROP COLUMN permission_request_json',
    );
    await fresh.customStatement(
      'ALTER TABLE pauses DROP COLUMN questions_json',
    );
    await fresh.customStatement('ALTER TABLE pauses DROP COLUMN answers_json');
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN remove_worktree_on_finish',
    );
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN worktree_temporary',
    );
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN worktree_cleanup',
    );
    await fresh.customStatement('DROP TABLE IF EXISTS chat_pending_questions');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_attachments');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_queued_messages');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_turns');
    await fresh.customStatement('DROP TABLE IF EXISTS chats');
    await fresh.customStatement(
      'ALTER TABLE runs DROP COLUMN paused_duration_ms',
    );
    await fresh.customStatement('ALTER TABLE runs DROP COLUMN paused_since');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await fresh.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS subagents');
    await fresh.customStatement('PRAGMA user_version = 13');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final reopenedRepo = DriftRunRepository(reopened);

    final loaded = await reopenedRepo.getById('run-v13');
    expect(loaded.isSuccess, isTrue);
    expect(loaded.valueOrNull!.workflowName, 'Flow');

    final migratedRow = await (reopened.select(
      reopened.runs,
    )..where((r) => r.id.equals('run-v13'))).getSingle();
    expect(migratedRow.worktreeBranchCreated, isNull);
    expect(migratedRow.worktreeBaseCommit, isNull);

    final withReservation = await reopenedRepo.create(
      Run(
        id: 'run-v14',
        workflowId: 'wf-1',
        workflowName: 'Flow',
        workflowDefinition: workflow,
        workspaceRoot: dir.path,
        workspaceId: 'ws-1',
        status: RunStatus.preparing,
        startedAt: DateTime.utc(2026, 11, 28, 1),
        isolationMode: WorkspaceIsolationMode.worktree,
        worktreePath: '/tmp/wt/run-v14',
        worktreeBranch: 'hive/run-v14',
      ),
      reservation: const WorktreeReservation(
        createdBranch: true,
        baseCommit: '0123456789abcdef0123456789abcdef01234567',
      ),
    );
    expect(withReservation.isSuccess, isTrue);

    final reservedRow = await (reopened.select(
      reopened.runs,
    )..where((r) => r.id.equals('run-v14'))).getSingle();
    expect(reservedRow.worktreeBranchCreated, isTrue);
    expect(
      reservedRow.worktreeBaseCommit,
      '0123456789abcdef0123456789abcdef01234567',
    );

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
