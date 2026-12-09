import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Drift/SQLite implementation of [UsageSnapshotRepository].
final class DriftUsageSnapshotRepository implements UsageSnapshotRepository {
  /// Creates a repository backed by [_db].
  new(this._db, {DateTime Function()? now})
    : _now = now ?? (() => DateTime.now().toUtc());

  static final _log = Logger('harness_usage');

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Future<Result<List<HarnessUsage>>> loadAll() async {
    try {
      final rows = await _db.select(_db.harnessUsageSnapshots).get();
      final usages = <HarnessUsage>[];
      for (final row in rows) {
        try {
          final harnessId = HarnessId.tryParse(row.harnessId);
          if (harnessId == null) {
            throw const FormatException('Unknown harnessId');
          }
          final checkedAt = DateTime.parse(row.checkedAt).toUtc();
          final decoded = jsonDecode(row.groupsJson) as List<dynamic>;
          final groups = [
            for (final item in decoded)
              UsageLimitGroup.fromJson(item as JsonMap),
          ];
          usages.add(
            HarnessUsage(
              harnessId: harnessId,
              checkedAt: checkedAt,
              groups: groups,
            ),
          );
        } on Object {
          _log.warning(
            LogEvent(
              'harness_usage.snapshot_corrupt',
              fields: {'harnessId': row.harnessId},
            ),
          );
        }
      }
      return Success(usages);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure('Failed to load usage snapshots.', cause: e),
      );
    }
  }

  @override
  Future<Result<void>> save(HarnessUsage usage) async {
    try {
      await _db
          .into(_db.harnessUsageSnapshots)
          .insertOnConflictUpdate(
            HarnessUsageSnapshotsCompanion.insert(
              harnessId: usage.harnessId.wireName,
              checkedAt: usage.checkedAt.toUtc().toIso8601String(),
              groupsJson: jsonEncode(usage.groups),
              updatedAt: _now().toUtc().toIso8601String(),
            ),
          );
      return const Success<void>(null);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure('Failed to save usage snapshot.', cause: e),
      );
    }
  }

  @override
  Future<Result<void>> delete(HarnessId harnessId) async {
    try {
      await (_db.delete(
        _db.harnessUsageSnapshots,
      )..where((row) => row.harnessId.equals(harnessId.wireName))).go();
      return const Success<void>(null);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure('Failed to delete usage snapshot.', cause: e),
      );
    }
  }
}
