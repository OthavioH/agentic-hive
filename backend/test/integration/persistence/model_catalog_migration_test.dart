import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  test(
    'migrates schemaVersion 22 to 23 creating model_catalogs table',
    () async {
      final dir = createTestDir();
      final dbFile = databaseFileIn(dir);

      final fresh = AppDatabase.open(dbFile);
      // Ensure schema is created, then downgrade to v22 by dropping the v23
      // table.
      await fresh.select(fresh.settings).get();
      await fresh.customStatement('DROP TABLE IF EXISTS model_catalogs');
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
      await fresh.customStatement('PRAGMA user_version = 22');
      await fresh.close();

      final reopened = AppDatabase.open(dbFile);
      final tables = await reopened
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type='table' "
            "AND name='model_catalogs'",
          )
          .get();
      expect(tables.map((r) => r.read<String>('name')), ['model_catalogs']);

      final repo = DriftModelCatalogRepository(reopened);
      final saved = SavedModelCatalog(
        catalog: const ModelCatalog(
          nodeType: 'harness.codex',
          models: [CatalogModel(id: 'm1', label: 'M1')],
        ),
        source: ModelCatalogSource.acp,
        listedAt: DateTime.utc(2026, 12, 9, 10),
        fingerprint: null,
      );
      expect(await repo.save(saved), isA<Success<void>>());

      final found = await repo.find('harness.codex');
      expect(found, isA<Success<SavedModelCatalog?>>());
      final value = (found as Success<SavedModelCatalog?>).value!;
      expect(value.catalog, saved.catalog);
      expect(value.source, ModelCatalogSource.acp);
      expect(value.listedAt, saved.listedAt);
      expect(value.fingerprint, isNull);

      await reopened.close();
      expect(await readUserVersion(dbFile), 29);
    },
  );
}
