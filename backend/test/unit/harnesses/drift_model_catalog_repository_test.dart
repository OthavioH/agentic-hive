import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/drift_model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  late DriftModelCatalogRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftModelCatalogRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('find returns null when nodeType is missing', () async {
    final result = await repo.find('harness.codex');
    expect(result, isA<Success<SavedModelCatalog?>>());
    expect((result as Success<SavedModelCatalog?>).value, isNull);
  });

  test(
    'save and find round-trips catalog with and without fingerprint',
    () async {
      final withFp = SavedModelCatalog(
        catalog: const ModelCatalog(
          nodeType: 'harness.codex',
          defaultModelId: 'm1',
          models: [
            CatalogModel(
              id: 'm1',
              label: 'M1',
              levels: [EffortLevel(id: 'high', label: 'High')],
              levelsKnown: false,
            ),
          ],
        ),
        source: ModelCatalogSource.acp,
        listedAt: DateTime.utc(2026, 12, 9, 10, 30),
        fingerprint: ExecutableFingerprint(
          path: '/usr/bin/codex-acp',
          modifiedAt: DateTime.utc(2026, 12, 1, 8, 15, 30, 123),
          size: 4096,
        ),
      );

      expect(await repo.save(withFp), isA<Success<void>>());
      final found = (await repo.find(
        'harness.codex',
      ) as Success<SavedModelCatalog?>).value!;
      expect(found.catalog, withFp.catalog);
      expect(found.source, ModelCatalogSource.acp);
      expect(found.listedAt, withFp.listedAt);
      expect(found.fingerprint?.path, withFp.fingerprint?.path);
      expect(found.fingerprint?.modifiedAt, withFp.fingerprint?.modifiedAt);
      expect(found.fingerprint?.size, withFp.fingerprint?.size);

      final withoutFp = SavedModelCatalog(
        catalog: const ModelCatalog(
          nodeType: 'harness.claude_code',
          models: [CatalogModel(id: 'sonnet', label: 'Sonnet')],
        ),
        source: ModelCatalogSource.native,
        listedAt: DateTime.utc(2026, 12, 9, 11),
        fingerprint: null,
      );
      expect(await repo.save(withoutFp), isA<Success<void>>());
      final foundNoFp = (await repo.find(
        'harness.claude_code',
      ) as Success<SavedModelCatalog?>).value!;
      expect(foundNoFp.catalog, withoutFp.catalog);
      expect(foundNoFp.source, ModelCatalogSource.native);
      expect(foundNoFp.fingerprint, isNull);
    },
  );

  test('save twice for same nodeType overwrites previous row', () async {
    final first = SavedModelCatalog(
      catalog: const ModelCatalog(
        nodeType: 'harness.codex',
        models: [CatalogModel(id: 'm1', label: 'M1')],
      ),
      source: ModelCatalogSource.acp,
      listedAt: DateTime.utc(2026, 12, 9, 10),
      fingerprint: null,
    );
    final second = SavedModelCatalog(
      catalog: const ModelCatalog(
        nodeType: 'harness.codex',
        models: [CatalogModel(id: 'm2', label: 'M2')],
      ),
      source: ModelCatalogSource.session,
      listedAt: DateTime.utc(2026, 12, 9, 12),
      fingerprint: null,
    );

    await repo.save(first);
    await repo.save(second);

    final found = (await repo.find(
      'harness.codex',
    ) as Success<SavedModelCatalog?>).value!;
    expect(found.catalog, second.catalog);
    expect(found.source, ModelCatalogSource.session);
    expect(found.listedAt, second.listedAt);
  });

  test('corrupt JSON row is treated as absent without crashing', () async {
    await db
        .into(db.modelCatalogs)
        .insert(
          ModelCatalogsCompanion.insert(
            nodeType: 'harness.codex',
            catalogJson: '{not valid json',
            source: 'acp',
            listedAt: '2026-12-09T10:00:00.000Z',
          ),
        );

    final result = await repo.find('harness.codex');
    expect(result, isA<Success<SavedModelCatalog?>>());
    expect((result as Success<SavedModelCatalog?>).value, isNull);
  });
}
