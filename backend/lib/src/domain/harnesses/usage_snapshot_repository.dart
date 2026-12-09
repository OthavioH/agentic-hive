import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Persists the latest valid [HarnessUsage] snapshot per harness.
abstract interface class UsageSnapshotRepository {
  /// Loads all valid snapshots; corrupt rows are logged and skipped.
  Future<Result<List<HarnessUsage>>> loadAll();

  /// Upserts [usage] by `harnessId` (stores `harnessId`, `checkedAt`,
  /// `groups` only).
  Future<Result<void>> save(HarnessUsage usage);

  /// Deletes the snapshot for [harnessId], if any.
  Future<Result<void>> delete(HarnessId harnessId);
}
