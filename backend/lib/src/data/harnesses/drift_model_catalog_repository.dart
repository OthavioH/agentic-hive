import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

/// Drift/SQLite implementation of [ModelCatalogRepository].
final class DriftModelCatalogRepository implements ModelCatalogRepository {
  /// Creates a repository backed by [_db].
  new(this._db);

  final AppDatabase _db;
  static final _log = Logger('model_catalog');

  @override
  Future<Result<SavedModelCatalog?>> find(String nodeType) async {
    try {
      final row = await (_db.select(
        _db.modelCatalogs,
      )..where((r) => r.nodeType.equals(nodeType))).getSingleOrNull();
      if (row == null) return const Success<SavedModelCatalog?>(null);

      final ModelCatalog catalog;
      try {
        final decoded = jsonDecode(row.catalogJson);
        if (decoded is! Map<String, Object?>) {
          throw const FormatException('catalogJson must decode to a JSON map');
        }
        catalog = ModelCatalog.fromJson(decoded);
      } on FormatException catch (e) {
        _log.warning('Ignoring corrupt saved model catalog for $nodeType: $e');
        return const Success<SavedModelCatalog?>(null);
      }

      final source = ModelCatalogSource.values.byName(row.source);
      final listedAt = DateTime.parse(row.listedAt).toUtc();
      final fingerprint = _decodeFingerprint(row);

      return Success<SavedModelCatalog?>(
        SavedModelCatalog(
          catalog: catalog,
          source: source,
          listedAt: listedAt,
          fingerprint: fingerprint,
        ),
      );
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure(
          'Failed to load saved model catalog for $nodeType.',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void>> save(SavedModelCatalog saved) async {
    try {
      await _db
          .into(_db.modelCatalogs)
          .insertOnConflictUpdate(
            ModelCatalogsCompanion.insert(
              nodeType: saved.catalog.nodeType,
              catalogJson: jsonEncode(saved.catalog.toJson()),
              source: saved.source.name,
              listedAt: saved.listedAt.toUtc().toIso8601String(),
              executablePath: Value(saved.fingerprint?.path),
              executableModifiedAt: Value(
                saved.fingerprint?.modifiedAt.toUtc().toIso8601String(),
              ),
              executableSize: Value(saved.fingerprint?.size),
            ),
          );
      return const Success<void>(null);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure(
          'Failed to save model catalog for ${saved.catalog.nodeType}.',
          cause: e,
        ),
      );
    }
  }

  ExecutableFingerprint? _decodeFingerprint(ModelCatalogRow row) {
    final path = row.executablePath;
    final modifiedRaw = row.executableModifiedAt;
    final size = row.executableSize;
    if (path == null || modifiedRaw == null || size == null) return null;
    return ExecutableFingerprint(
      path: path,
      modifiedAt: DateTime.parse(modifiedRaw).toUtc(),
      size: size,
    );
  }
}
