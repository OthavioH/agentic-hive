import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:drift/drift.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 19 to 20 adding chat tables and indexes with '
      'working FK cascades', () async {
    final dir = createTestDir();
    final dbFile = databaseFileIn(dir);

    final fresh = AppDatabase.open(dbFile);
    await fresh
        .into(fresh.workspaces)
        .insert(
          WorkspacesCompanion.insert(
            id: 'ws-1',
            name: 'Workspace',
            rootPath: dir.path,
            isGit: false,
            createdAt: '2026-12-06T00:00:00.000Z',
            updatedAt: '2026-12-06T00:00:00.000Z',
          ),
        );

    // Downgrade to v19 by removing the v20 tables.
    await fresh.customStatement('DROP TABLE IF EXISTS chat_attachments');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_blocks');
    await fresh.customStatement('DROP TABLE IF EXISTS chat_turns');
    await fresh.customStatement('DROP TABLE IF EXISTS chats');
    await fresh.customStatement('PRAGMA user_version = 19');
    await fresh.close();

    final reopened = AppDatabase.open(dbFile);
    await reopened
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='chats'",
        )
        .get();

    final tables =
        (await reopened
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type='table' "
                  "AND name LIKE 'chat%'",
                )
                .get())
            .map((r) => r.read<String>('name'))
            .toSet();
    expect(tables, {'chats', 'chat_turns', 'chat_blocks', 'chat_attachments'});

    final indexes =
        (await reopened
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type='index' "
                  "AND name LIKE 'idx_chat%'",
                )
                .get())
            .map((r) => r.read<String>('name'))
            .toSet();
    expect(indexes, {
      'idx_chats_workspace_id',
      'idx_chats_last_used_at',
      'idx_chat_turns_chat_sequence',
      'idx_chat_blocks_chat_sequence',
      'idx_chat_attachments_chat_id',
    });

    final ws = await reopened.select(reopened.workspaces).get();
    expect(ws.map((w) => w.id), ['ws-1']);

    // Verify FK cascade from workspaces -> chats.
    await reopened
        .into(reopened.chats)
        .insert(
          ChatsCompanion.insert(
            id: 'chat-1',
            title: 'Test',
            workspaceId: const Value('ws-1'),
            targetKind: 'primary_checkout',
            targetPath: dir.path,
            harnessId: 'claude_code',
            fullPermissions: false,
            createdAt: '2026-12-06T00:00:00.000Z',
            updatedAt: '2026-12-06T00:00:00.000Z',
            lastUsedAt: '2026-12-06T00:00:00.000Z',
          ),
        );
    await (reopened.delete(
      reopened.workspaces,
    )..where((t) => t.id.equals('ws-1'))).go();
    final remainingChats = await reopened.select(reopened.chats).get();
    expect(remainingChats, isEmpty);

    await reopened.close();
    expect(await readUserVersion(dbFile), 20);
  });
}
