import 'package:agentic_hive_backend/src/data/pauses/drift_pause_repository.dart';
import 'package:agentic_hive_backend/src/data/runs/drift_run_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 16 to 17 moving legacy askHuman rows to '
      'questions_json and answers_json', () async {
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

    await fresh.customStatement(
      'ALTER TABLE pauses DROP COLUMN questions_json',
    );
    await fresh.customStatement('ALTER TABLE pauses DROP COLUMN answers_json');

    const insertSql =
        'INSERT INTO pauses (id, run_id, node_id, kind, status, '
        'workflow_name, node_label, question, options_json, answer, '
        'created_at) VALUES ';
    await fresh.customStatement(
      "$insertSql ('p-ask-pending', 'r1', 'n1', 'askHuman', 'pending', "
      '\'Flow\', \'Agent\', \'Q?\', \'["A","B"]\', NULL, '
      "'2026-12-01T00:00:00.000Z')",
    );
    await fresh.customStatement(
      "$insertSql ('p-ask-answered', 'r1', 'n1', 'askHuman', 'answered', "
      "'Flow', 'Agent', 'Q2?', '[]', 'yes', '2026-12-01T00:01:00.000Z')",
    );
    await fresh.customStatement(
      "$insertSql ('p-perm', 'r1', 'n1', 'permissionRequest', 'answered', "
      "'Flow', 'Agent', NULL, '[]', 'allow-once', "
      "'2026-12-01T00:02:00.000Z')",
    );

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
    await fresh.customStatement('PRAGMA user_version = 16');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    final repo = DriftPauseRepository(reopened);

    final pending = (await repo.getById('p-ask-pending')).valueOrNull!;
    expect(pending.questions, const [
      Question(question: 'Q?', suggestions: ['A', 'B']),
    ]);
    expect(pending.answers, isNull);

    final answered = (await repo.getById('p-ask-answered')).valueOrNull!;
    expect(answered.questions, const [Question(question: 'Q2?')]);
    expect(answered.answers, const ['yes']);

    final perm = (await repo.getById('p-perm')).valueOrNull!;
    expect(perm.questions, isEmpty);
    expect(perm.answer, 'allow-once');

    await repo.close();
    await reopened.close();
    expect(await readUserVersion(dbFile), 29);
  });
}
