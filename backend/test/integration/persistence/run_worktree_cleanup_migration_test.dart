import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 17 to 18 adding worktree cleanup columns with '
      'default false / false / none', () async {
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
    Run run(
      String id, {
      bool removeWorktreeOnFinish = false,
      bool worktreeTemporary = false,
      WorktreeCleanupState worktreeCleanup = WorktreeCleanupState.none,
    }) => Run(
      id: id,
      workflowId: 'wf-1',
      workflowName: 'Flow',
      workflowDefinition: workflow,
      workspaceRoot: dir.path,
      workspaceId: 'ws-1',
      status: RunStatus.succeeded,
      startedAt: DateTime.utc(2026, 11, 29),
      parentRunId: 'parent',
      parentNodeId: 'fan',
      removeWorktreeOnFinish: removeWorktreeOnFinish,
      worktreeTemporary: worktreeTemporary,
      worktreeCleanup: worktreeCleanup,
    );
    final created = await DriftRunRepository(fresh).create(
      run(
        'run-v17',
        removeWorktreeOnFinish: true,
        worktreeTemporary: true,
        worktreeCleanup: WorktreeCleanupState.removed,
      ),
    );
    expect(created.isSuccess, isTrue);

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
    await fresh.customStatement('PRAGMA user_version = 17');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftRunRepository(reopened);

    final migrated = (await repo.getById('run-v17')).valueOrNull!;
    expect(migrated.removeWorktreeOnFinish, isFalse);
    expect(migrated.worktreeTemporary, isFalse);
    expect(migrated.worktreeCleanup, WorktreeCleanupState.none);

    await repo.create(
      run(
        'run-v18',
        removeWorktreeOnFinish: true,
        worktreeTemporary: true,
        worktreeCleanup: WorktreeCleanupState.removed,
      ),
    );
    final v18 = (await repo.getById('run-v18')).valueOrNull!;
    expect(v18.removeWorktreeOnFinish, isTrue);
    expect(v18.worktreeTemporary, isTrue);
    expect(v18.worktreeCleanup, WorktreeCleanupState.removed);

    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
