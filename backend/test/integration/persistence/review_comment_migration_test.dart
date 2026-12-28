import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test('migrates schemaVersion 28 to 29 adding review comments without '
      'touching queued messages', () async {
    final file = databaseFileIn(createTestDir());
    final fresh = AppDatabase(NativeDatabase(file));
    await fresh.customStatement('DROP TABLE chat_review_comments');
    await fresh.customStatement(
      'ALTER TABLE chat_queued_messages DROP COLUMN review_comments_json',
    );
    await fresh.customStatement('PRAGMA user_version = 28');
    await fresh.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await db.select(db.chatReviewComments).get(), isEmpty);
    expect(await db.select(db.chatQueuedMessages).get(), isEmpty);
    expect(await readUserVersion(file), 29);
  });
}
