import 'package:agentic_hive_backend/src/data/pauses/drift_pause_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 15 to 16 adding '
      'pauses.permission_request_json, null for existing pauses', () async {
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
          type: NodeTypeId.antigravity,
          label: 'Agent',
          position: WorkflowPosition(x: 0, y: 0),
        ),
      ],
    );
    await DriftRunRepository(fresh).create(
      Run(
        id: 'r1',
        workflowId: 'wf-1',
        workflowName: 'Flow',
        workflowDefinition: workflow,
        workspaceRoot: dir.path,
        status: RunStatus.paused,
        startedAt: DateTime.utc(2026, 12),
      ),
    );
    Pause pause(String id, {PermissionRequest? request}) => Pause(
      id: id,
      runId: 'r1',
      nodeId: 'n1',
      kind: request == null ? PauseKind.askHuman : PauseKind.permissionRequest,
      status: PauseStatus.pending,
      workflowName: 'Flow',
      nodeLabel: 'Agent',
      permissionRequest: request,
      createdAt: DateTime.utc(2026, 12),
    );
    final seeded = DriftPauseRepository(fresh);
    expect((await seeded.create(pause('p-old'))).isSuccess, isTrue);
    await seeded.close();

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
    await fresh.customStatement('PRAGMA user_version = 15');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftPauseRepository(reopened);

    expect(
      (await repo.getById('p-old')).valueOrNull!.permissionRequest,
      isNull,
    );
    const request = PermissionRequest(
      harness: HarnessId.antigravity,
      toolTitle: 'Edit a.txt',
      toolKind: 'edit',
    );
    await repo.create(pause('p-new', request: request));
    expect(
      (await repo.getById('p-new')).valueOrNull!.permissionRequest,
      request,
    );

    await repo.close();
    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
