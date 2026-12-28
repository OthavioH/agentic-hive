import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  late File dbFile;

  setUp(() {
    final dir = createTestDir();
    dbFile = databaseFileIn(dir);
  });

  test('migrates v21 to v22 creating harness_usage_snapshots', () async {
    final db = AppDatabase.open(dbFile);
    await db.customSelect('SELECT 1').get();
    await db.customStatement('DROP TABLE harness_usage_snapshots');
    await db.customStatement('ALTER TABLE runs DROP COLUMN paused_duration_ms');
    await db.customStatement('ALTER TABLE runs DROP COLUMN paused_since');
    await db.customStatement(
      'ALTER TABLE chats DROP COLUMN context_usage_json',
    );
    await dropMessageQueue(db);
    await db.customStatement('DROP TABLE IF EXISTS chat_review_comments');
    await db.customStatement('DROP TABLE IF EXISTS subagent_blocks');
    await db.customStatement('DROP TABLE IF EXISTS subagents');
    await db.customStatement('PRAGMA user_version = 21');
    await db.close();

    final migrated = AppDatabase.open(dbFile);
    addTearDown(migrated.close);
    await migrated.customSelect('SELECT 1').get();
    expect(await readUserVersion(dbFile), 29);

    final repo = DriftUsageSnapshotRepository(migrated);
    final usage = HarnessUsage(
      harnessId: HarnessId.codex,
      checkedAt: DateTime.utc(2026, 12, 9, 10),
      groups: const [],
    );
    expect(await repo.save(usage), isA<Success<void>>());
    final loaded = await repo.loadAll();
    expect(loaded, isA<Success<List<HarnessUsage>>>());
    expect((loaded as Success<List<HarnessUsage>>).value, [usage]);
  });

  test('round-trips, upserts, and deletes snapshots by harnessId', () async {
    final db = AppDatabase.open(dbFile);
    addTearDown(db.close);
    var now = DateTime.utc(2026, 12, 9, 10);
    final repo = DriftUsageSnapshotRepository(db, now: () => now);

    final codex = HarnessUsage(
      harnessId: HarnessId.codex,
      checkedAt: DateTime.utc(2026, 12, 9, 9, 55),
      groups: [
        UsageLimitGroup(
          name: 'Primary',
          windows: [
            UsageLimitWindow(
              id: '5h',
              durationMinutes: 300,
              usedFraction: 0.4,
              resetsAt: DateTime.utc(2026, 12, 9, 14),
            ),
          ],
        ),
        const UsageLimitGroup(
          windows: [
            UsageLimitWindow(
              id: 'weekly',
              durationMinutes: 10080,
              usedFraction: 0.2,
              resetText: 'Resets Monday',
            ),
          ],
        ),
      ],
    );
    final claude = HarnessUsage(
      harnessId: HarnessId.claudeCode,
      checkedAt: DateTime.utc(2026, 12, 9, 9, 58),
      groups: const [],
    );

    expect(await repo.save(codex), isA<Success<void>>());
    expect(await repo.save(claude), isA<Success<void>>());

    // Upsert codex with newer reading.
    now = now.add(const Duration(minutes: 1));
    final codexUpdated = codex.copyWith(
      checkedAt: DateTime.utc(2026, 12, 9, 10, 1),
    );
    expect(await repo.save(codexUpdated), isA<Success<void>>());

    final loaded = await repo.loadAll();
    expect(loaded, isA<Success<List<HarnessUsage>>>());
    final list = (loaded as Success<List<HarnessUsage>>).value;
    expect(list, unorderedEquals([codexUpdated, claude]));
    expect(
      list.firstWhere((u) => u.harnessId == HarnessId.codex).checkedAt.isUtc,
      isTrue,
    );

    expect(await repo.delete(HarnessId.codex), isA<Success<void>>());
    final afterDelete = await repo.loadAll();
    expect((afterDelete as Success<List<HarnessUsage>>).value, [claude]);
  });

  test('logs warning and skips corrupt rows during loadAll', () async {
    final db = AppDatabase.open(dbFile);
    addTearDown(db.close);
    final repo = DriftUsageSnapshotRepository(db);

    final valid = HarnessUsage(
      harnessId: HarnessId.codex,
      checkedAt: DateTime.utc(2026, 12, 9, 10),
      groups: const [],
    );
    await repo.save(valid);

    await db.customStatement(
      'INSERT INTO harness_usage_snapshots '
      '(harness_id, checked_at, groups_json, updated_at) '
      "VALUES ('claude_code', '2026-12-09T10:00:00.000Z', 'not json', "
      "'2026-12-09T10:00:00.000Z')",
    );
    await db.customStatement(
      'INSERT INTO harness_usage_snapshots '
      '(harness_id, checked_at, groups_json, updated_at) '
      "VALUES ('antigravity', '2026-12-09T10:00:00.000Z', '{\"a\":1}', "
      "'2026-12-09T10:00:00.000Z')",
    );
    await db.customStatement(
      'INSERT INTO harness_usage_snapshots '
      '(harness_id, checked_at, groups_json, updated_at) '
      "VALUES ('nope', '2026-12-09T10:00:00.000Z', '[]', "
      "'2026-12-09T10:00:00.000Z')",
    );

    final warnings = <LogRecord>[];
    final sub = Logger('harness_usage').onRecord.listen((record) {
      if (record.level >= Level.WARNING) warnings.add(record);
    });
    addTearDown(sub.cancel);

    final result = await repo.loadAll();
    expect(result, isA<Success<List<HarnessUsage>>>());
    expect((result as Success<List<HarnessUsage>>).value, [valid]);

    final corruptWarnings = warnings
        .where(
          (r) =>
              r.object is LogEvent &&
              (r.object! as LogEvent).name == 'harness_usage.snapshot_corrupt',
        )
        .toList();
    expect(corruptWarnings, hasLength(3));
  });
}
